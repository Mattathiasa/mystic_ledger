import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/reports.dart';
import 'package:mystic_ledger_estates/domain/tax_center.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/deadline.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/pay_run.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

void main() {
  const rules = TaxRules.ethiopia2025;

  const company = Building(
    id: 'b',
    name: 'Tower',
    city: 'Addis Ababa',
    floorCount: 10,
    ownership: OwnershipType.company,
    coOwners: [],
    vatRegistered: true,
    approvalThreshold: 3000000,
    createdBy: 'u',
  );

  Invoice rentInvoice({
    required String id,
    required int year,
    required int month,
    required int rent,
    int vat = 0,
  }) =>
      Invoice(
        id: id,
        number: 'INV-$id',
        leaseId: 'L$id',
        unitId: 'G-01',
        unitLabel: 'G-01',
        tenantName: 'A tenant',
        year: year,
        month: month,
        rent: Money.birr(rent),
        vat: Money.birr(vat),
        dueDate: DateTime(year, month, 1),
        issuedAt: DateTime(year, month, 1),
      );

  Expense spend({
    required String id,
    required String title,
    required ExpenseCategory category,
    required int birr,
    int withheld = 0,
    String receipt = '',
    int vat = 0,
    DateTime? on,
  }) =>
      Expense(
        id: id,
        title: title,
        category: category,
        amount: Money.birr(birr),
        inputVat: Money.birr(vat),
        accountId: 'current',
        spentOn: on ?? DateTime(2026, 11, 12),
        status: ExpenseStatus.approved,
        createdBy: 'u',
        createdByName: 'U',
        createdAt: on ?? DateTime(2026, 11, 12),
        withheldSantim: Money.birr(withheld),
        withholdingReceiptNo: receipt,
      );

  PayRun payRun({PayOver tax = const PayOver(), PayOver pension = const PayOver()}) => PayRun(
        id: PayRun.idFor(2026, 11),
        year: 2026,
        month: 11,
        lines: const [
          PayLine(
            staffId: 's1',
            name: 'A guard',
            role: 'Guard',
            gross: 600000,
            incomeTax: 70000,
            employeePension: 42000,
            employerPension: 66000,
          ),
        ],
        sealedBy: 'u',
        sealedByName: 'U',
        sealedAt: DateTime(2026, 11, 30),
        taxPaid: tax,
        pensionPaid: pension,
      );

  group('the month\'s four returns', () {
    test('VAT is the output less the input, worked out from the invoices', () {
      final returns = monthlyReturns(
        year: 2026,
        month: 11,
        building: company,
        invoices: [rentInvoice(id: '1', year: 2026, month: 11, rent: 650000, vat: 97500)],
        expenses: [spend(id: 'e1', title: 'Lift', category: ExpenseCategory.elevator, birr: 10000, vat: 1304)],
        payRun: null,
        deadlines: const [],
        rules: rules,
      );
      final vat = returns.firstWhere((r) => r.kind == MonthlyTaxKind.vat);
      expect(vat.amount, Money.birr(97500) - Money.birr(1304));
      expect(vat.how, contains('15%'));
      expect(vat.state, FilingState.ready, reason: 'the app cannot know it was filed');
    });

    test('a building that is not VAT-registered has nothing to file', () {
      final returns = monthlyReturns(
        year: 2026,
        month: 11,
        building: company.copyWith(vatRegistered: false),
        invoices: [rentInvoice(id: '1', year: 2026, month: 11, rent: 650000, vat: 97500)],
        expenses: const [],
        payRun: null,
        deadlines: const [],
        rules: rules,
      );
      final vat = returns.firstWhere((r) => r.kind == MonthlyTaxKind.vat);
      expect(vat.state, FilingState.nothing);
      expect(vat.how, contains('not VAT-registered'));
    });

    test('supplier withholding adds up what was held back that month', () {
      final returns = monthlyReturns(
        year: 2026,
        month: 11,
        building: company,
        invoices: const [],
        expenses: [
          spend(id: 'e1', title: 'Elevator service', category: ExpenseCategory.elevator, birr: 42000, withheld: 1260, receipt: 'WH-1'),
          spend(id: 'e2', title: 'Paint supply', category: ExpenseCategory.repairs, birr: 38000, withheld: 1140, receipt: 'WH-2'),
          spend(id: 'e3', title: 'Diesel', category: ExpenseCategory.fuel, birr: 18500),
          spend(id: 'e4', title: 'Last month', category: ExpenseCategory.repairs, birr: 50000, withheld: 1500, receipt: 'WH-0', on: DateTime(2026, 10, 2)),
        ],
        payRun: null,
        deadlines: const [],
        rules: rules,
      );
      final wh = returns.firstWhere((r) => r.kind == MonthlyTaxKind.supplierWithholding);
      expect(wh.amount, Money.birr(2400), reason: 'this month only');
      expect(wh.how, contains('2 supplier'));
    });

    test('the payroll returns read their state from the sealed pay run', () {
      List<MonthlyReturn> of(PayRun? run) => monthlyReturns(
            year: 2026,
            month: 11,
            building: company,
            invoices: const [],
            expenses: const [],
            payRun: run,
            deadlines: const [],
            rules: rules,
          );

      final unrun = of(null);
      expect(unrun.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax).state, FilingState.nothing);
      expect(unrun.firstWhere((r) => r.kind == MonthlyTaxKind.pension).state, FilingState.nothing);

      final sealed = of(payRun());
      final tax = sealed.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax);
      expect(tax.amount, 70000);
      expect(tax.state, FilingState.notPaid, reason: 'sealed but not handed over');
      final pension = sealed.firstWhere((r) => r.kind == MonthlyTaxKind.pension);
      expect(pension.amount, 42000 + 66000, reason: 'both shares go as one payment');
      expect(pension.how, contains('7%'));
      expect(pension.how, contains('11%'));

      final paid = of(payRun(
        tax: PayOver(at: DateTime(2026, 12, 2), receiptNo: 'TAX-1'),
        pension: PayOver(at: DateTime(2026, 12, 3), receiptNo: 'PEN-1'),
      ));
      expect(paid.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax).state, FilingState.paid);
      expect(paid.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax).receiptNo, 'TAX-1');
      expect(paid.firstWhere((r) => r.kind == MonthlyTaxKind.pension).state, FilingState.paid);
    });

    test('a return shows the accountant\'s date, and never one of its own', () {
      final deadlines = [
        Deadline(id: 'd1', title: 'VAT return', dueDate: DateTime(2026, 12, 30), createdByName: 'Accountant'),
        Deadline(id: 'd2', title: 'Pension to the agency', dueDate: DateTime(2026, 12, 30), createdByName: 'Accountant'),
      ];
      final returns = monthlyReturns(
        year: 2026,
        month: 11,
        building: company,
        invoices: const [],
        expenses: const [],
        payRun: payRun(),
        deadlines: deadlines,
        rules: rules,
      );
      expect(returns.firstWhere((r) => r.kind == MonthlyTaxKind.vat).deadline?.id, 'd1');
      expect(returns.firstWhere((r) => r.kind == MonthlyTaxKind.pension).deadline?.id, 'd2');
      expect(
        returns.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax).deadline,
        isNull,
        reason: 'the app does not guess a filing date',
      );
    });
  });

  group('quarterly advances', () {
    final fyStart = rules.fiscalYearStart(DateTime(2026, 12, 5));

    test('four Ethiopian quarters covering the whole fiscal year', () {
      final qs = taxQuarters(
        fiscalYearStart: fyStart,
        today: DateTime(2026, 12, 5),
        deadlines: const [],
        rules: rules,
      );
      expect(qs, hasLength(4));
      expect(qs.first.from, fyStart, reason: 'Q1 starts on Hamle 1');
      expect(qs.first.months, 'Hamle – Meskerem');
      expect(qs.last.months, 'Miyazia – Sene');
      // No gaps and no overlaps: each starts the day after the last ended.
      for (var i = 1; i < qs.length; i++) {
        expect(qs[i].from, qs[i - 1].to.add(const Duration(days: 1)));
      }
      // The year ends the day before the next one starts.
      expect(qs.last.to.add(const Duration(days: 1)), rules.fiscalYearStart(DateTime(2027, 12, 5)));
    });

    test('exactly one quarter is the current one', () {
      final qs = taxQuarters(
        fiscalYearStart: fyStart,
        today: DateTime(2026, 12, 5),
        deadlines: const [],
        rules: rules,
      );
      expect(qs.where((q) => q.current), hasLength(1));
      expect(qs.firstWhere((q) => q.current).index, 2, reason: 'December is in Tikimt – Tahsas');
      expect(qs.where((q) => q.ended), hasLength(1), reason: 'only Q1 has ended');
    });

    test('each advance is a quarter of last year\'s profit tax, which Admin supplies', () {
      final none = taxQuarters(
        fiscalYearStart: fyStart,
        today: DateTime(2026, 12, 5),
        deadlines: const [],
        rules: rules,
      );
      expect(none.first.amount, 0, reason: 'nothing is assumed about last year');

      final withLastYear = taxQuarters(
        fiscalYearStart: fyStart,
        today: DateTime(2026, 12, 5),
        deadlines: const [],
        rules: rules.copyWith(lastYearProfitTax: Money.birr(1240000)),
      );
      expect(withLastYear.first.amount, Money.birr(310000));
      expect(
        withLastYear.fold<int>(0, (t, q) => t + q.amount),
        Money.birr(1240000),
        reason: 'four quarters come to the whole of last year\'s tax',
      );
    });
  });

  group('the yearly reckoning', () {
    List<TaxQuarter> quartersWith({required int endedCount, int lastYear = 1240000}) => [
          for (var i = 0; i < 4; i++)
            TaxQuarter(
              index: i + 1,
              from: DateTime(2026, 7, 8),
              to: DateTime(2026, 10, 10),
              months: 'Q',
              amount: Money.percentOf(Money.birr(lastYear), rules.quarterlyAdvanceRate),
              ended: i < endedCount,
              current: i == endedCount,
            ),
        ];

    test('matches the design worked figures, line for line', () {
      final r = reckonYear(
        turnover: Money.birr(18300000),
        allowedExpenses: Money.birr(7900000),
        quarters: quartersWith(endedCount: 4),
        payments: [
          Payment(
            id: 'p1',
            unitId: 'G-01',
            accountId: 'current',
            allocations: const {},
            amount: Money.birr(100000),
            method: PaymentMethod.bank,
            receivedOn: DateTime(2026, 11, 2),
            recordedBy: 'u',
            recordedByName: 'U',
            recordedAt: DateTime(2026, 11, 2),
            withheldSantim: Money.birr(136800),
            withholdingReceiptNo: 'WH-2291',
          ),
        ],
        payRuns: const [],
        fiscalYearStart: DateTime(2026, 7, 8),
        rules: rules,
      );
      expect(r.taxableProfit, Money.birr(10400000));
      expect(r.profitTax, Money.birr(3120000), reason: '30% of the profit');
      expect(r.minimumTax, Money.birr(457500), reason: '2.5% of turnover');
      expect(r.minimumApplies, isFalse);
      expect(r.taxDue, Money.birr(3120000));
      expect(r.advancesForEndedQuarters, Money.birr(1240000));
      expect(r.tenantsWithheld, Money.birr(136800));
      expect(r.leftToPay, Money.birr(1743200));
    });

    test('the minimum on turnover applies when it is the higher of the two', () {
      final r = reckonYear(
        turnover: Money.birr(10000000),
        allowedExpenses: Money.birr(9500000),
        quarters: quartersWith(endedCount: 0, lastYear: 0),
        payments: const [],
        payRuns: const [],
        fiscalYearStart: DateTime(2026, 7, 8),
        rules: rules,
      );
      expect(r.profitTax, Money.birr(150000), reason: '30% of 500,000');
      expect(r.minimumTax, Money.birr(250000), reason: '2.5% of 10,000,000');
      expect(r.minimumApplies, isTrue);
      expect(r.taxDue, Money.birr(250000));
    });

    test('a loss is not a negative profit, and credits can overshoot', () {
      final r = reckonYear(
        turnover: Money.birr(1000000),
        allowedExpenses: Money.birr(1800000),
        quarters: quartersWith(endedCount: 2, lastYear: 400000),
        payments: const [],
        payRuns: const [],
        fiscalYearStart: DateTime(2026, 7, 8),
        rules: rules,
      );
      expect(r.taxableProfit, 0);
      expect(r.profitTax, 0);
      expect(r.taxDue, r.minimumTax, reason: 'the minimum still applies to a loss-making year');
      expect(r.leftToPay, lessThan(0), reason: 'two advances already cover it');
    });

    test('sealed payroll is reported beside the expenses, not added to them', () {
      final run = payRun();
      final r = reckonYear(
        turnover: Money.birr(1000000),
        allowedExpenses: Money.birr(400000),
        quarters: quartersWith(endedCount: 0, lastYear: 0),
        payments: const [],
        payRuns: [run],
        fiscalYearStart: DateTime(2026, 7, 8),
        rules: rules,
      );
      expect(r.sealedPayrollCost, run.realCost);
      expect(r.allowedExpenses, Money.birr(400000), reason: 'counting both would be twice');
      expect(r.taxableProfit, Money.birr(600000));
    });
  });

  group('withholding, both ways', () {
    test('what the building held back, and what fell under the threshold', () {
      final lines = supplierWithholdingLines(
        year: 2026,
        month: 11,
        expenses: [
          spend(id: 'e1', title: 'Elevator service', category: ExpenseCategory.elevator, birr: 42000, withheld: 1260, receipt: 'WH-1'),
          spend(id: 'e2', title: 'Diesel', category: ExpenseCategory.fuel, birr: 18500),
          spend(id: 'e3', title: 'Salaries', category: ExpenseCategory.salaries, birr: 120000),
        ],
        rules: rules,
      );
      expect(lines, hasLength(2), reason: 'salaries are not supplier withholding');
      expect(lines.first.what, 'Elevator service');
      expect(lines.first.withheld, Money.birr(1260));
      expect(lines.last.note, contains('under'));
      expect(lines.last.withheld, 0);
    });

    test('a bill over the threshold with nothing held back is flagged', () {
      final lines = supplierWithholdingLines(
        year: 2026,
        month: 11,
        expenses: [
          spend(id: 'e1', title: 'Big repair', category: ExpenseCategory.repairs, birr: 80000),
        ],
        rules: rules,
      );
      expect(lines.single.missingReceipt, isTrue);
      expect(lines.single.note, contains('nothing held back'));
    });

    test('a tenant who should withhold but gave no receipt is asked for one', () {
      Payment pay(String id, String unit, {int withheld = 0, String receipt = ''}) => Payment(
            id: id,
            unitId: unit,
            accountId: 'current',
            allocations: const {},
            amount: Money.birr(70000),
            method: PaymentMethod.bank,
            receivedOn: DateTime(2026, 11, 5),
            recordedBy: 'u',
            recordedByName: 'U',
            recordedAt: DateTime(2026, 11, 5),
            withheldSantim: Money.birr(withheld),
            withholdingReceiptNo: receipt,
          );

      final lines = tenantWithholdingLines(
        year: 2026,
        month: 11,
        payments: [
          pay('p1', 'G-01', withheld: 2100, receipt: 'WH-2291'),
          pay('p2', 'G-02'),
          pay('p3', '3-01'),
        ],
        tenantOf: (p) => 'Tenant ${p.unitId}',
        shouldWithhold: (p) => p.unitId.startsWith('G-'),
      );
      expect(lines, hasLength(2), reason: 'a home tenant does not withhold');
      expect(lines.first.receiptNo, 'WH-2291');
      expect(lines.last.missingReceipt, isTrue);
      expect(lines.last.what, 'Tenant G-02');
    });
  });

  group('the Tax Center through the state', () {
    final today = DateTime(2026, 12, 15);

    Future<EstatesState> load() async {
      final state = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return state;
    }

    test('last month has four returns, with the payroll two known unpaid', () async {
      final s = await load();
      final returns = s.returnsFor(2026, 11);
      expect(returns, hasLength(4));
      expect(returns.map((r) => r.kind), [
        MonthlyTaxKind.vat,
        MonthlyTaxKind.supplierWithholding,
        MonthlyTaxKind.employmentTax,
        MonthlyTaxKind.pension,
      ]);

      final run = s.payRunFor(2026, 11)!;
      final tax = returns.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax);
      expect(tax.amount, run.incomeTax);
      expect(tax.state, FilingState.notPaid, reason: 'the demo has not handed it over');

      // Hand it over and the same return reads as paid.
      await s.recordPayOver(run, PayOverKind.tax, receiptNo: 'TAX-11');
      await Future<void>.delayed(Duration.zero);
      final after = s.returnsFor(2026, 11).firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax);
      expect(after.state, FilingState.paid);
      expect(after.receiptNo, 'TAX-11');
    });

    test('a month with no pay run has nothing payroll to file', () async {
      final s = await load();
      final returns = s.returnsFor(2026, 12);
      expect(returns.firstWhere((r) => r.kind == MonthlyTaxKind.employmentTax).state, FilingState.nothing);
    });

    test('the year reckons from the same figures the screens show', () async {
      final s = await load();
      final r = s.yearSoFar;
      expect(r.turnover, s.fiscalYearRent);
      expect(r.allowedExpenses, s.fiscalYearExpenses);
      expect(r.taxDue, r.profitTax > r.minimumTax ? r.profitTax : r.minimumTax);
      expect(r.sealedPayrollCost, greaterThan(0), reason: 'the demo seals last month');
      // Nothing was entered for last year, so no advance is claimed.
      expect(r.advancesForEndedQuarters, 0);
    });

    test('the accountant\'s export carries every section', () async {
      final s = await load();
      final csv = taxPackCsv(
        year: 2026,
        month: 11,
        returns: s.returnsFor(2026, 11),
        quarters: s.quarters,
        reckoning: s.yearSoFar,
      );
      final lines = csv.split('\n');
      expect(lines.first, startsWith('section,item'));
      expect(lines.where((l) => l.startsWith('Monthly')), hasLength(4));
      expect(lines.where((l) => l.startsWith('Quarterly advance')), hasLength(4));
      expect(lines.where((l) => l.startsWith('Year to date')), hasLength(9));
      expect(csv, contains('Left to pay at the yearly return'));
    });
  });
}
