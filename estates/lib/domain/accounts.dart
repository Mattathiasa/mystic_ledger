import '../models/account.dart';
import '../models/expense.dart';
import '../models/firestore_codec.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
import '../models/transfer.dart';

/// Whether an expense has taken money out of an account.
///
/// NOT the same question as `Expense.counts`, which asks whether it is a
/// deductible business expense. Finance pays first and an owner approves
/// after, so the cash is gone the moment it is paid: approval decides how the
/// expense is *treated*, not whether the money moved. Both `approved` and
/// `pending` therefore reduce a balance.
///
/// Rejected ones are left out, on the basis that a refused expense was paid
/// back. There is no refund entry in the ledger yet, so if money really did
/// leave on a rejected expense the balance will read high until one exists —
/// a known gap, not an oversight.
bool leftTheAccount(Expense e) => e.status != ExpenseStatus.rejected;

/// What one account holds, counting everything dated on or before [asOf].
///
/// Starts from [Account.openingBalance], which is the figure as it stood on
/// the building's go-live date, so only movements **after** [since] are added.
/// Pass [since] as the building's `goLiveDate`; null means count everything,
/// which is what a building that has not set a go-live date yet gets.
Santim accountBalance({
  required Account account,
  required List<Payment> payments,
  required List<Expense> expenses,
  required List<Transfer> transfers,
  DateTime? since,
  DateTime? asOf,
}) {
  bool inWindow(DateTime d) {
    final day = dateOnly(d);
    if (since != null && !day.isAfter(dateOnly(since))) return false;
    if (asOf != null && day.isAfter(dateOnly(asOf))) return false;
    return true;
  }

  var total = account.openingBalance;
  for (final p in payments) {
    // A reversal is a negative payment, so this handles both.
    if (p.accountId == account.id && inWindow(p.receivedOn)) total += p.amount;
  }
  for (final e in expenses) {
    if (e.accountId == account.id && leftTheAccount(e) && inWindow(e.spentOn)) {
      // Only the cash: tax withheld from the supplier never left the account.
      total -= e.cashPaid;
    }
  }
  for (final t in transfers) {
    // Only an approved transfer has moved anything — see `Transfer.counts`.
    if (!t.counts || !inWindow(t.movedOn)) continue;
    if (t.toAccountId == account.id) total += t.amount;
    if (t.fromAccountId == account.id) total -= t.amount;
  }
  return total;
}

/// What kind of entry a movement row came from, so the screen can colour it.
enum MovementKind { payment, reversal, expense, transferIn, transferOut, check }

/// One line of the "Movements" table: WHEN · WHAT · IN · OUT · BALANCE.
class AccountMovement {
  const AccountMovement({
    required this.at,
    required this.kind,
    required this.what,
    required this.note,
    required this.inAmount,
    required this.outAmount,
    required this.balanceAfter,
    required this.ref,
  });

  final DateTime at;
  final MovementKind kind;

  /// "Rent · G-02", "Moved to Savings", "Checked against bank".
  final String what;
  final String note;

  /// One of these is zero. A reconciliation check has both zero: it records
  /// that somebody looked, and moves nothing.
  final Santim inAmount;
  final Santim outAmount;

  /// The account's balance once this row is applied.
  final Santim balanceAfter;

  /// Document path this row came from, for the audit trail.
  final String ref;

  bool get movesMoney => inAmount != 0 || outAmount != 0;
}

/// Every movement on one account, oldest first, with a running balance.
///
/// [describePayment] and [describeExpense] turn an entry into the words the
/// table shows, so this stays free of unit labels and tenant names — the
/// caller knows those.
List<AccountMovement> accountMovements({
  required Account account,
  required List<Payment> payments,
  required List<Expense> expenses,
  required List<Transfer> transfers,
  required List<Reconciliation> reconciliations,
  required String Function(String accountId) accountName,
  String Function(Payment)? describePayment,
  String Function(Expense)? describeExpense,
  DateTime? since,
}) {
  bool after(DateTime d) => since == null || dateOnly(d).isAfter(dateOnly(since));

  // Build the rows first, then sort, then run the balance through them — a
  // running balance only means anything in date order.
  final rows = <AccountMovement>[];

  void add(DateTime at, MovementKind kind, String what, String note, Santim inA, Santim outA, String ref) {
    rows.add(AccountMovement(
      at: at,
      kind: kind,
      what: what,
      note: note,
      inAmount: inA,
      outAmount: outA,
      balanceAfter: 0,
      ref: ref,
    ));
  }

  for (final p in payments.where((p) => p.accountId == account.id && after(p.receivedOn))) {
    final words = describePayment?.call(p) ?? (p.isReversal ? 'Reversed payment' : 'Rent received');
    add(
      p.receivedOn,
      p.isReversal ? MovementKind.reversal : MovementKind.payment,
      words,
      [p.method.label, if (p.reference.isNotEmpty) p.reference, if (p.note.isNotEmpty) p.note].join(' · '),
      p.amount > 0 ? p.amount : 0,
      p.amount < 0 ? -p.amount : 0,
      'payments/${p.id}',
    );
  }

  for (final e in expenses.where((e) => e.accountId == account.id && leftTheAccount(e) && after(e.spentOn))) {
    add(
      e.spentOn,
      MovementKind.expense,
      describeExpense?.call(e) ?? e.title,
      [
        e.category.label,
        if (e.withheldSantim > 0) '${Money.format(e.withheldSantim)} withheld for the tax office',
        if (e.status == ExpenseStatus.pending) 'awaiting approval',
      ].join(' · '),
      0,
      e.cashPaid,
      'expenses/${e.id}',
    );
  }

  for (final t in transfers.where((t) => t.counts && after(t.movedOn))) {
    final incoming = t.toAccountId == account.id;
    if (!incoming && t.fromAccountId != account.id) continue;
    add(
      t.movedOn,
      incoming ? MovementKind.transferIn : MovementKind.transferOut,
      incoming ? 'Moved from ${accountName(t.fromAccountId)}' : 'Moved to ${accountName(t.toAccountId)}',
      t.reason,
      incoming ? t.amount : 0,
      incoming ? 0 : t.amount,
      'transfers/${t.id}',
    );
  }

  for (final r in reconciliations.where((r) => r.accountId == account.id && after(r.checkedOn))) {
    add(
      r.checkedOn,
      MovementKind.check,
      'Checked against bank',
      [
        'Statement said ${Money.format(r.bankSays)}',
        r.matches ? 'no gap' : 'gap ${Money.signed(r.gap)}',
        'by ${r.checkedByName}',
        if (r.note.isNotEmpty) r.note,
      ].join(' · '),
      0,
      0,
      'reconciliations/${r.id}',
    );
  }

  rows.sort((a, b) => a.at.compareTo(b.at));

  var running = account.openingBalance;
  return [
    for (final r in rows)
      AccountMovement(
        at: r.at,
        kind: r.kind,
        what: r.what,
        note: r.note,
        inAmount: r.inAmount,
        outAmount: r.outAmount,
        balanceAfter: running += r.inAmount - r.outAmount,
        ref: r.ref,
      ),
  ];
}

/// What is left in [balance] once the owners' set-aside amounts are taken
/// out. Can go negative, which is worth seeing: it means the reserves promise
/// more than the account holds.
Santim unreserved(Account account, Santim balance) => balance - account.earmarked;

/// Money that came into an account during one month.
Santim monthIn({
  required Account account,
  required List<Payment> payments,
  required List<Transfer> transfers,
  required int year,
  required int month,
}) {
  var total = 0;
  for (final p in payments) {
    if (p.accountId == account.id && p.amount > 0 && p.receivedOn.year == year && p.receivedOn.month == month) {
      total += p.amount;
    }
  }
  for (final t in transfers) {
    if (t.counts && t.toAccountId == account.id && t.movedOn.year == year && t.movedOn.month == month) {
      total += t.amount;
    }
  }
  return total;
}

/// Money that left an account during one month.
Santim monthOut({
  required Account account,
  required List<Expense> expenses,
  required List<Payment> payments,
  required List<Transfer> transfers,
  required int year,
  required int month,
}) {
  var total = 0;
  for (final e in expenses) {
    if (e.accountId == account.id && leftTheAccount(e) && e.spentOn.year == year && e.spentOn.month == month) {
      total += e.cashPaid;
    }
  }
  for (final p in payments) {
    // A reversal pays money back out of the account.
    if (p.accountId == account.id && p.amount < 0 && p.receivedOn.year == year && p.receivedOn.month == month) {
      total += -p.amount;
    }
  }
  for (final t in transfers) {
    if (t.counts && t.fromAccountId == account.id && t.movedOn.year == year && t.movedOn.month == month) {
      total += t.amount;
    }
  }
  return total;
}
