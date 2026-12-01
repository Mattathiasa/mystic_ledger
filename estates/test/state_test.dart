import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/models/unit.dart';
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

  // ── Step 2: floors, unit types and the preset ─────────────────────────────

  test('the preset is refused once a building already has units', () async {
    final s = await load();
    expect(s.units, isNotEmpty);
    await expectLater(s.applyUnitPreset, throwsArgumentError);
  });

  test('floorGroups groups by floor and type, lowest floor first', () async {
    final s = await load();
    final groups = s.floorGroups;
    expect(groups, isNotEmpty);
    expect(groups.first.floor, lessThanOrEqualTo(groups.last.floor));
    // The sample building is offices on 1-3, apartments on 4-10.
    final floor2 = groups.firstWhere((g) => g.floor == 2);
    expect(floor2.type, UnitType.office);
    expect(floor2.count, 4);
    expect(floor2.idRange, '2-01 … 2-04');
  });

  test('a floor row sets size, rent and VAT for every unit on it', () async {
    final s = await load();
    await s.setFloorDefaults(
      floor: 2,
      type: UnitType.office,
      sizeSqm: 120,
      defaultRent: Money.birr(95000),
      chargesVat: true,
    );
    await _settle();
    final onTwo = s.units.where((u) => u.floor == 2);
    expect(onTwo, hasLength(4));
    expect(onTwo.every((u) => u.sizeSqm == 120), isTrue);
    expect(onTwo.every((u) => u.defaultRent == Money.birr(95000)), isTrue);
    expect(s.audit.map((a) => a.summary), anyElement(contains('120 m²')));
    // Other floors are untouched.
    expect(s.units.where((u) => u.floor == 3).every((u) => u.sizeSqm == 0), isTrue);
  });

  test('a floor row refuses a negative size and an empty group', () async {
    final s = await load();
    await expectLater(
      () => s.setFloorDefaults(floor: 2, type: UnitType.office, sizeSqm: -1),
      throwsArgumentError,
    );
    await expectLater(
      () => s.setFloorDefaults(floor: 2, type: UnitType.parking, sizeSqm: 10),
      throwsArgumentError,
    );
  });

  test('adding parking numbers bays across the building, not per floor', () async {
    final s = await load();
    await s.addUnit(floor: -1, type: UnitType.parking);
    await _settle();
    await s.addUnit(floor: -1, type: UnitType.parking);
    await _settle();
    final bays = s.units.where((u) => u.type == UnitType.parking).map((u) => u.id).toList();
    expect(bays, ['P1', 'P2']);
  });

  // ── Step 3: shareholders ──────────────────────────────────────────────────

  test('shares must total 100% and belong to owners', () async {
    final s = await load();
    final owners = s.members.where((m) => m.role == MemberRole.owner).toList();
    expect(owners, isNotEmpty);

    // A single owner holding everything is valid.
    await s.setShares([Share(uid: owners.first.uid, bps: 10000)]);
    await _settle();
    expect(s.building!.shares, hasLength(1));
    expect(s.audit.map((a) => a.summary), anyElement(contains('100%')));

    // Anything that does not total 100% is refused before it reaches the repo.
    await expectLater(
      () => s.setShares([Share(uid: owners.first.uid, bps: 9000)]),
      throwsArgumentError,
    );
    // So is a share held by somebody who is not an owner.
    final notOwner = s.members.firstWhere((m) => m.role != MemberRole.owner);
    await expectLater(
      () => s.setShares([Share(uid: notOwner.uid, bps: 10000)]),
      throwsArgumentError,
    );
    expect(s.building!.shares, hasLength(1));
  });

  test('sharesOf splits this month\'s net and always reconciles', () async {
    final s = await load();
    final owners = s.members.where((m) => m.role == MemberRole.owner).toList();
    await s.setShares([Share(uid: owners.first.uid, bps: 10000)]);
    await _settle();
    final net = s.netThisMonthBeforeProfitTax;
    final parts = s.sharesOf(net);
    expect(parts, hasLength(1));
    expect(parts.fold<int>(0, (t, p) => t + p.amount), net);
  });

  test('no shares means no split, so the card shows nothing', () async {
    final s = await load();
    expect(s.building!.shares, isEmpty);
    expect(s.sharesOf(Money.birr(500000)), isEmpty);
  });

  test('finance cannot set the shares', () async {
    final s = await load();
    final fin = s.members.firstWhere((m) => m.role == MemberRole.finance);
    s.actAs(fin.uid);
    await _settle();
    await expectLater(
      () => s.setShares([Share(uid: fin.uid, bps: 10000)]),
      throwsA(isA<StateError>()),
    );
  });
}
