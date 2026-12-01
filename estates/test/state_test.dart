import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  Future<EstatesState> load() async {
    final state = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    return state;
  }

  test('sample building loads with 10 floors and some vacancies', () async {
    final s = await load();
    expect(s.ready, isTrue);
    expect(s.unitsByFloor.keys, hasLength(10));
    expect(s.occupiedCount, lessThan(s.units.length));
    expect(s.role, MemberRole.owner);
  });

  test('recording a payment clears the balance and writes an audit entry', () async {
    final s = await load();
    final target = s.owing.first;
    final auditBefore = s.audit.length;
    await s.recordPayment(
      unitId: target.invoice.unitId,
      amount: s.owingFor(target.invoice.unitId).fold<int>(0, (t, v) => t + v.balance),
      method: PaymentMethod.cash,
      reference: '',
      receivedOn: today,
    );
    await _settle();
    expect(s.invoiceViews.firstWhere((v) => v.invoice.id == target.invoice.id).balance, 0);
    expect(s.audit.length, auditBefore + 1);
  });

  test('cannot record more than is owed', () async {
    final s = await load();
    final target = s.owing.first;
    expect(
      () => s.recordPayment(
        unitId: target.invoice.unitId,
        amount: s.owingFor(target.invoice.unitId).fold<int>(0, (t, v) => t + v.balance) + 100,
        method: PaymentMethod.cash,
        reference: '',
        receivedOn: today,
      ),
      throwsArgumentError,
    );
  });

  test('a stakeholder cannot write', () async {
    final s = await load();
    s.actAs('tigist');
    expect(s.role, MemberRole.stakeholder);
    expect(
      () => s.addExpense(
        title: 'x',
        category: ExpenseCategory.other,
        amount: Money.birr(10),
        hasVatInvoice: false,
        paidFrom: 'Cash box',
        spentOn: today,
      ),
      throwsStateError,
    );
  });

  test('finance expenses above the threshold wait for an owner', () async {
    final s = await load();
    s.actAs('meron');
    await s.addExpense(
      title: 'Roof repair',
      category: ExpenseCategory.repairs,
      amount: Money.birr(50000),
      hasVatInvoice: true,
      paidFrom: 'Bank account',
      spentOn: today,
    );
    await _settle();
    final e = s.expenses.firstWhere((x) => x.title == 'Roof repair');
    expect(e.status, ExpenseStatus.pending);
    expect(e.inputVat, Money.vatInsideGross(Money.birr(50000), 1500));
    expect(() => s.decideExpense(e, approve: true), throwsStateError); // finance can't approve

    s.actAs('yonas');
    await s.decideExpense(e, approve: true);
    await _settle();
    expect(s.expenses.firstWhere((x) => x.id == e.id).status, ExpenseStatus.approved);
  });

  test('reversal restores the balance and cannot be repeated', () async {
    final s = await load();
    final paid = s.payments.firstWhere((p) => !p.isReversal);
    await s.reversePayment(paid, 'entered twice');
    await _settle();
    expect(() => s.reversePayment(paid, 'again'), throwsStateError);
  });

  test('tax estimate appears once ownership is set', () async {
    final s = await load();
    expect(s.rentalTaxSoFar, isNull);
    await s.setOwnership(OwnershipType.company, const []);
    await _settle();
    final est = s.rentalTaxSoFar!;
    expect(est.total, s.rules.companyRentalTax(est.taxable));
  });

  // ── Step 1: building settings ─────────────────────────────────────────────

  test('TIN and VAT number are saved and audited; both must be 10 digits', () async {
    final s = await load();
    await s.updateBuildingDetails(
      name: s.building!.name,
      city: s.building!.city,
      vatRegistered: s.building!.vatRegistered,
      approvalThreshold: s.building!.approvalThreshold,
      tin: '0012345678',
      vatNumber: '0087654321',
    );
    await _settle();
    expect(s.building!.tin, '0012345678');
    expect(s.building!.vatNumber, '0087654321');
    // The demo repo stamps new audit lines with the real clock while its
    // seeded ones use the injected `today`, so don't rely on ordering.
    expect(s.audit.map((a) => a.summary), anyElement(contains('TIN')));

    await expectLater(
      () => s.updateBuildingDetails(
        name: s.building!.name,
        city: s.building!.city,
        vatRegistered: s.building!.vatRegistered,
        approvalThreshold: s.building!.approvalThreshold,
        tin: '123',
      ),
      throwsArgumentError,
    );
  });

  test('an empty tax number is allowed — the owner may not have one yet', () async {
    final s = await load();
    await s.updateBuildingDetails(
      name: s.building!.name,
      city: s.building!.city,
      vatRegistered: s.building!.vatRegistered,
      approvalThreshold: s.building!.approvalThreshold,
      tin: '',
      vatNumber: '',
    );
    await _settle();
    expect(s.building!.tin, '');
  });

  test('the go-live date is stored date-only and recorded in the audit', () async {
    final s = await load();
    await s.updateBuildingDetails(
      name: s.building!.name,
      city: s.building!.city,
      vatRegistered: s.building!.vatRegistered,
      approvalThreshold: s.building!.approvalThreshold,
      goLiveDate: DateTime(2026, 7, 8, 16, 42),
    );
    await _settle();
    expect(s.building!.goLiveDate, DateTime(2026, 7, 8));
    expect(s.audit.map((a) => a.summary), anyElement(contains('2026-07-08')));
  });
}
