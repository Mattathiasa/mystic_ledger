import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/setup_progress.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/domain/unit_plan.dart';
import 'package:mystic_ledger_estates/models/account.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/deadline.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/staff.dart';
import 'package:mystic_ledger_estates/models/unit.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

void main() {
  const members = [
    Member(uid: 'a', name: 'An owner', email: 'a@x.et', roles: {MemberRole.owner}),
    Member(uid: 'b', name: 'Another owner', email: 'b@x.et', roles: {MemberRole.owner}),
  ];

  const fresh = Building(
    id: 'b',
    name: '[Building name]',
    city: 'Addis Ababa',
    floorCount: 10,
    ownership: OwnershipType.unset,
    coOwners: [],
    vatRegistered: false,
    approvalThreshold: 3000000,
    createdBy: 'a',
  );

  final ready = fresh.copyWith(
    name: 'The Tower',
    tin: '0012345678',
    ownership: OwnershipType.company,
    goLiveDate: DateTime(2026, 7, 8),
    shares: const [Share(uid: 'a', bps: 6000), Share(uid: 'b', bps: 4000)],
    taxRules: TaxRules.ethiopia2025,
  );

  const account = Account(
    id: 'current',
    type: AccountType.current,
    bankName: 'A bank',
    last4: '1234',
    purpose: 'Rent in, bills out',
  );

  final units = unitsFromPlans(mixedUseBGPlus10());

  Lease leaseOn(String unitId, {int rent = 20000}) => Lease(
        id: 'L$unitId',
        unitId: unitId,
        tenantName: 'A tenant',
        monthlyRent: Money.birr(rent),
        dueDay: 1,
        start: DateTime(2026, 7, 8),
      );

  List<SetupStep> progress({
    Building? building,
    List<Account> accounts = const [account],
    List<Unit>? units_,
    List<Lease> leases = const [],
    List<Staff> staff = const [],
    List<Deadline> deadlines = const [],
    bool sealed = false,
  }) =>
      setupProgress(
        building: building ?? ready,
        accounts: accounts,
        units: units_ ?? units,
        leases: leases,
        staff: staff,
        deadlines: deadlines,
        members: members,
        openingSealed: sealed,
      );

  SetupStep stepOf(List<SetupStep> steps, SetupStepId id) => steps.firstWhere((s) => s.id == id);

  test('a placeholder is not a name', () {
    // The sample building and a half-finished one carry a `[placeholder]`,
    // which the setup strip and the Overview's title both have to see through.
    expect(fresh.isNamed, isFalse);
    expect(fresh.copyWith(name: '   ').isNamed, isFalse);
    expect(fresh.copyWith(name: 'TAMSS').isNamed, isTrue);
  });

  test('eight steps, numbered 1 to 8, in the order the design shows', () {
    final steps = progress();
    expect(steps, hasLength(8));
    expect(steps.map((s) => s.number), [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(steps.map((s) => s.id), [
      SetupStepId.building,
      SetupStepId.shareholders,
      SetupStepId.accounts,
      SetupStepId.units,
      SetupStepId.leases,
      SetupStepId.staff,
      SetupStepId.rules,
      SetupStepId.seal,
    ]);
  });

  test('a brand-new building has everything to do, and says what is missing', () {
    final steps = progress(building: fresh, accounts: const [], units_: const []);
    final b = stepOf(steps, SetupStepId.building);
    expect(b.state, SetupState.todo, reason: 'nothing it asks for has been entered');
    expect(b.why, contains('TIN'));
    expect(b.why, contains('who owns it in law'));
    expect(stepOf(steps, SetupStepId.shareholders).state, SetupState.todo);
    expect(stepOf(steps, SetupStepId.units).state, SetupState.todo);
    expect(stepOf(steps, SetupStepId.staff).state, SetupState.todo);
  });

  test('bank accounts cannot start before the start date is set', () {
    final steps = progress(building: fresh.copyWith(
        name: 'The Tower',
        tin: '0012345678',
        ownership: OwnershipType.company,
        shares: const [Share(uid: 'a', bps: 6000), Share(uid: 'b', bps: 4000)],
        taxRules: TaxRules.ethiopia2025,
      ), accounts: const []);
    final a = stepOf(steps, SetupStepId.accounts);
    expect(a.state, SetupState.needed, reason: 'an opening balance needs a day to be true on');
    expect(a.why, contains('start date'));
  });

  test('shares that do not add up to 100% block the seal', () {
    final steps = progress(
      building: ready.copyWith(shares: const [Share(uid: 'a', bps: 6000)]),
      leases: [leaseOn('G-01')],
    );
    expect(stepOf(steps, SetupStepId.shareholders).state, SetupState.needed);
    expect(stepOf(steps, SetupStepId.shareholders).why, contains('100%'));
    final seal = stepOf(steps, SetupStepId.seal);
    expect(seal.state, SetupState.needed);
    expect(seal.why, contains('shareholders'));
    expect(canSealOpening(steps), isFalse);
  });

  test('a lease with no rent is a blocker; empty units are not', () {
    final blocked = progress(leases: [leaseOn('G-01', rent: 0)]);
    expect(stepOf(blocked, SetupStepId.leases).state, SetupState.needed);
    expect(stepOf(blocked, SetupStepId.leases).why, contains('no rent'));
    expect(canSealOpening(blocked), isFalse);

    final some = progress(leases: [leaseOn('G-01'), leaseOn('G-02')]);
    final leases = stepOf(some, SetupStepId.leases);
    expect(leases.state, SetupState.inProgress);
    expect(leases.why, contains('units have none'));
    expect(canSealOpening(some), isTrue, reason: 'a building may have vacancies');
  });

  test('every unit let reads as done', () {
    final steps = progress(leases: [for (final u in units) leaseOn(u.id)]);
    expect(stepOf(steps, SetupStepId.leases).state, SetupState.done);
    expect(stepOf(steps, SetupStepId.leases).why, contains('Every unit'));
  });

  test('no staff at all does not block the seal', () {
    final steps = progress(leases: [leaseOn('G-01')]);
    expect(stepOf(steps, SetupStepId.staff).state, SetupState.todo);
    expect(canSealOpening(steps), isTrue);
  });

  test('tax & rules needs both the rates confirmed and a date from the accountant', () {
    final neither = progress(building: ready.copyWith(defaultTaxRules: true));
    expect(stepOf(neither, SetupStepId.rules).state, SetupState.todo);
    expect(stepOf(neither, SetupStepId.rules).why, contains("app's own reading"));

    final ratesOnly = progress();
    expect(stepOf(ratesOnly, SetupStepId.rules).state, SetupState.inProgress);

    final both = progress(deadlines: [
      Deadline(id: 'd1', title: 'VAT return', dueDate: DateTime(2026, 12, 30), createdByName: 'Accountant'),
    ]);
    expect(stepOf(both, SetupStepId.rules).state, SetupState.done);
  });

  test('the seal waits for the four steps the opening position is worked out from', () {
    final noUnits = progress(units_: const []);
    final seal = stepOf(noUnits, SetupStepId.seal);
    expect(seal.state, SetupState.todo);
    expect(seal.why, contains('4 · Floors & units'));
    expect(canSealOpening(noUnits), isFalse);

    final ok = progress();
    expect(stepOf(ok, SetupStepId.seal).state, SetupState.inProgress);
    expect(stepOf(ok, SetupStepId.seal).why, contains('Two owners'));
    expect(canSealOpening(ok), isTrue);
  });

  test('once sealed, the last step is done and nothing can be sealed again', () {
    final steps = progress(sealed: true);
    expect(stepOf(steps, SetupStepId.seal).state, SetupState.done);
    expect(canSealOpening(steps), isFalse);
  });

  test('stepsDone counts for the "N of 8" on the button', () {
    expect(stepsDone(progress(building: fresh, accounts: const [], units_: const [])), lessThan(4));
    final all = progress(
      leases: [for (final u in units) leaseOn(u.id)],
      staff: [
        Staff(id: 's1', name: 'A guard', role: 'Guard', monthlyGross: Money.birr(6000), startedOn: DateTime(2026, 7, 8)),
      ],
      deadlines: [
        Deadline(id: 'd1', title: 'VAT return', dueDate: DateTime(2026, 12, 30), createdByName: 'Accountant'),
      ],
      sealed: true,
    );
    expect(stepsDone(all), 8);
  });

  test('the sample building is most of the way through its own setup', () async {
    final today = DateTime(2026, 12, 15);
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final steps = s.setupSteps;
    expect(steps, hasLength(8));
    expect(stepOf(steps, SetupStepId.units).state, SetupState.done);
    expect(stepOf(steps, SetupStepId.leases).state, SetupState.inProgress, reason: 'the demo has vacancies');
    expect(stepOf(steps, SetupStepId.staff).state, SetupState.done);
    // The demo deliberately leaves the building's own details blank, so the
    // strip has something to ask for.
    expect(stepOf(steps, SetupStepId.building).state, isNot(SetupState.done));
  });
}
