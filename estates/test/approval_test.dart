import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/models/approval.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';

void main() {
  final threshold = Money.birr(30000);

  Expense pending(Santim amount) => Expense(
        id: 'e1',
        title: 'Roof repair',
        category: ExpenseCategory.repairs,
        accountId: 'current',
        amount: amount,
        spentOn: DateTime(2026, 12, 5),
        status: ExpenseStatus.pending,
        createdBy: 'fin',
        createdByName: 'Finance',
        createdAt: DateTime(2026, 12, 5),
      );

  group('how many owners are needed', () {
    test('two at or above the threshold, one below it', () {
      expect(approvalsRequired(Money.birr(29999), threshold), 1);
      expect(approvalsRequired(threshold, threshold), 2, reason: 'at the threshold counts as above');
      expect(approvalsRequired(Money.birr(50000), threshold), 2);
    });

    test('a threshold of zero means every spend needs two', () {
      expect(approvalsRequired(1, 0), 2);
      expect(approvalsRequired(0, 0), 2);
    });

    test('a configurable requiredApprovers replaces the default two', () {
      expect(approvalsRequired(Money.birr(50000), threshold, requiredApprovers: 1), 1);
      expect(approvalsRequired(Money.birr(50000), threshold, requiredApprovers: 3), 3);
      // Below the threshold is always one, whatever the policy asks for above it.
      expect(approvalsRequired(Money.birr(29999), threshold, requiredApprovers: 3), 1);
    });
  });

  group('approving', () {
    test('one owner is not enough above the threshold', () {
      final once = pending(Money.birr(50000)).approvedBy(
        uid: 'a',
        name: 'Owner A',
        at: DateTime(2026, 12, 6),
        threshold: threshold,
      );
      expect(once.status, ExpenseStatus.pending);
      expect(once.approvals.keys, ['a']);
      // Nobody "decided" it yet — the row must not claim it was approved.
      expect(once.decidedBy, isNull);
      expect(once.decidedByName, isNull);
      expect(once.decidedAt, isNull);
    });

    test('a second, different owner completes it', () {
      final twice = pending(Money.birr(50000))
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6), threshold: threshold)
          .approvedBy(uid: 'b', name: 'Owner B', at: DateTime(2026, 12, 7), threshold: threshold);
      expect(twice.status, ExpenseStatus.approved);
      expect(twice.approvals.keys.toSet(), {'a', 'b'});
      expect(twice.decidedBy, 'b', reason: 'whoever completed it');
      expect(twice.decidedAt, DateTime(2026, 12, 7));
    });

    test('the same owner approving twice does not complete it', () {
      // The state refuses this outright; the model must not count it either,
      // because the map is keyed by uid.
      final twice = pending(Money.birr(50000))
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6), threshold: threshold)
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 7), threshold: threshold);
      expect(twice.approvals.keys, ['a']);
      expect(twice.status, ExpenseStatus.pending);
    });

    test('a policy of one approver completes it on the first owner', () {
      final once = pending(Money.birr(50000)).approvedBy(
        uid: 'a',
        name: 'Owner A',
        at: DateTime(2026, 12, 6),
        threshold: threshold,
        requiredApprovers: 1,
      );
      expect(once.status, ExpenseStatus.approved);
      expect(once.decidedBy, 'a');
    });

    test('a policy of three approvers needs a third, different owner', () {
      final twice = pending(Money.birr(50000))
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6), threshold: threshold, requiredApprovers: 3)
          .approvedBy(uid: 'b', name: 'Owner B', at: DateTime(2026, 12, 7), threshold: threshold, requiredApprovers: 3);
      expect(twice.status, ExpenseStatus.pending);
      final thrice = twice.approvedBy(
        uid: 'c',
        name: 'Owner C',
        at: DateTime(2026, 12, 8),
        threshold: threshold,
        requiredApprovers: 3,
      );
      expect(thrice.status, ExpenseStatus.approved);
      expect(thrice.decidedBy, 'c');
    });

    test('below the threshold one owner completes it', () {
      final once = pending(Money.birr(5000)).approvedBy(
        uid: 'a',
        name: 'Owner A',
        at: DateTime(2026, 12, 6),
        threshold: threshold,
      );
      expect(once.status, ExpenseStatus.approved);
      expect(once.decidedBy, 'a');
    });
  });

  group('rejecting', () {
    test('one owner alone can refuse, whatever the amount', () {
      for (final amount in [Money.birr(5000), Money.birr(500000)]) {
        final no = pending(amount).rejectedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6));
        expect(no.status, ExpenseStatus.rejected);
        expect(no.decidedBy, 'a');
      }
    });

    test('refusing keeps whatever approvals were already given, on the record', () {
      final no = pending(Money.birr(500000))
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6), threshold: threshold)
          .rejectedBy(uid: 'b', name: 'Owner B', at: DateTime(2026, 12, 7));
      expect(no.status, ExpenseStatus.rejected);
      expect(no.approvals.keys, ['a'], reason: 'A said yes before B said no');
      expect(no.decidedBy, 'b');
    });

    test('a rejected expense does not count as money out of the account', () {
      final no = pending(Money.birr(50000)).rejectedBy(uid: 'a', name: 'A', at: DateTime(2026, 12, 6));
      expect(no.counts, isFalse);
    });
  });

  group('round-trip', () {
    test('approvals survive toMap/fromMap with their names and times', () {
      final twice = pending(Money.birr(50000))
          .approvedBy(uid: 'a', name: 'Owner A', at: DateTime(2026, 12, 6), threshold: threshold)
          .approvedBy(uid: 'b', name: 'Owner B', at: DateTime(2026, 12, 7), threshold: threshold);
      final back = Expense.fromMap('e1', twice.toMap());
      expect(back.approvals.keys.toSet(), {'a', 'b'});
      expect(back.approvals['a']!.name, 'Owner A');
      expect(back.approvals['b']!.at, DateTime(2026, 12, 7));
      expect(back.status, ExpenseStatus.approved);
    });

    test('a document with no approvals field reads as none', () {
      final map = pending(Money.birr(50000)).toMap()..remove('approvals');
      expect(Expense.fromMap('e1', map).approvals, isEmpty);
    });
  });
}
