import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/ledger_math.dart';
import 'package:mystic_ledger_estates/domain/unit_plan.dart';
import 'package:mystic_ledger_estates/models/account.dart';
import 'package:mystic_ledger_estates/models/transfer.dart';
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

  test('sample building is the B + G + 10 preset, with some vacancies', () async {
    final s = await load();
    expect(s.ready, isTrue);
    // B, G and 1 to 10 — twelve storeys, not ten.
    expect(s.unitsByFloor.keys, hasLength(12));
    expect(s.unitsByFloor.keys, containsAll([-1, 0, 10]));
    expect(s.units, hasLength(41));
    expect(s.units.where((u) => u.type == UnitType.parking), hasLength(7));
    expect(s.unit('9-PH'), isNotNull);
    expect(s.unit('10-T'), isNotNull);
    expect(s.occupiedCount, lessThan(s.units.length));
    expect(s.myRoles, {MemberRole.owner});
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
      accountId: 'current',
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
        accountId: 'current',
        receivedOn: today,
      ),
      throwsArgumentError,
    );
  });

  test('a stakeholder cannot write', () async {
    final s = await load();
    // Everybody in the sample building owns it or keeps its books, so a
    // read-only member has to be made before one can be tested.
    await s.changeRoles(s.members.firstWhere((m) => m.uid == 'netsanet'), {MemberRole.stakeholder});
    await _settle();
    s.actAs('netsanet');
    expect(s.myRoles, {MemberRole.stakeholder});
    expect(
      () => s.addExpense(
        title: 'x',
        category: ExpenseCategory.other,
        amount: Money.birr(10),
        hasVatInvoice: false,
        accountId: 'cashbox',
        spentOn: today,
      ),
      throwsStateError,
    );
  });

  test('finance expenses above the threshold wait for an owner', () async {
    final s = await load();
    s.actAs('netsanet');
    await s.addExpense(
      title: 'Roof repair',
      category: ExpenseCategory.repairs,
      amount: Money.birr(50000),
      hasVatInvoice: true,
      accountId: 'current',
      spentOn: today,
    );
    await _settle();
    final e = s.expenses.firstWhere((x) => x.title == 'Roof repair');
    expect(e.status, ExpenseStatus.pending);
    expect(e.inputVat, Money.vatInsideGross(Money.birr(50000), 1500));
    expect(() => s.decideExpense(e, approve: true), throwsStateError); // finance can't approve

    // 50,000 is over the 30,000 threshold, so it takes TWO different owners.
    expect(s.approvalsStillNeeded(e), 2);

    s.actAs('tizita');
    await s.decideExpense(e, approve: true);
    await _settle();
    final once = s.expenses.firstWhere((x) => x.id == e.id);
    expect(once.status, ExpenseStatus.pending, reason: 'one owner is not enough');
    expect(once.approvals.keys, ['tizita']);
    expect(s.approvalsStillNeeded(once), 1);
    // The same owner cannot make up the difference by approving twice.
    expect(() => s.decideExpense(once, approve: true), throwsStateError);

    s.actAs('mekides');
    await s.decideExpense(once, approve: true);
    await _settle();
    final twice = s.expenses.firstWhere((x) => x.id == e.id);
    expect(twice.status, ExpenseStatus.approved);
    expect(twice.approvals.keys.toSet(), {'tizita', 'mekides'});
    expect(twice.decidedBy, 'mekides', reason: 'whoever completed it');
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
    // The demo now seeds ownership as company, so unsetting it first proves
    // the same point the test always has — no estimate while it is unset,
    // one once it's set — independent of where the seed itself starts.
    await s.setOwnership(OwnershipType.unset, const []);
    await _settle();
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
    // The preset puts 4 apartments on each of floors 2 to 8.
    final floor2 = groups.firstWhere((g) => g.floor == 2);
    expect(floor2.type, UnitType.apartment);
    expect(floor2.count, 4);
    expect(floor2.idRange, '2-01 … 2-04');
    // The basement is one group of 7 bays.
    final basement = groups.firstWhere((g) => g.floor == -1);
    expect(basement.type, UnitType.parking);
    expect(basement.count, 7);
    expect(groups.first.floor, -1);
  });

  test('a floor row sets size, rent and VAT for every unit on it', () async {
    final s = await load();
    await s.setFloorDefaults(
      floor: 2,
      type: UnitType.apartment,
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
      () => s.setFloorDefaults(floor: 2, type: UnitType.apartment, sizeSqm: -1),
      throwsArgumentError,
    );
    // Floor 2 is apartments; there are no offices or parking bays on it.
    await expectLater(
      () => s.setFloorDefaults(floor: 2, type: UnitType.parking, sizeSqm: 10),
      throwsArgumentError,
    );
    await expectLater(
      () => s.setFloorDefaults(floor: 2, type: UnitType.office, sizeSqm: 10),
      throwsArgumentError,
    );
  });

  test('adding parking continues the bay numbering across the building', () async {
    final s = await load();
    // The preset already laid out P1..P7, so the next bays carry on from
    // there rather than restarting per floor.
    expect(s.units.where((u) => u.type == UnitType.parking), hasLength(7));
    await s.addUnit(floor: -1, type: UnitType.parking);
    await _settle();
    await s.addUnit(floor: -1, type: UnitType.parking);
    await _settle();
    final bays = s.units.where((u) => u.type == UnitType.parking).map((u) => u.id).toList();
    expect(bays, hasLength(9));
    expect(bays, containsAll(['P8', 'P9']));
    expect(bays.toSet(), hasLength(9), reason: 'no duplicate bay ids');
  });

  // ── Step 3: shareholders ──────────────────────────────────────────────────

  test('shares must total 100% and belong to owners', () async {
    final s = await load();
    final owners = s.members.where((m) => m.roles.contains(MemberRole.owner)).toList();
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
    final notOwner = s.members.firstWhere((m) => !m.roles.contains(MemberRole.owner));
    await expectLater(
      () => s.setShares([Share(uid: notOwner.uid, bps: 10000)]),
      throwsArgumentError,
    );
    expect(s.building!.shares, hasLength(1));
  });

  test('sharesOf splits this month\'s net and always reconciles', () async {
    final s = await load();
    final owners = s.members.where((m) => m.roles.contains(MemberRole.owner)).toList();
    await s.setShares([Share(uid: owners.first.uid, bps: 10000)]);
    await _settle();
    final net = s.netThisMonthBeforeProfitTax;
    final parts = s.sharesOf(net);
    expect(parts, hasLength(1));
    expect(parts.fold<int>(0, (t, p) => t + p.amount), net);
  });

  test('the sample building splits five ways, and the parts reconcile', () async {
    final s = await load();
    expect(s.building!.shares, hasLength(5));
    expect(s.building!.shares.every((x) => x.bps == 2000), isTrue);

    final split = s.sharesOf(Money.birr(500000));
    expect(split, hasLength(5));
    expect(
      split.fold<int>(0, (t, x) => t + x.amount),
      Money.birr(500000),
      reason: 'the last holder takes the remainder so nothing is lost',
    );
  });

  test('finance cannot set the shares', () async {
    final s = await load();
    final fin = s.members.firstWhere((m) => m.roles.contains(MemberRole.finance));
    s.actAs(fin.uid);
    await _settle();
    await expectLater(
      () => s.setShares([Share(uid: fin.uid, bps: 10000)]),
      throwsA(isA<StateError>()),
    );
  });


  // ── Step 4: accounts, transfers and bank checks ───────────────────────────

  test('the sample building has accounts and a balance built from movements', () async {
    final s = await load();
    expect(s.accounts, isNotEmpty);
    final current = s.accountById('current')!;
    // Opening balance plus the seeded movements.
    expect(s.balanceFor('current'), isNot(0));
    expect(s.totalInAccounts, s.accounts.fold<int>(0, (t, a) => t + s.balanceFor(a.id)));
    expect(current.last4, hasLength(4));
  });

  test('moving money leaves one account and arrives in the other', () async {
    final s = await load();
    final before = (s.balanceFor('current'), s.balanceFor('savings'));
    await s.recordTransfer(
      fromAccountId: 'current',
      toAccountId: 'savings',
      amount: Money.birr(500000),
      reason: 'Tax reserve',
      movedOn: today,
    );
    await _settle();
    // 500,000 is far over the approval threshold, so it waits for a second
    // owner before anything moves — see the two-owner group below.
    expect(s.balanceFor('current'), before.$1);
    s.actAs('mekides');
    await s.decideTransfer(s.transfers.first, approve: true);
    await _settle();

    expect(s.balanceFor('current'), before.$1 - Money.birr(500000));
    expect(s.balanceFor('savings'), before.$2 + Money.birr(500000));
    expect(s.audit.map((a) => a.summary), anyElement(contains('Tax reserve')));
  });

  test('a transfer to the same account, with no reason, or to nowhere is refused', () async {
    final s = await load();
    await expectLater(
      () => s.recordTransfer(
          fromAccountId: 'current', toAccountId: 'current', amount: 100, reason: 'x', movedOn: today),
      throwsArgumentError,
    );
    await expectLater(
      () => s.recordTransfer(
          fromAccountId: 'current', toAccountId: 'savings', amount: 100, reason: '  ', movedOn: today),
      throwsArgumentError,
    );
    await expectLater(
      () => s.recordTransfer(
          fromAccountId: 'current', toAccountId: 'nosuch', amount: 100, reason: 'x', movedOn: today),
      throwsArgumentError,
    );
    expect(s.transfers, isEmpty);
  });

  test('a bank check records the gap and never moves money', () async {
    final s = await load();
    final balance = s.balanceFor('current');
    await s.recordReconciliation(
      accountId: 'current',
      bankSays: balance - Money.birr(2000),
      checkedOn: today,
      note: 'Bank fee?',
    );
    await _settle();
    final check = s.lastCheckFor('current')!;
    expect(check.ledgerSaid, balance);
    expect(check.gap, -Money.birr(2000));
    expect(check.matches, isFalse);
    // The balance is untouched: a check is a record, not a correction.
    expect(s.balanceFor('current'), balance);
    expect(s.audit.map((a) => a.summary), anyElement(contains('gap')));
  });

  test('a matching check reports no gap', () async {
    final s = await load();
    await s.recordReconciliation(
      accountId: 'current',
      bankSays: s.balanceFor('current'),
      checkedOn: today,
    );
    await _settle();
    expect(s.lastCheckFor('current')!.matches, isTrue);
    expect(s.audit.map((a) => a.summary), anyElement(contains('no gap')));
  });

  test('an expense and a payment must name an account that exists', () async {
    final s = await load();
    await expectLater(
      () => s.addExpense(
        title: 'Diesel',
        category: ExpenseCategory.fuel,
        amount: Money.birr(1000),
        hasVatInvoice: false,
        accountId: 'nosuch',
        spentOn: today,
      ),
      throwsArgumentError,
    );
    final unitId = s.owing.first.invoice.unitId;
    await expectLater(
      () => s.recordPayment(
        unitId: unitId,
        amount: 100,
        method: PaymentMethod.cash,
        reference: '',
        accountId: '',
        receivedOn: today,
      ),
      throwsArgumentError,
    );
  });

  test('only an owner configures an account, and last4 is four digits', () async {
    final s = await load();
    const ok = Account(id: 'extra', type: AccountType.current, bankName: '[Bank]', last4: '4321');
    await expectLater(() => s.saveAccount(ok.copyWith(last4: '12345'), isNew: true), throwsArgumentError);

    final fin = s.members.firstWhere((m) => m.roles.contains(MemberRole.finance));
    s.actAs(fin.uid);
    await _settle();
    await expectLater(() => s.saveAccount(ok, isNew: true), throwsA(isA<StateError>()));
  });

  test('a new account needs the building start date first', () async {
    final s = await load();
    expect(s.building!.goLiveDate, isNull);
    await expectLater(
      () => s.saveAccount(
        const Account(id: 'x', type: AccountType.cash, purpose: 'Petty cash'),
        isNew: true,
      ),
      throwsArgumentError,
    );

    await s.updateBuildingDetails(
      name: s.building!.name,
      city: s.building!.city,
      vatRegistered: s.building!.vatRegistered,
      approvalThreshold: s.building!.approvalThreshold,
      goLiveDate: DateTime(2026, 7, 8),
    );
    await _settle();
    await s.saveAccount(
      const Account(id: 'x', type: AccountType.cash, purpose: 'Petty cash'),
      isNew: true,
    );
    await _settle();
    expect(s.accountById('x'), isNotNull);
  });

  // ── The sample building is the preset ─────────────────────────────────────

  group('the demo seed and the preset are one building', () {
    // The seed expands mixedUseBGPlus10() rather than describing the floors
    // again, so these hold it to the preset. If the preset changes, the demo
    // follows; if someone hand-rolls the seed again, this fails.
    test('every unit id matches the preset, in the same order', () async {
      final s = await load();
      expect(
        s.units.map((u) => u.id),
        unitsFromPlans(mixedUseBGPlus10()).map((u) => u.id),
      );
    });

    test('the ninth floor is Almaz\'s tent house, and only its wording differs', () async {
      final s = await load();
      final ninth = s.unit('9-PH')!;
      expect(ninth.description, 'Tent house');
      // The type and the id come from the preset untouched, so VAT, the floor
      // map and the id rules all behave as they do anywhere else.
      expect(ninth.type, UnitType.penthouse);
      expect(ninth.floor, 9);
      expect(s.activeLeaseFor('9-PH')?.tenantName, 'Almaz');
      // She is a person, not a company, so she withholds nothing.
      expect(s.activeLeaseFor('9-PH')?.tenantWithholds, isFalse);
      // The roof terrace above her is deliberately empty.
      expect(s.activeLeaseFor('10-T'), isNull);
    });

    test('all five own it, with the books kept by two', () async {
      final s = await load();
      String? roleOf(String uid) =>
          s.members.where((m) => m.uid == uid).firstOrNull?.orderedRoles.map((r) => r.name).join('+');
      expect(s.members.map((m) => m.name), [
        'Tizita', 'Mekides', 'Samuel', 'Sintayehu', 'Almaz',
        'Netsanet', '[Outsourced accountant]', '[Stakeholder]',
      ]);
      for (final uid in ['tizita', 'mekides', 'samuel', 'sintayehu', 'almaz']) {
        expect(roleOf(uid), 'owner', reason: uid);
      }
      expect(roleOf('netsanet'), 'finance');
      expect(roleOf('accountant'), 'finance', reason: 'the accounting is outsourced');
      // One read-only member, so the role the app is arranged around can be
      // looked at rather than only described. A placeholder, like the
      // accountant: a real stakeholder is invited, not seeded.
      expect(roleOf('stakeholder'), 'stakeholder');
      // Five owners, which is what lets the demo show two-owner approval and
      // the seal; and the demo acts as an owner unless told otherwise.
      expect(s.members.where((m) => m.roles.contains(MemberRole.owner)), hasLength(5));
      expect(s.myRoles, {MemberRole.owner});
      // Each owner holds a fifth, so the Overview can say "The Five Shares".
      expect(s.building!.shares, hasLength(5));
      expect(s.building!.name, 'TAMSS');
    });

    test('VAT follows the unit type, as the design table says', () async {
      final s = await load();
      bool vat(String id) => s.unit(id)!.chargesVat;
      expect(vat('G-01'), isTrue); //  office
      expect(vat('1-01'), isTrue); //  office
      expect(vat('P1'), isTrue); //    parking
      expect(vat('10-T'), isTrue); //  terrace
      expect(vat('2-01'), isFalse); // apartment
      expect(vat('9-PH'), isFalse); // penthouse
    });

    test('shows off the features it is meant to demonstrate', () async {
      final s = await load();
      // Lease expiry: one in each window plus one already expired, so the
      // banner has something to say on first run.
      final alerts = s.expiringLeases;
      expect(alerts, isNotEmpty);
      expect(alerts.any((a) => a.expired), isTrue);
      expect(alerts.map((a) => a.window).toSet().length, greaterThan(1));
      // Withholding: the company tenants withhold, the residents do not.
      expect(s.leases.where((l) => l.tenantWithholds), isNotEmpty);
      expect(s.leases.where((l) => !l.tenantWithholds), isNotEmpty);
      // Accounts carry real balances built from the seeded movements.
      expect(s.accounts, hasLength(3));
      expect(s.totalInAccounts, isNot(0));
    });

    test('leaves empty doors so occupancy is not a flat 100%', () async {
      final s = await load();
      final vacantUnits = s.units.where((u) => s.activeLeaseFor(u.id) == null);
      expect(vacantUnits, isNotEmpty);
      expect(s.occupiedCount, greaterThan(0));
      // Parking is scarce here — only one bay is free.
      final freeBays = s.units.where(
        (u) => u.type == UnitType.parking && s.activeLeaseFor(u.id) == null,
      );
      expect(freeBays, hasLength(1));
    });
  });

  // ── Step 6: withholding on a payment ──────────────────────────────────────

  group('recording a payment with withholding', () {
    /// A unit whose lease is marked as withholding, with something owed.
    Future<(EstatesState, String)> withholdingUnit() async {
      final s = await load();
      final v = s.owing.firstWhere(
        (v) => s.activeLeaseFor(v.invoice.unitId)?.tenantWithholds == true,
      );
      return (s, v.invoice.unitId);
    }

    test('the suggestion is the rate on the rent, not on the VAT', () async {
      final (s, unitId) = await withholdingUnit();
      final rent = s.owingFor(unitId).fold<int>(0, (t, v) => t + v.invoice.rent);
      final total = s.owingFor(unitId).fold<int>(0, (t, v) => t + v.balance);
      expect(rent, lessThan(total), reason: 'this unit charges VAT');
      expect(s.suggestedWithholding(unitId), withholdingOn(rent, s.rules.withholdingRate));
    });

    test('cash plus withheld settles the invoice, and only cash hits the account', () async {
      final (s, unitId) = await withholdingUnit();
      final owed = s.owingFor(unitId).fold<int>(0, (t, v) => t + v.balance);
      final wht = s.suggestedWithholding(unitId);
      final before = s.balanceFor('current');

      await s.recordPayment(
        unitId: unitId,
        amount: owed - wht,
        method: PaymentMethod.bank,
        reference: 'FT1',
        accountId: 'current',
        receivedOn: today,
        withheldSantim: wht,
        withholdingReceiptNo: 'WH-0412',
      );
      await _settle();

      // The debt is gone...
      expect(s.owingFor(unitId), isEmpty);
      // ...but only the cash reached the bank.
      expect(s.balanceFor('current'), before + (owed - wht));
      expect(s.audit.map((a) => a.summary), anyElement(contains('WH-0412')));
    });

    test('a tenant not marked as withholding cannot withhold', () async {
      final s = await load();
      final v = s.owing.firstWhere(
        (v) => s.activeLeaseFor(v.invoice.unitId)?.tenantWithholds == false,
      );
      await expectLater(
        () => s.recordPayment(
          unitId: v.invoice.unitId,
          amount: 1000,
          method: PaymentMethod.cash,
          reference: '',
          accountId: 'current',
          receivedOn: today,
          withheldSantim: 500,
          withholdingReceiptNo: 'WH-1',
        ),
        throwsArgumentError,
      );
    });

    test('withholding without a receipt number is refused', () async {
      final (s, unitId) = await withholdingUnit();
      await expectLater(
        () => s.recordPayment(
          unitId: unitId,
          amount: 1000,
          method: PaymentMethod.bank,
          reference: '',
          accountId: 'current',
          receivedOn: today,
          withheldSantim: 500,
          withholdingReceiptNo: '   ',
        ),
        throwsArgumentError,
      );
    });

    test('a receipt number with nothing withheld is refused', () async {
      final (s, unitId) = await withholdingUnit();
      await expectLater(
        () => s.recordPayment(
          unitId: unitId,
          amount: 1000,
          method: PaymentMethod.bank,
          reference: '',
          accountId: 'current',
          receivedOn: today,
          withholdingReceiptNo: 'WH-2',
        ),
        throwsArgumentError,
      );
    });

    test('cash plus withheld cannot exceed what is owed', () async {
      final (s, unitId) = await withholdingUnit();
      final owed = s.owingFor(unitId).fold<int>(0, (t, v) => t + v.balance);
      await expectLater(
        () => s.recordPayment(
          unitId: unitId,
          amount: owed,
          method: PaymentMethod.bank,
          reference: '',
          accountId: 'current',
          receivedOn: today,
          withheldSantim: 500,
          withholdingReceiptNo: 'WH-3',
        ),
        throwsArgumentError,
      );
    });

    test('a negative withheld amount is refused', () async {
      final (s, unitId) = await withholdingUnit();
      await expectLater(
        () => s.recordPayment(
          unitId: unitId,
          amount: 1000,
          method: PaymentMethod.bank,
          reference: '',
          accountId: 'current',
          receivedOn: today,
          withheldSantim: -100,
          withholdingReceiptNo: 'WH-4',
        ),
        throwsArgumentError,
      );
    });

    test('a resident pays with no withholding, exactly as before', () async {
      final s = await load();
      final v = s.owing.firstWhere(
        (v) => s.activeLeaseFor(v.invoice.unitId)?.tenantWithholds == false,
      );
      expect(s.suggestedWithholding(v.invoice.unitId), 0);
      await s.recordPayment(
        unitId: v.invoice.unitId,
        amount: v.balance,
        method: PaymentMethod.cash,
        reference: '',
        accountId: 'cashbox',
        receivedOn: today,
      );
      await _settle();
      expect(s.invoiceViews.firstWhere((x) => x.invoice.id == v.invoice.id).balance, 0);
    });
  });


  // ── Step 7: two-owner approval on transfers ───────────────────────────────

  group('moving money above the threshold', () {
    Santim big(EstatesState s) => (s.building!.approvalThreshold) + Money.birr(1000);

    test('a small move is done as it is recorded', () async {
      final s = await load();
      final before = s.balanceFor('savings');
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: Money.birr(1000),
        reason: 'Petty top-up',
        movedOn: today,
      );
      await _settle();
      final t = s.transfers.first;
      expect(t.status, TransferStatus.approved);
      expect(s.balanceFor('savings'), before + Money.birr(1000));
    });

    test('a large move waits, and moves nothing until two owners agree', () async {
      final s = await load();
      final beforeFrom = s.balanceFor('current');
      final beforeTo = s.balanceFor('savings');
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: big(s),
        reason: 'Q2 tax advance',
        movedOn: today,
      );
      await _settle();

      final pending = s.transfers.first;
      expect(pending.status, TransferStatus.pending);
      // Recorded as owner 'tizita', so their approval is already in.
      expect(pending.approvals.keys, ['tizita']);
      expect(s.approvalsStillNeededForTransfer(pending), 1);
      // Nothing has moved — this is the difference from an expense.
      expect(s.balanceFor('current'), beforeFrom);
      expect(s.balanceFor('savings'), beforeTo);

      // The same owner cannot finish it.
      await expectLater(() => s.decideTransfer(pending, approve: true), throwsStateError);

      s.actAs('mekides');
      await s.decideTransfer(pending, approve: true);
      await _settle();
      final done = s.transfers.first;
      expect(done.status, TransferStatus.approved);
      expect(s.balanceFor('current'), beforeFrom - big(s));
      expect(s.balanceFor('savings'), beforeTo + big(s));
    });

    test('a refused move never happens, and cannot be decided twice', () async {
      final s = await load();
      final before = s.balanceFor('current');
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: big(s),
        reason: 'Not yet',
        movedOn: today,
      );
      await _settle();

      s.actAs('mekides');
      await s.decideTransfer(s.transfers.first, approve: false);
      await _settle();
      final no = s.transfers.first;
      expect(no.status, TransferStatus.rejected);
      expect(s.balanceFor('current'), before, reason: 'nothing moved');
      // The first owner's approval stays on the record.
      expect(no.approvals.keys, ['tizita']);
      await expectLater(() => s.decideTransfer(no, approve: true), throwsStateError);
    });

    test('finance cannot decide a transfer', () async {
      final s = await load();
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: big(s),
        reason: 'Q2 tax advance',
        movedOn: today,
      );
      await _settle();
      s.actAs('netsanet');
      await expectLater(
        () => s.decideTransfer(s.transfers.first, approve: true),
        throwsA(isA<StateError>()),
      );
    });

    test('a pending transfer stays out of the movements list', () async {
      final s = await load();
      final rowsBefore = s.movementsFor('current').length;
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: big(s),
        reason: 'Q2 tax advance',
        movedOn: today,
      );
      await _settle();
      expect(s.movementsFor('current'), hasLength(rowsBefore));
      expect(s.pendingTransfers, hasLength(1));
    });
  });

  // ── Step 7: supplier withholding on expenses ──────────────────────────────

  group('withholding from a supplier', () {
    test('the expense is the full bill; only the cash leaves the account', () async {
      final s = await load();
      final before = s.balanceFor('current');
      // 42,000 of elevator service: 1,260 withheld, 40,740 paid.
      final bill = Money.birr(42000);
      final wht = s.suggestedSupplierWithholding(bill, ExpenseCategory.elevator);
      expect(wht, Money.birr(1260));

      await s.addExpense(
        title: 'Elevator service · Q4',
        category: ExpenseCategory.elevator,
        amount: bill,
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: today,
        withheldSantim: wht,
        withholdingReceiptNo: 'WH-S-001',
      );
      await _settle();

      final e = s.expenses.firstWhere((x) => x.title == 'Elevator service · Q4');
      expect(e.amount, bill, reason: 'the expense is the whole bill');
      expect(e.cashPaid, Money.birr(40740));
      expect(s.balanceFor('current'), before - Money.birr(40740));
    });

    test('nothing is suggested below the threshold', () async {
      final s = await load();
      // 8,000 of cleaning is under the 10,000 services threshold.
      expect(s.suggestedSupplierWithholding(Money.birr(8000), ExpenseCategory.cleaning), 0);
      // And salaries never withhold this way.
      expect(s.suggestedSupplierWithholding(Money.birr(500000), ExpenseCategory.salaries), 0);
    });

    test('withholding needs a receipt number, and the number needs an amount', () async {
      final s = await load();
      Future<void> add({Santim withheld = 0, String receipt = ''}) => s.addExpense(
            title: 'Repairs',
            category: ExpenseCategory.repairs,
            amount: Money.birr(42000),
            hasVatInvoice: false,
            accountId: 'current',
            spentOn: today,
            withheldSantim: withheld,
            withholdingReceiptNo: receipt,
          );
      await expectLater(() => add(withheld: Money.birr(1260)), throwsArgumentError);
      await expectLater(() => add(receipt: 'WH-1'), throwsArgumentError);
    });

    test('refuses a negative amount, more than the bill, and payroll', () async {
      final s = await load();
      await expectLater(
        () => s.addExpense(
          title: 'Repairs',
          category: ExpenseCategory.repairs,
          amount: Money.birr(42000),
          hasVatInvoice: false,
          accountId: 'current',
          spentOn: today,
          withheldSantim: -1,
          withholdingReceiptNo: 'WH-1',
        ),
        throwsArgumentError,
      );
      await expectLater(
        () => s.addExpense(
          title: 'Repairs',
          category: ExpenseCategory.repairs,
          amount: Money.birr(42000),
          hasVatInvoice: false,
          accountId: 'current',
          spentOn: today,
          withheldSantim: Money.birr(50000),
          withholdingReceiptNo: 'WH-1',
        ),
        throwsArgumentError,
      );
      await expectLater(
        () => s.addExpense(
          title: 'December salaries',
          category: ExpenseCategory.salaries,
          amount: Money.birr(120000),
          hasVatInvoice: false,
          accountId: 'current',
          spentOn: today,
          withheldSantim: Money.birr(3600),
          withholdingReceiptNo: 'WH-1',
        ),
        throwsArgumentError,
      );
    });

    test('the movements row says what was withheld', () async {
      final s = await load();
      await s.addExpense(
        title: 'Elevator service · Q4',
        category: ExpenseCategory.elevator,
        amount: Money.birr(42000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: today,
        withheldSantim: Money.birr(1260),
        withholdingReceiptNo: 'WH-S-001',
      );
      await _settle();
      final row = s.movementsFor('current').firstWhere((m) => m.what.contains('Elevator service · Q4'));
      expect(row.outAmount, Money.birr(40740), reason: 'the cash, not the bill');
      expect(row.note, contains('withheld for the tax office'));
    });
  });

  test('the Overview has what it needs: balances, a bank check and the month', () async {
    final s = await load();

    // One card per account, and the total is the sum of them.
    expect(s.accounts, isNotEmpty);
    expect(
      s.totalInAccounts,
      s.accounts.fold<int>(0, (t, a) => t + s.balanceFor(a.id)),
    );

    // The sample building has been checked against the bank, so the Overview
    // can say "matched the bank on …" rather than guessing.
    final matched = s.checks.where((c) => c.matches).toList();
    expect(matched, isNotEmpty);
    expect(matched.first.checkedOn.isBefore(today), isTrue);
    expect(matched.first.gap, 0);

    // The month's figures the cards show.
    final m = s.thisMonth;
    expect(m.expected, greaterThan(0));
    expect(m.net, m.collected - m.expenses);
    expect(m.collectedPercent, inInclusiveRange(0, 100));

    // Last month's tax returns, which is what the Taxes card lists.
    final returns = s.returnsFor(today.year, today.month - 1);
    expect(returns, hasLength(4));
  });

  group('policy', () {
    test('the demo seed is two approvers and due on the 1st, same as before BuildingPolicy existed', () async {
      final s = await load();
      expect(s.policy.requiredApprovers, 2);
      expect(s.policy.defaultDueDay, 1);
      expect(s.policy.payday, isNull, reason: 'the demo never set one — last day stays the rule');
    });

    test('a large expense still needs exactly two different owners by default', () async {
      final s = await load();
      final big = Expense(
        id: 'big1',
        title: 'New lift',
        category: ExpenseCategory.repairs,
        accountId: 'current',
        amount: Money.birr(50000),
        spentOn: today,
        status: ExpenseStatus.pending,
        createdBy: 'tizita',
        createdByName: 'Tizita',
        createdAt: today,
      );
      expect(s.approvalsStillNeeded(big), 2);
    });

    test('updatePolicy changes only the given fields', () async {
      final s = await load();
      await s.updatePolicy(requiredApprovers: 1, summary: 'test');
      await _settle();
      expect(s.policy.requiredApprovers, 1);
      expect(s.policy.defaultDueDay, 1, reason: 'untouched');
    });

    test('updatePolicy refuses a required-approvers count outside 1-3', () async {
      final s = await load();
      expect(() => s.updatePolicy(requiredApprovers: 0, summary: 'test'), throwsArgumentError);
      expect(() => s.updatePolicy(requiredApprovers: 4, summary: 'test'), throwsArgumentError);
    });

    test('updatePolicy refuses a payday or due day outside 1-31', () async {
      final s = await load();
      expect(() => s.updatePolicy(payday: 0, summary: 'test'), throwsArgumentError);
      expect(() => s.updatePolicy(payday: 32, summary: 'test'), throwsArgumentError);
      expect(() => s.updatePolicy(defaultDueDay: 32, summary: 'test'), throwsArgumentError);
    });

    test('setting required approvers to one lets a single owner complete a large expense', () async {
      final s = await load();
      await s.updatePolicy(requiredApprovers: 1, summary: 'test');
      await _settle();
      final big = Expense(
        id: 'big2',
        title: 'New lift',
        category: ExpenseCategory.repairs,
        accountId: 'current',
        amount: Money.birr(50000),
        spentOn: today,
        status: ExpenseStatus.pending,
        createdBy: 'tizita',
        createdByName: 'Tizita',
        createdAt: today,
      );
      expect(s.approvalsStillNeeded(big), 1);
    });

    test('a required-approvers count of one lets the creating owner complete a large expense on the spot', () async {
      final s = await load();
      await s.updatePolicy(requiredApprovers: 1, summary: 'test');
      await _settle();
      final before = s.balanceFor('current');
      await s.addExpense(
        title: 'New lift',
        category: ExpenseCategory.repairs,
        amount: Money.birr(50000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: today,
      );
      await _settle();
      final e = s.expenses.firstWhere((x) => x.title == 'New lift');
      expect(e.status, ExpenseStatus.approved, reason: 'one owner is all the policy asks for');
      expect(e.decidedBy, 'tizita');
      expect(e.approvals.keys, ['tizita']);
      expect(s.balanceFor('current'), before - Money.birr(50000), reason: 'an approved expense counts at once');
    });

    test('a required-approvers count of three still leaves a large expense pending on the creating owner alone', () async {
      final s = await load();
      await s.updatePolicy(requiredApprovers: 3, summary: 'test');
      await _settle();
      await s.addExpense(
        title: 'New lift',
        category: ExpenseCategory.repairs,
        amount: Money.birr(50000),
        hasVatInvoice: false,
        accountId: 'current',
        spentOn: today,
      );
      await _settle();
      final e = s.expenses.firstWhere((x) => x.title == 'New lift');
      expect(e.status, ExpenseStatus.pending);
      expect(e.approvals.keys, ['tizita']);
      expect(s.approvalsStillNeeded(e), 2);
    });

    test('a required-approvers count of one lets the recording owner complete a large transfer on the spot', () async {
      final s = await load();
      await s.updatePolicy(requiredApprovers: 1, summary: 'test');
      await _settle();
      final before = s.balanceFor('savings');
      final big = (s.building!.approvalThreshold) + Money.birr(1000);
      await s.recordTransfer(
        fromAccountId: 'current',
        toAccountId: 'savings',
        amount: big,
        reason: 'Q2 tax advance',
        movedOn: today,
      );
      await _settle();
      final t = s.transfers.first;
      expect(t.status, TransferStatus.approved);
      expect(t.decidedBy, 'tizita');
      expect(s.balanceFor('savings'), before + big, reason: 'an approved transfer moves at once');
    });

    test('updatePolicy refuses a capability that is not on the list', () async {
      final s = await load();
      expect(
        () => s.updatePolicy(financeCapabilities: {'expenses-enter', 'made-up'}, summary: 'test'),
        throwsArgumentError,
      );
      expect(
        () => s.updatePolicy(stakeholderCapabilities: {'made-up'}, summary: 'test'),
        throwsArgumentError,
      );
    });

    test('by default finance cannot configure an account, a stakeholder cannot record a payment', () async {
      final s = await load();
      final fin = s.members.firstWhere((m) => m.roles.contains(MemberRole.finance));
      final stake = s.members.firstWhere((m) => m.roles.contains(MemberRole.stakeholder));
      final account = s.accounts.first;

      s.actAs(fin.uid);
      await expectLater(
        () => s.saveAccount(account.copyWith(purpose: 'Renamed'), isNew: false),
        throwsA(isA<StateError>()),
      );

      s.actAs(stake.uid);
      await expectLater(
        () => s.recordPayment(
          unitId: 'u',
          amount: 1,
          method: PaymentMethod.cash,
          reference: '',
          accountId: account.id,
          receivedOn: today,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('granting finance the settings capability lets them configure an account', () async {
      final s = await load();
      final fin = s.members.firstWhere((m) => m.roles.contains(MemberRole.finance));
      await s.updatePolicy(
        financeCapabilities: {...s.policy.financeCapabilities, 'settings'},
        summary: 'test',
      );
      await _settle();

      final account = s.accounts.first;
      s.actAs(fin.uid);
      await s.saveAccount(account.copyWith(purpose: 'Renamed by finance'), isNew: false);
      await _settle();
      expect(s.accounts.firstWhere((a) => a.id == account.id).purpose, 'Renamed by finance');
    });

    test('revoking payments from finance blocks recording one, even though they could before', () async {
      final s = await load();
      final fin = s.members.firstWhere((m) => m.roles.contains(MemberRole.finance));
      final narrowed = {...s.policy.financeCapabilities}..remove('payments');
      await s.updatePolicy(financeCapabilities: narrowed, summary: 'test');
      await _settle();

      s.actAs(fin.uid);
      await expectLater(
        () => s.recordPayment(
          unitId: 'u',
          amount: 1,
          method: PaymentMethod.cash,
          reference: '',
          accountId: s.accounts.first.id,
          receivedOn: today,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('granting a stakeholder the payments capability lets them record one', () async {
      final s = await load();
      final stake = s.members.firstWhere((m) => m.roles.contains(MemberRole.stakeholder));
      await s.updatePolicy(stakeholderCapabilities: {'payments'}, summary: 'test');
      await _settle();

      final target = s.owing.first;
      s.actAs(stake.uid);
      await s.recordPayment(
        unitId: target.invoice.unitId,
        amount: s.owingFor(target.invoice.unitId).fold<int>(0, (t, v) => t + v.balance),
        method: PaymentMethod.cash,
        reference: '',
        accountId: 'current',
        receivedOn: today,
      );
      await _settle();
      expect(s.invoiceViews.firstWhere((v) => v.invoice.id == target.invoice.id).balance, 0);
    });
  });
}
