import 'accounts.dart';
import '../models/expense.dart';
import '../models/money.dart';
import '../models/payment.dart';
import 'ledger_math.dart';

/// One month, the way a stakeholder report reads it.
///
/// Two bases side by side, because both questions get asked:
///  * invoiced — what the month's rent *should* bring (accrual)
///  * cash     — what actually arrived and left during the month
class MonthReport {
  const MonthReport({
    required this.year,
    required this.month,
    required this.rentInvoiced,
    required this.vatInvoiced,
    required this.cashIn,
    required this.cashOut,
    required this.expensesByCategory,
    required this.outstanding,
    required this.vat,
    required this.paymentCount,
    required this.reversalCount,
  });

  final int year;
  final int month;
  final Santim rentInvoiced;
  final Santim vatInvoiced;

  /// Payments received in the month, net of reversals recorded in it.
  final Santim cashIn;

  /// Approved expenses spent in the month.
  final Santim cashOut;
  final Map<ExpenseCategory, Santim> expensesByCategory;

  /// Still unpaid today on invoices due in or before this month.
  final Santim outstanding;
  final VatMonth vat;
  final int paymentCount;
  final int reversalCount;

  Santim get netCash => cashIn - cashOut;
}

bool _inMonth(DateTime d, int y, int m) => d.year == y && d.month == m;

MonthReport buildMonthReport({
  required int year,
  required int month,
  required List<InvoiceView> invoices,
  required List<Payment> payments,
  required List<Expense> expenses,
}) {
  var rent = 0, vat = 0, outstanding = 0;
  final monthEnd = DateTime(year, month + 1, 1);
  for (final v in invoices) {
    final inv = v.invoice;
    if (inv.voided) continue;
    if (inv.isFor(year, month) && !inv.isOpening) {
      rent += inv.rent;
      vat += inv.vat;
    }
    if (inv.dueDate.isBefore(monthEnd)) outstanding += v.balance;
  }
  var cashIn = 0, count = 0, reversals = 0;
  for (final p in payments) {
    if (!_inMonth(p.receivedOn, year, month)) continue;
    cashIn += p.amount;
    if (p.isReversal) {
      reversals++;
    } else {
      count++;
    }
  }
  var cashOut = 0;
  final byCat = <ExpenseCategory, Santim>{};
  for (final e in expenses) {
    if (!e.counts || !_inMonth(e.spentOn, year, month)) continue;
    cashOut += e.amount;
    byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
  }
  return MonthReport(
    year: year,
    month: month,
    rentInvoiced: rent,
    vatInvoiced: vat,
    cashIn: cashIn,
    cashOut: cashOut,
    expensesByCategory: byCat,
    outstanding: outstanding,
    vat: vatForMonth(year, month, [for (final v in invoices) v.invoice], expenses),
    paymentCount: count,
    reversalCount: reversals,
  );
}

// ── CSV exports ─────────────────────────────────────────────────────────────

String csvCell(Object? v) {
  final s = v?.toString() ?? '';
  return RegExp(r'[",\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

String _csv(List<String> header, Iterable<List<Object?>> rows) =>
    [header.join(','), for (final r in rows) r.map(csvCell).join(',')].join('\n');

String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Plain numbers with two decimals and no thousands separator, so
/// spreadsheets read them as numbers.
String _n(Santim s) => (s / 100).toStringAsFixed(2);

String rentRollCsv(List<InvoiceView> invoices, int year, int month) => _csv(
      ['invoice', 'unit', 'tenant', 'kind', 'due', 'rent', 'vat', 'total', 'paid', 'balance', 'status'],
      invoices
          .where((v) => v.invoice.isFor(year, month))
          .map((v) => [
                v.invoice.number,
                v.invoice.unitLabel,
                v.invoice.tenantName,
                v.invoice.kind.name,
                _d(v.invoice.dueDate),
                _n(v.invoice.rent),
                _n(v.invoice.vat),
                _n(v.invoice.total),
                _n(v.paid),
                _n(v.balance),
                v.status.name,
              ]),
    );

String paymentsCsv(List<Payment> payments, Map<String, String> unitLabels, int year, int month) => _csv(
      ['received', 'unit', 'amount', 'method', 'reference', 'recorded_by', 'reverses', 'note', 'id'],
      payments.where((p) => _inMonth(p.receivedOn, year, month)).map((p) => [
            _d(p.receivedOn),
            unitLabels[p.unitId] ?? p.unitId,
            _n(p.amount),
            p.method.name,
            p.reference,
            p.recordedByName,
            p.reversesPaymentId ?? '',
            p.note,
            p.id,
          ]),
    );

/// [accountNames] maps an accountId to the words a reader understands; the
/// raw id would mean nothing in a spreadsheet.
String expensesCsv(
  List<Expense> expenses,
  int year,
  int month, {
  Map<String, String> accountNames = const {},
}) =>
    _csv(
      ['spent', 'title', 'category', 'amount', 'input_vat', 'floor', 'paid_from', 'status', 'entered_by', 'decided_by'],
      expenses.where((e) => _inMonth(e.spentOn, year, month)).map((e) => [
            _d(e.spentOn),
            e.title,
            e.category.name,
            _n(e.amount),
            _n(e.inputVat),
            e.floor ?? '',
            accountNames[e.accountId] ?? e.accountId,
            e.status.name,
            e.createdByName,
            e.decidedByName ?? '',
          ]),
    );

/// One account's statement: every movement with its running balance, the way
/// the Movements table shows it. Lets an owner hand the bank a like-for-like
/// list when a gap has to be chased down.
String accountStatementCsv(List<AccountMovement> movements) => _csv(
      ['when', 'what', 'note', 'in', 'out', 'balance'],
      movements.map((m) => [
            _d(m.at),
            m.what,
            m.note,
            m.inAmount == 0 ? '' : _n(m.inAmount),
            m.outAmount == 0 ? '' : _n(m.outAmount),
            _n(m.balanceAfter),
          ]),
    );
