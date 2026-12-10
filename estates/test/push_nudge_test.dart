import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  // The demo building's limit. At or above it a spend needs two owners.
  final threshold = Money.birr(30000);

  group('who gets told, and when', () {
    late List<String> told;

    Future<EstatesState> load() async {
      told = [];
      final s = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 30)),
        clock: () => DateTime(2026, 12, 30),
        nudge: (kind, docId) async => told.add(kind.name),
      );
      await _settle();
      await _settle();
      expect(s.building!.approvalThreshold, threshold, reason: 'the seed moved');
      return s;
    }

    test('a spend that needs a second owner wakes somebody', () async {
      final s = await load();
      await s.addExpense(
        title: 'Lift repair',
        category: ExpenseCategory.repairs,
        amount: Money.birr(45000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      expect(told, ['expenseApproval']);
    });

    test('a spend under the limit wakes nobody — there is no decision to make', () async {
      final s = await load();
      await s.addExpense(
        title: 'Light bulbs',
        category: ExpenseCategory.repairs,
        amount: Money.birr(400),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      expect(told, isEmpty);
    });

    test('a transfer that needs a second owner wakes somebody', () async {
      final s = await load();
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'cashbox',
        amount: Money.birr(45000),
        reason: 'Float for the month',
        movedOn: DateTime(2026, 12, 20),
      );
      await _settle();
      expect(told, ['transferApproval']);
    });

    test('a refusal tells the person who raised it', () async {
      final s = await load();
      await s.addExpense(
        title: 'Lift repair',
        category: ExpenseCategory.repairs,
        amount: Money.birr(45000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      told.clear();
      final e = s.expenses.firstWhere((x) => x.title == 'Lift repair');
      await s.decideExpense(e, approve: false);
      await _settle();
      expect(told, ['expenseDecision']);
    });

    test('one approval out of two is not news yet; the second one is', () async {
      final s = await load();
      // Finance raises it, so it carries no owner approval of its own.
      s.actAs('netsanet');
      await s.addExpense(
        title: 'Lift repair',
        category: ExpenseCategory.repairs,
        amount: Money.birr(45000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      told.clear();

      final raised = s.expenses.firstWhere((x) => x.title == 'Lift repair');
      s.actAs('tizita');
      await s.decideExpense(raised, approve: true);
      await _settle();
      expect(told, isEmpty, reason: 'still pending — nothing has been decided');

      final once = s.expenses.firstWhere((x) => x.title == 'Lift repair');
      expect(once.status, ExpenseStatus.pending);
      s.actAs('mekides');
      await s.decideExpense(once, approve: true);
      await _settle();
      expect(told, ['expenseDecision']);
    });

    test('with nobody wired in, every write still goes through', () async {
      final s = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 30)),
        clock: () => DateTime(2026, 12, 30),
      );
      await _settle();
      await _settle();
      await s.addExpense(
        title: 'Lift repair',
        category: ExpenseCategory.repairs,
        amount: Money.birr(45000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      expect(s.expenses.any((x) => x.title == 'Lift repair'), isTrue);
    });

    test('a sender that throws does not take the saved entry with it', () async {
      final s = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 30)),
        clock: () => DateTime(2026, 12, 30),
        nudge: (kind, docId) async => throw Exception('no network'),
      );
      await _settle();
      await _settle();
      await s.addExpense(
        title: 'Lift repair',
        category: ExpenseCategory.repairs,
        amount: Money.birr(45000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: DateTime(2026, 12, 20),
      );
      await _settle();
      expect(s.expenses.any((x) => x.title == 'Lift repair'), isTrue);
    });
  });
}
