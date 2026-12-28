import '../models/building.dart';
import '../models/deadline.dart';
import '../models/expense.dart';
import '../models/firestore_codec.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/pay_run.dart';
import '../models/payment.dart';
import 'ethiopian_calendar.dart';
import 'ledger_math.dart';
import 'shares.dart';
import 'tax_rules.dart';

/// Everything the Tax Center shows, worked out from entries the building has
/// already made. Nothing here invents a date: a filing or payment deadline
/// only appears when the accountant has entered it (Admin → Deadlines).

/// The four returns a building files every month.
enum MonthlyTaxKind { vat, supplierWithholding, employmentTax, pension }

/// How far along a return is, as far as the ledger can honestly tell.
enum FilingState {
  /// Nothing to file this month.
  nothing,

  /// The figure is worked out and waiting to be filed. The app cannot know
  /// whether a VAT or withholding return was actually filed — there is no
  /// record of filing in the ledger, only of paying.
  ready,

  /// Worked out and known NOT to have been handed over: the pay run says so.
  notPaid,

  /// Handed over, with a receipt number on the pay run.
  paid,
}

class MonthlyReturn {
  const MonthlyReturn({
    required this.kind,
    required this.name,
    required this.how,
    required this.amount,
    required this.state,
    this.receiptNo = '',
    this.deadline,
  });

  final MonthlyTaxKind kind;

  /// 'VAT', 'Withholding', 'Employee income tax', 'Pension'.
  final String name;

  /// The sentence under the name: what the figure was worked out from.
  final String how;
  final Santim amount;
  final FilingState state;

  /// Present once the money has been handed over.
  final String receiptNo;

  /// The accountant's date for this return, when one has been entered.
  final Deadline? deadline;
}

/// Keywords that tie a return to one of the accountant's deadlines. Matching
/// on words is loose, but the alternative is the app choosing filing dates for
/// itself, which it must never do.
const _deadlineWords = {
  MonthlyTaxKind.vat: ['vat'],
  MonthlyTaxKind.supplierWithholding: ['withhold'],
  MonthlyTaxKind.employmentTax: ['employment', 'employee', 'payroll', 'salary'],
  MonthlyTaxKind.pension: ['pension'],
};

/// The accountant's deadline for [kind] falling in or after [from], or null.
Deadline? deadlineFor(MonthlyTaxKind kind, List<Deadline> deadlines, {DateTime? from}) {
  final words = _deadlineWords[kind]!;
  final open = [
    for (final d in deadlines)
      if (words.any((w) => d.title.toLowerCase().contains(w)) &&
          (from == null || !dateOnly(d.dueDate).isBefore(dateOnly(from))))
        d,
  ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return open.isEmpty ? null : open.first;
}

/// The month's four returns, in the order the design lists them.
///
/// [payRun] is the sealed run for that month, or null when the month has not
/// been run — in which case the two payroll returns read as nothing to file
/// rather than as unpaid, because nothing has been worked out yet.
List<MonthlyReturn> monthlyReturns({
  required int year,
  required int month,
  required Building building,
  required List<Invoice> invoices,
  required List<Expense> expenses,
  required PayRun? payRun,
  required List<Deadline> deadlines,
  required TaxRules rules,
  // The reader's Payroll page is closed, so [payRun] is null because they may
  // not see it, not because there is none. The two must not read alike.
  bool payrollHidden = false,
}) {
  const hidden = 'Payroll is closed to your role, so this figure is not shown.';
  final vat = vatForMonth(year, month, invoices, expenses);
  final withheld = [
    for (final e in expenses)
      if (e.counts && e.withheldSantim > 0 && e.spentOn.year == year && e.spentOn.month == month) e,
  ];
  final supplierTotal = withheld.fold<int>(0, (t, e) => t + e.withheldSantim);

  FilingState plain(Santim amount) => amount == 0 ? FilingState.nothing : FilingState.ready;
  FilingState over(PayOver? o, Santim amount) => amount == 0
      ? FilingState.nothing
      : (o?.done == true ? FilingState.paid : FilingState.notPaid);

  final vatPercent = formatBps(rules.vatRate);
  final whPercent = formatBps(rules.withholdingRate);

  return [
    MonthlyReturn(
      kind: MonthlyTaxKind.vat,
      name: 'VAT',
      how: building.vatRegistered
          ? '$vatPercent on commercial rent (${Money.format(vat.taxableRent)}). '
              'Homes are exempt. Less ${Money.format(vat.inputVat)} VAT on bills with receipts.'
          : 'The owner is not VAT-registered, so no VAT is charged.',
      amount: vat.net < 0 ? 0 : vat.net,
      state: building.vatRegistered ? plain(vat.net < 0 ? 0 : vat.net) : FilingState.nothing,
      deadline: deadlineFor(MonthlyTaxKind.vat, deadlines),
    ),
    MonthlyReturn(
      kind: MonthlyTaxKind.supplierWithholding,
      name: 'Withholding',
      how: withheld.isEmpty
          ? 'Nothing was held back from a supplier this month.'
          : '$whPercent held back from ${withheld.length} supplier '
              '${withheld.length == 1 ? 'payment' : 'payments'}',
      amount: supplierTotal,
      state: plain(supplierTotal),
      deadline: deadlineFor(MonthlyTaxKind.supplierWithholding, deadlines),
    ),
    MonthlyReturn(
      kind: MonthlyTaxKind.employmentTax,
      name: 'Employee income tax',
      how: payRun == null
          ? (payrollHidden ? hidden : 'The pay run for this month has not been sealed yet.')
          : 'This month\'s pay run · ${payRun.lines.length} staff',
      amount: payRun?.incomeTax ?? 0,
      state: over(payRun?.taxPaid, payRun?.incomeTax ?? 0),
      receiptNo: payRun?.taxPaid.receiptNo ?? '',
      deadline: deadlineFor(MonthlyTaxKind.employmentTax, deadlines),
    ),
    MonthlyReturn(
      kind: MonthlyTaxKind.pension,
      name: 'Pension',
      how: payRun == null
          ? (payrollHidden ? hidden : 'The pay run for this month has not been sealed yet.')
          : '${formatBps(rules.pensionEmployeeRate)} from staff '
              '(${Money.format(payRun.employeePension)}) + '
              '${formatBps(rules.pensionEmployerRate)} from the building '
              '(${Money.format(payRun.employerPension)})',
      amount: payRun?.pensionTotal ?? 0,
      state: over(payRun?.pensionPaid, payRun?.pensionTotal ?? 0),
      receiptNo: payRun?.pensionPaid.receiptNo ?? '',
      deadline: deadlineFor(MonthlyTaxKind.pension, deadlines),
    ),
  ];
}

/// One quarter of the fiscal year, for the advance payments on profit tax.
class TaxQuarter {
  const TaxQuarter({
    required this.index,
    required this.from,
    required this.to,
    required this.months,
    required this.amount,
    required this.ended,
    required this.current,
    this.deadline,
  });

  /// 1–4.
  final int index;
  final DateTime from;
  final DateTime to;

  /// 'Hamle – Meskerem', the Ethiopian months the quarter covers.
  final String months;

  /// A quarter of last year's profit tax, or zero when that has not been
  /// entered in Admin.
  final Santim amount;

  final bool ended;
  final bool current;

  /// The accountant's date for this advance, when one has been entered.
  final Deadline? deadline;

  String get label => 'Q$index';
}

/// The fiscal year's four quarters, in Ethiopian months.
///
/// Q1 is Hamle to Meskerem (which includes Pagume), then three quarters of
/// three Ethiopian months each. The amount is
/// [TaxRules.quarterlyAdvanceRate] of [TaxRules.lastYearProfitTax] — both
/// entered in Admin, because last year's tax is a fact about the building and
/// not something the app can work out.
List<TaxQuarter> taxQuarters({
  required DateTime fiscalYearStart,
  required DateTime today,
  required List<Deadline> deadlines,
  required TaxRules rules,
}) {
  final fy = EthiopianDate.fromGregorian(fiscalYearStart);
  // Hamle is month 11, so the rest of the fiscal year falls in the next
  // Ethiopian year.
  final next = fy.year + 1;
  final starts = [
    EthiopianDate(fy.year, 11, 1).toGregorian(),
    EthiopianDate(next, 2, 1).toGregorian(),
    EthiopianDate(next, 5, 1).toGregorian(),
    EthiopianDate(next, 8, 1).toGregorian(),
    EthiopianDate(next, 11, 1).toGregorian(),
  ];
  const names = [
    'Hamle – Meskerem',
    'Tikimt – Tahsas',
    'Tir – Megabit',
    'Miyazia – Sene',
  ];
  final advance = Money.percentOf(rules.lastYearProfitTax, rules.quarterlyAdvanceRate);
  final day = dateOnly(today);

  return [
    for (var i = 0; i < 4; i++)
      (() {
        final from = starts[i];
        final to = starts[i + 1].subtract(const Duration(days: 1));
        final ended = day.isAfter(to);
        return TaxQuarter(
          index: i + 1,
          from: from,
          to: to,
          months: names[i],
          amount: advance,
          ended: ended,
          current: !ended && !day.isBefore(from),
          deadline: _advanceDeadline(deadlines, from, starts[i + 1]),
        );
      })(),
  ];
}

/// A deadline the accountant entered for this quarter's advance: one whose
/// title mentions an advance or profit tax and which falls after the quarter
/// ends but before the next one does.
Deadline? _advanceDeadline(List<Deadline> deadlines, DateTime from, DateTime nextFrom) {
  for (final d in deadlines) {
    final t = d.title.toLowerCase();
    if (!t.contains('advance') && !t.contains('profit')) continue;
    final due = dateOnly(d.dueDate);
    if (due.isAfter(from) && !due.isAfter(nextFrom.add(const Duration(days: 60)))) return d;
  }
  return null;
}

/// The year's profit tax as it stands, with everything already paid towards
/// it taken off.
class YearlyReckoning {
  const YearlyReckoning({
    required this.turnover,
    required this.allowedExpenses,
    required this.taxableProfit,
    required this.profitTax,
    required this.minimumTax,
    required this.advancesForEndedQuarters,
    required this.tenantsWithheld,
    required this.sealedPayrollCost,
  });

  /// Rent invoiced since the fiscal year began, before VAT.
  final Santim turnover;

  /// Approved expenses, excluding recoverable VAT. Payroll reaches this
  /// figure through the salary expenses recorded from the accounts — see
  /// [sealedPayrollCost].
  final Santim allowedExpenses;

  final Santim taxableProfit;

  /// Rate on the profit.
  final Santim profitTax;

  /// The minimum on turnover, which applies when it is the higher of the two.
  final Santim minimumTax;

  /// What the quarters that have already ended come to. NOT a record of
  /// payment: the ledger has no entry for an advance being paid.
  final Santim advancesForEndedQuarters;

  /// Tax tenants held back from their rent, which is a credit against this.
  final Santim tenantsWithheld;

  /// What the sealed pay runs cost this fiscal year, so an owner can check
  /// the salary expenses above cover them. Not added to [allowedExpenses] —
  /// that would count payroll twice.
  final Santim sealedPayrollCost;

  /// Whichever of the two is higher: that is what the year's tax is.
  Santim get taxDue => profitTax > minimumTax ? profitTax : minimumTax;

  bool get minimumApplies => minimumTax > profitTax;

  /// What would be left at the yearly return. Negative means more has been
  /// paid towards the year than it owes.
  Santim get leftToPay => taxDue - advancesForEndedQuarters - tenantsWithheld;
}

YearlyReckoning reckonYear({
  required Santim turnover,
  required Santim allowedExpenses,
  required List<TaxQuarter> quarters,
  required List<Payment> payments,
  required List<PayRun> payRuns,
  required DateTime fiscalYearStart,
  required TaxRules rules,
}) {
  final profit = turnover - allowedExpenses;
  final taxable = profit < 0 ? 0 : profit;
  var withheld = 0;
  for (final p in payments) {
    if (p.withheldSantim > 0 && !dateOnly(p.receivedOn).isBefore(dateOnly(fiscalYearStart))) {
      withheld += p.withheldSantim;
    }
  }
  var payroll = 0;
  for (final r in payRuns) {
    final month = DateTime(r.year, r.month, 1);
    if (!month.isBefore(DateTime(fiscalYearStart.year, fiscalYearStart.month, 1))) {
      payroll += r.realCost;
    }
  }
  return YearlyReckoning(
    turnover: turnover,
    allowedExpenses: allowedExpenses,
    taxableProfit: taxable,
    profitTax: Money.percentOf(taxable, rules.companyRentalRate),
    minimumTax: Money.percentOf(turnover, rules.minTurnoverTaxRate),
    advancesForEndedQuarters:
        quarters.where((q) => q.ended).fold<int>(0, (t, q) => t + q.amount),
    tenantsWithheld: withheld,
    sealedPayrollCost: payroll,
  );
}

/// One line of the "Withholding, both ways" section.
class WithholdingLine {
  const WithholdingLine({
    required this.what,
    required this.base,
    required this.withheld,
    this.receiptNo = '',
    this.note = '',
    this.missingReceipt = false,
  });

  /// 'Elevator service', or the tenant's name.
  final String what;

  /// The bill or the rent the tax was worked out on.
  final Santim base;
  final Santim withheld;
  final String receiptNo;

  /// 'under 20,000 · none' — why nothing was held back.
  final String note;

  /// A tenant who should be withholding but gave no receipt number.
  final bool missingReceipt;
}

/// What the building held back from its suppliers in one month, including the
/// bills that fell under the threshold — seeing those is how an owner knows
/// nothing was missed.
List<WithholdingLine> supplierWithholdingLines({
  required int year,
  required int month,
  required List<Expense> expenses,
  required TaxRules rules,
}) {
  final lines = <WithholdingLine>[];
  for (final e in expenses) {
    if (!e.counts || e.spentOn.year != year || e.spentOn.month != month) continue;
    if (e.category.supply case SupplyKind.payroll || SupplyKind.government) continue;
    final should = supplierWithholdingOn(amount: e.amount, supply: e.category.supply, rules: rules);
    if (e.withheldSantim == 0 && should == 0) {
      final over = e.category.supply == SupplyKind.goods
          ? rules.withholdingGoodsOver
          : rules.withholdingServicesOver;
      lines.add(WithholdingLine(
        what: e.title,
        base: e.amount,
        withheld: 0,
        note: 'under ${Money.format(over)} · none',
      ));
    } else if (e.withheldSantim > 0) {
      lines.add(WithholdingLine(
        what: e.title,
        base: e.amount,
        withheld: e.withheldSantim,
        receiptNo: e.withholdingReceiptNo,
      ));
    } else {
      // Over the threshold and nothing held back — worth seeing.
      lines.add(WithholdingLine(
        what: e.title,
        base: e.amount,
        withheld: 0,
        note: 'over the threshold · nothing held back',
        missingReceipt: true,
      ));
    }
  }
  lines.sort((a, b) => b.withheld != a.withheld ? b.withheld.compareTo(a.withheld) : b.base.compareTo(a.base));
  return lines;
}

/// What tenants held back from their rent in one month, and which of the
/// tenants who are supposed to withhold have not given a receipt number yet.
///
/// [tenantOf] names the tenant on a payment's unit, because this stays free
/// of leases and units — the caller knows those.
List<WithholdingLine> tenantWithholdingLines({
  required int year,
  required int month,
  required List<Payment> payments,
  required String Function(Payment) tenantOf,
  required bool Function(Payment) shouldWithhold,
}) {
  final lines = <WithholdingLine>[];
  for (final p in payments) {
    if (p.isReversal || p.receivedOn.year != year || p.receivedOn.month != month) continue;
    if (p.withheldSantim > 0) {
      lines.add(WithholdingLine(
        what: tenantOf(p),
        base: p.settled,
        withheld: p.withheldSantim,
        receiptNo: p.withholdingReceiptNo,
      ));
    } else if (shouldWithhold(p)) {
      // A company tenant paid the rent whole. Either they stopped
      // withholding or the receipt has not arrived — worth asking about,
      // because it is a credit against the building's own tax.
      lines.add(WithholdingLine(
        what: tenantOf(p),
        base: p.amount,
        withheld: 0,
        note: 'no receipt yet',
        missingReceipt: true,
      ));
    }
  }
  lines.sort((a, b) => b.withheld.compareTo(a.withheld));
  return lines;
}
