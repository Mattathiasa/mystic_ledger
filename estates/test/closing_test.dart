import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  Future<EstatesState> load() async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    return s;
  }

  test('a month that has not ended cannot be closed', () async {
    final s = await load();
    expect(() => s.closeMonth(2026, 12), throwsArgumentError);
  });

  test('closing November blocks entries dated in November, not December', () async {
    final s = await load();
    await s.closeMonth(2026, 11);
    await _settle();
    expect(s.closedThrough, DateTime(2026, 11, 30));

    final unit = s.owing.first.invoice.unitId;
    expect(
      () => s.recordPayment(unitId: unit, amount: 100, method: PaymentMethod.cash, reference: '', accountId: 'current', receivedOn: DateTime(2026, 11, 20)),
      throwsArgumentError,
    );
    expect(
      () => s.addExpense(
        title: 'Late receipt',
        category: ExpenseCategory.other,
        amount: Money.birr(100),
        hasVatInvoice: false,
        accountId: 'cashbox',
        spentOn: DateTime(2026, 11, 29),
      ),
      throwsArgumentError,
    );
    await s.recordPayment(unitId: unit, amount: 100, method: PaymentMethod.cash, reference: '', accountId: 'current', receivedOn: DateTime(2026, 12, 2));
  });

  test('pending expenses must be decided before their month closes', () async {
    final s = await load();
    s.actAs('netsanet');
    await s.addExpense(
      title: 'Roof',
      category: ExpenseCategory.repairs,
      amount: Money.birr(90000),
      hasVatInvoice: false,
      accountId: 'current',
      spentOn: DateTime(2026, 11, 15),
    );
    await _settle();
    s.actAs('tizita');
    expect(() => s.closeMonth(2026, 11), throwsArgumentError);
  });

  test('reopening opens only the latest closed month', () async {
    final s = await load();
    await s.closeMonth(2026, 11);
    await _settle();
    await s.reopenLastMonth();
    await _settle();
    expect(s.closedThrough, DateTime(2026, 10, 31));
  });
}
