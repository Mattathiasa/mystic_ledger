import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/accounts.dart';
import 'package:mystic_ledger_estates/models/account.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/models/reconciliation.dart';
import 'package:mystic_ledger_estates/models/transfer.dart';

void main() {
  final goLive = DateTime(2026, 7, 8);

  const current = Account(
    id: 'current',
    type: AccountType.current,
    bankName: '[Bank]',
    last4: '1234',
    openingBalance: 100000000, // 1,000,000 birr
    purpose: 'Rent in, bills out',
  );

  Payment pay(String id, Santim amount, int day, {String account = 'current', String? reverses}) => Payment(
        id: id,
        unitId: 'G-01',
        accountId: account,
        allocations: {'inv': amount},
        amount: amount,
        method: PaymentMethod.bank,
        receivedOn: DateTime(2026, 12, day),
        recordedBy: 'fin',
        recordedByName: 'Finance',
        recordedAt: DateTime(2026, 12, day),
        reversesPaymentId: reverses,
      );

  Expense spend(String id, Santim amount, int day,
          {String account = 'current', ExpenseStatus status = ExpenseStatus.approved}) =>
      Expense(
        id: id,
        title: 'Diesel',
        category: ExpenseCategory.fuel,
        accountId: account,
        amount: amount,
        spentOn: DateTime(2026, 12, day),
        status: status,
        createdBy: 'fin',
        createdByName: 'Finance',
        createdAt: DateTime(2026, 12, day),
      );

  Transfer move(String id, Santim amount, int day, {String from = 'current', String to = 'savings'}) => Transfer(
        id: id,
        fromAccountId: from,
        toAccountId: to,
        amount: amount,
        reason: 'Tax reserve',
        movedOn: DateTime(2026, 12, day),
        recordedBy: 'fin',
        recordedByName: 'Finance',
        recordedAt: DateTime(2026, 12, day),
      );

  Santim balance({
    List<Payment> payments = const [],
    List<Expense> expenses = const [],
    List<Transfer> transfers = const [],
    Account account = current,
    DateTime? asOf,
  }) =>
      accountBalance(
        account: account,
        payments: payments,
        expenses: expenses,
        transfers: transfers,
        since: goLive,
        asOf: asOf,
      );

  group('balance', () {
    test('an account with no movements holds its opening balance', () {
      expect(balance(), current.openingBalance);
    });

    test('payments add and reversals take back out', () {
      final b = balance(payments: [
        pay('p1', Money.birr(134400), 30),
        pay('p2', -Money.birr(34400), 31, reverses: 'p1'),
      ]);
      expect(b, current.openingBalance + Money.birr(100000));
    });

    test('approved AND pending expenses leave the account; rejected do not', () {
      // Cash goes when finance pays. Approval decides how the expense is
      // treated, not whether the money moved.
      final b = balance(expenses: [
        spend('e1', Money.birr(18500), 30),
        spend('e2', Money.birr(46000), 30, status: ExpenseStatus.pending),
        spend('e3', Money.birr(99000), 30, status: ExpenseStatus.rejected),
      ]);
      expect(b, current.openingBalance - Money.birr(18500) - Money.birr(46000));
    });

    test('a transfer leaves one account and arrives in the other', () {
      const savings = Account(id: 'savings', type: AccountType.savings, bankName: '[Bank]', last4: '5678');
      final t = [move('t1', Money.birr(500000), 27)];
      expect(balance(transfers: t), current.openingBalance - Money.birr(500000));
      expect(balance(account: savings, transfers: t), Money.birr(500000));
    });

    test('another account\'s movements are ignored', () {
      final b = balance(
        payments: [pay('p1', Money.birr(50000), 30, account: 'cashbox')],
        expenses: [spend('e1', Money.birr(9000), 30, account: 'cashbox')],
      );
      expect(b, current.openingBalance);
    });

    test('movements on or before go-live are already in the opening balance', () {
      final before = accountBalance(
        account: current,
        payments: [
          // On go-live day itself: counted as already included.
          Payment(
            id: 'old',
            unitId: 'G-01',
            accountId: 'current',
            allocations: const {},
            amount: Money.birr(777),
            method: PaymentMethod.bank,
            receivedOn: goLive,
            recordedBy: 'fin',
            recordedByName: 'Finance',
            recordedAt: goLive,
          ),
        ],
        expenses: const [],
        transfers: const [],
        since: goLive,
      );
      expect(before, current.openingBalance);
    });

    test('asOf ignores anything dated after it', () {
      final payments = [pay('p1', Money.birr(10000), 5), pay('p2', Money.birr(20000), 25)];
      expect(
        balance(payments: payments, asOf: DateTime(2026, 12, 10)),
        current.openingBalance + Money.birr(10000),
      );
      expect(balance(payments: payments), current.openingBalance + Money.birr(30000));
    });
  });

  group('movements', () {
    List<AccountMovement> rows({
      List<Payment> payments = const [],
      List<Expense> expenses = const [],
      List<Transfer> transfers = const [],
      List<Reconciliation> checks = const [],
    }) =>
        accountMovements(
          account: current,
          payments: payments,
          expenses: expenses,
          transfers: transfers,
          reconciliations: checks,
          accountName: (id) => id == 'savings' ? 'Savings' : 'Current',
          since: goLive,
        );

    test('are oldest first and the running balance ends at the real balance', () {
      final payments = [pay('p1', Money.birr(134400), 30), pay('p2', Money.birr(32000), 29)];
      final expenses = [spend('e1', Money.birr(18500), 30)];
      final transfers = [move('t1', Money.birr(500000), 27)];

      final out = rows(payments: payments, expenses: expenses, transfers: transfers);
      expect(out, hasLength(4));
      for (var i = 1; i < out.length; i++) {
        expect(out[i].at.isBefore(out[i - 1].at), isFalse, reason: 'row $i is out of order');
      }
      expect(
        out.last.balanceAfter,
        balance(payments: payments, expenses: expenses, transfers: transfers),
      );
    });

    test('a transfer reads as out of this account and into the other', () {
      final out = rows(transfers: [move('t1', Money.birr(500000), 27)]);
      expect(out.single.kind, MovementKind.transferOut);
      expect(out.single.what, 'Moved to Savings');
      expect(out.single.outAmount, Money.birr(500000));
      expect(out.single.inAmount, 0);

      final incoming = rows(transfers: [move('t2', Money.birr(100000), 27, from: 'savings', to: 'current')]);
      expect(incoming.single.kind, MovementKind.transferIn);
      expect(incoming.single.what, 'Moved from Savings');
      expect(incoming.single.inAmount, Money.birr(100000));
    });

    test('a bank check is a marker row that moves nothing', () {
      final out = rows(checks: [
        Reconciliation(
          id: 'c1',
          accountId: 'current',
          bankSays: Money.birr(1136400),
          ledgerSaid: Money.birr(1136400),
          checkedOn: DateTime(2026, 12, 28),
          checkedBy: 'owner',
          checkedByName: 'An owner',
          checkedAt: DateTime(2026, 12, 28),
        ),
      ]);
      expect(out.single.kind, MovementKind.check);
      expect(out.single.movesMoney, isFalse);
      expect(out.single.balanceAfter, current.openingBalance);
      expect(out.single.note, contains('no gap'));
    });

    test('a check with a gap says so, with the sign', () {
      final out = rows(checks: [
        Reconciliation(
          id: 'c1',
          accountId: 'current',
          bankSays: Money.birr(998000),
          ledgerSaid: Money.birr(1000000),
          checkedOn: DateTime(2026, 12, 28),
          checkedBy: 'owner',
          checkedByName: 'An owner',
          checkedAt: DateTime(2026, 12, 28),
        ),
      ]);
      expect(out.single.note, contains('gap −2,000'));
    });

    test('a pending expense is marked as awaiting approval', () {
      final out = rows(expenses: [spend('e1', Money.birr(46000), 30, status: ExpenseStatus.pending)]);
      expect(out.single.note, contains('awaiting approval'));
    });
  });

  group('month in and out', () {
    test('count only this month, and a reversal counts as money out', () {
      final payments = [
        pay('p1', Money.birr(100000), 5),
        pay('p2', -Money.birr(20000), 6, reverses: 'p1'),
      ];
      expect(
        monthIn(account: current, payments: payments, transfers: const [], year: 2026, month: 12),
        Money.birr(100000),
      );
      expect(
        monthOut(
          account: current,
          expenses: [spend('e1', Money.birr(18500), 7)],
          payments: payments,
          transfers: [move('t1', Money.birr(500000), 8)],
          year: 2026,
          month: 12,
        ),
        Money.birr(18500) + Money.birr(20000) + Money.birr(500000),
      );
      expect(
        monthIn(account: current, payments: payments, transfers: const [], year: 2026, month: 11),
        0,
      );
    });
  });

  group('earmarks', () {
    test('unreserved is what is left after the set-aside amounts', () {
      const a = Account(
        id: 'savings',
        type: AccountType.savings,
        bankName: '[Bank]',
        last4: '5678',
        earmarks: [
          Earmark(label: 'Q2 profit tax advance', amount: 31000000),
          Earmark(label: 'Elevator & facade reserve', amount: 150000000),
        ],
      );
      expect(a.earmarked, 181000000);
      expect(unreserved(a, Money.birr(3600000)), 360000000 - 181000000);
    });

    test('reserves promising more than the account holds go negative, visibly', () {
      const a = Account(
        id: 'savings',
        type: AccountType.savings,
        earmarks: [Earmark(label: 'Reserve', amount: 50000000)],
      );
      expect(unreserved(a, Money.birr(100000)), lessThan(0));
    });
  });

  group('account validation', () {
    test('only the last four digits are accepted', () {
      expect(const Account(id: 'a', type: AccountType.current, bankName: 'B', last4: '1234').problem, isNull);
      expect(const Account(id: 'a', type: AccountType.current, bankName: 'B', last4: '12345').problem, isNotNull);
      expect(
        const Account(id: 'a', type: AccountType.current, bankName: 'B', last4: '1000200030004000').problem,
        contains('last 4 digits'),
      );
    });

    test('a bank account needs a bank; a cash box does not', () {
      expect(const Account(id: 'a', type: AccountType.current).problem, contains('Which bank'));
      expect(const Account(id: 'a', type: AccountType.cash).problem, isNull);
    });

    test('a set-aside amount needs a name and cannot be negative', () {
      const base = Account(id: 'a', type: AccountType.cash);
      expect(base.copyWith(earmarks: [const Earmark(label: '', amount: 100)]).problem, isNotNull);
      expect(base.copyWith(earmarks: [const Earmark(label: 'R', amount: -1)]).problem, isNotNull);
    });

    test('the subtitle shows the bank and masked digits, never the number', () {
      const a = Account(id: 'a', type: AccountType.current, bankName: 'CBE · Bole', last4: '1234');
      expect(a.subtitle, 'CBE · Bole · ••••1234');
      expect(const Account(id: 'b', type: AccountType.cash).subtitle, '');
    });
  });

  group('transfer validation', () {
    Transfer t({Santim amount = 100, String from = 'a', String to = 'b', String reason = 'why'}) => Transfer(
          id: 't',
          fromAccountId: from,
          toAccountId: to,
          amount: amount,
          reason: reason,
          movedOn: DateTime(2026, 12, 1),
          recordedBy: 'u',
          recordedByName: 'U',
          recordedAt: DateTime(2026, 12, 1),
        );

    test('refuses a non-positive amount, the same account twice and no reason', () {
      expect(t().problem, isNull);
      expect(t(amount: 0).problem, isNotNull);
      expect(t(amount: -100).problem, isNotNull);
      expect(t(to: 'a').problem, contains('came from'));
      expect(t(reason: '  ').problem, contains('why'));
    });
  });

  group('reconciliation', () {
    Reconciliation c(Santim bank, Santim ledger) => Reconciliation(
          id: 'c',
          accountId: 'a',
          bankSays: bank,
          ledgerSaid: ledger,
          checkedOn: DateTime(2026, 12, 28),
          checkedBy: 'u',
          checkedByName: 'U',
          checkedAt: DateTime(2026, 12, 28),
        );

    test('the gap is the bank minus the ledger, and zero means matched', () {
      expect(c(1000, 1000).gap, 0);
      expect(c(1000, 1000).matches, isTrue);
      expect(c(998000, 1000000).gap, -2000);
      expect(c(1002000, 1000000).gap, 2000);
      expect(c(998000, 1000000).matches, isFalse);
    });
  });
}
