import '../models/expense.dart';
import '../models/firestore_codec.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/payment.dart';

/// Tax a company tenant withholds at source, on the rent **before VAT**.
///
/// VAT is not part of the base: the tenant withholds against the rent the
/// building earned, not against tax it is only collecting. For 120,000 rent
/// plus 18,000 VAT at 3%, that is 3,600 — not 4,140.
Santim withholdingOn(Santim rentBeforeVat, BasisPoints rate) =>
    rentBeforeVat <= 0 ? 0 : Money.percentOf(rentBeforeVat, rate);

/// What a tenant hands over in cash when they withhold: the invoice total
/// less the withheld tax.
Santim cashDueWithWithholding(Santim invoiceTotal, Santim withheld) {
  final cash = invoiceTotal - withheld;
  return cash < 0 ? 0 : cash;
}

/// invoiceId → net amount paid (reversals subtract).
Map<String, Santim> paidByInvoice(Iterable<Payment> payments) {
  final out = <String, Santim>{};
  for (final p in payments) {
    p.allocations.forEach((invoiceId, amt) {
      out[invoiceId] = (out[invoiceId] ?? 0) + amt;
    });
  }
  return out;
}

/// Ids of payments that have been reversed, so the UI can mark them and
/// refuse to reverse them twice.
Set<String> reversedPaymentIds(Iterable<Payment> payments) =>
    {for (final p in payments) if (p.reversesPaymentId != null) p.reversesPaymentId!};

InvoiceStatus statusOf(Invoice inv, Santim paid, DateTime today) {
  if (inv.voided) return InvoiceStatus.voided;
  if (paid >= inv.total) return InvoiceStatus.paid;
  if (dateOnly(today).isAfter(dateOnly(inv.dueDate))) return InvoiceStatus.overdue;
  if (paid > 0) return InvoiceStatus.partial;
  return InvoiceStatus.due;
}

Santim balanceOf(Invoice inv, Santim paid) {
  if (inv.voided) return 0;
  final b = inv.total - paid;
  return b < 0 ? 0 : b;
}

int daysLate(Invoice inv, DateTime today) {
  final d = dateOnly(today).difference(dateOnly(inv.dueDate)).inDays;
  return d < 0 ? 0 : d;
}

/// One invoice with everything the screens need already worked out.
class InvoiceView {
  final Invoice invoice;
  final Santim paid;
  final Santim balance;
  final InvoiceStatus status;
  final int daysLate;
  const InvoiceView(this.invoice, this.paid, this.balance, this.status, this.daysLate);
}

List<InvoiceView> viewInvoices(List<Invoice> invoices, List<Payment> payments, DateTime today) {
  final paid = paidByInvoice(payments);
  return [
    for (final inv in invoices)
      InvoiceView(
        inv,
        paid[inv.id] ?? 0,
        balanceOf(inv, paid[inv.id] ?? 0),
        statusOf(inv, paid[inv.id] ?? 0, today),
        daysLate(inv, today),
      ),
  ];
}

/// The headline numbers for one month, as shown on the Overview.
class MonthSummary {
  final Santim expected;
  final Santim collected;
  final Santim expenses;
  final int invoiceCount;
  final int owingCount;
  final int overdueCount;
  final int pendingExpenseCount;

  const MonthSummary({
    required this.expected,
    required this.collected,
    required this.expenses,
    required this.invoiceCount,
    required this.owingCount,
    required this.overdueCount,
    required this.pendingExpenseCount,
  });

  Santim get outstanding => expected - collected;

  /// Cash in minus approved expenses, before tax.
  Santim get net => collected - expenses;

  /// 0–100, for the progress bar.
  int get collectedPercent => expected == 0 ? 0 : (collected * 100) ~/ expected;
}

MonthSummary summarizeMonth({
  required int year,
  required int month,
  required List<InvoiceView> invoices,
  required List<Expense> expenses,
}) {
  var expected = 0, collected = 0, owing = 0, overdue = 0, count = 0;
  for (final v in invoices) {
    // Opening balances are old debt, not this month's rent: they show in
    // "who owes" but not in this month's expected/collected figures.
    if (!v.invoice.isFor(year, month) || v.invoice.voided || v.invoice.isOpening) continue;
    count++;
    expected += v.invoice.total;
    // Overpayment never counts as more than the invoice: credit is a
    // separate concept the ledger will get later.
    collected += v.paid > v.invoice.total ? v.invoice.total : (v.paid < 0 ? 0 : v.paid);
    if (v.balance > 0) owing++;
    if (v.status == InvoiceStatus.overdue) overdue++;
  }
  var spent = 0, pending = 0;
  for (final e in expenses) {
    if (e.spentOn.year != year || e.spentOn.month != month) continue;
    if (e.counts) spent += e.amount;
    if (e.status == ExpenseStatus.pending) pending++;
  }
  return MonthSummary(
    expected: expected,
    collected: collected,
    expenses: spent,
    invoiceCount: count,
    owingCount: owing,
    overdueCount: overdue,
    pendingExpenseCount: pending,
  );
}

/// VAT position for one month: VAT charged on commercial invoices issued for
/// the month, minus input VAT on approved expenses spent in the month.
///
/// Uses the invoice month (accrual), not the cash month. Whether your filings
/// follow invoice date or payment date is for the accountant to confirm.
class VatMonth {
  final int year;
  final int month;
  final Santim taxableRent;
  final Santim outputVat;
  final Santim inputVat;
  const VatMonth(this.year, this.month, this.taxableRent, this.outputVat, this.inputVat);
  Santim get net => outputVat - inputVat;
}

VatMonth vatForMonth(int year, int month, List<Invoice> invoices, List<Expense> expenses) {
  var base = 0, output = 0, input = 0;
  for (final inv in invoices) {
    if (!inv.isFor(year, month) || inv.voided || inv.vat == 0) continue;
    base += inv.rent;
    output += inv.vat;
  }
  for (final e in expenses) {
    if (e.counts && e.spentOn.year == year && e.spentOn.month == month) input += e.inputVat;
  }
  return VatMonth(year, month, base, output, input);
}

/// Spreads [amount] over the unit's unpaid invoices, oldest due date first —
/// how tenants pay arrears in practice ("this covers November and part of
/// December"). Throws when [amount] is more than everything owed: credit
/// for overpayment is deliberately not modelled yet.
Map<String, Santim> allocateOldestFirst(List<InvoiceView> invoices, Santim amount) {
  if (amount <= 0) throw ArgumentError('Amount must be positive');
  final open = invoices.where((v) => v.balance > 0).toList()
    ..sort((a, b) {
      final d = a.invoice.dueDate.compareTo(b.invoice.dueDate);
      return d != 0 ? d : a.invoice.id.compareTo(b.invoice.id);
    });
  final owed = open.fold<int>(0, (s, v) => s + v.balance);
  if (amount > owed) throw ArgumentError('More than the ${Money.format(owed)} owed');
  final out = <String, Santim>{};
  var left = amount;
  for (final v in open) {
    if (left == 0) break;
    final take = left < v.balance ? left : v.balance;
    out[v.invoice.id] = take;
    left -= take;
  }
  return out;
}
