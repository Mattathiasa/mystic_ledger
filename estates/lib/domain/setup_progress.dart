import '../models/account.dart';
import '../models/building.dart';
import '../models/deadline.dart';
import '../models/lease.dart';
import '../models/member.dart';
import '../models/staff.dart';
import '../models/unit.dart';
import 'shares.dart';

/// The eight steps of moving a real building into the ledger, and how far
/// each has got. The Admin screen is one long page; this is the strip across
/// the top of it that says what is left.
enum SetupStepId { building, shareholders, accounts, units, leases, staff, rules, seal }

/// How far a step has got.
///
/// [needed] is the only blocking state: it means something already entered
/// is incomplete or contradictory, and the opening position cannot be sealed
/// until it is sorted out. [todo] is simply untouched.
enum SetupState { done, inProgress, needed, todo }

class SetupStep {
  const SetupStep({
    required this.id,
    required this.number,
    required this.name,
    required this.state,
    required this.why,
  });

  final SetupStepId id;

  /// 1–8, as the design numbers the sections.
  final int number;

  /// 'Building', 'Shareholders', …
  final String name;
  final SetupState state;

  /// One line saying what is still missing, or what is in place.
  final String why;
}

/// Where the building's setup stands, worked out from what is actually
/// entered — never from a checklist somebody ticked.
///
/// Two of the eight are deliberately not required before sealing: a building
/// may have vacant units, and it may have no staff at all. Everything else
/// has to be in place, because the opening position is worked out from it.
///
/// [openingSealed] is passed in rather than read off the building, because
/// sealing is recorded by the step that implements it.
List<SetupStep> setupProgress({
  required Building building,
  required List<Account> accounts,
  required List<Unit> units,
  required List<Lease> leases,
  required List<Staff> staff,
  required List<Deadline> deadlines,
  required List<Member> members,
  required bool openingSealed,
}) {
  final b = building;

  // ── 1 · Building & Company ────────────────────────────────────────────
  final named = b.name.trim().isNotEmpty && !b.name.startsWith('[');
  final hasTin = b.tin.length == 10;
  final knowsOwner = b.ownership != OwnershipType.unset;
  final hasGoLive = b.goLiveDate != null;
  final buildingBits = [named, hasTin, knowsOwner, hasGoLive];
  final buildingDone = buildingBits.every((x) => x);
  final buildingWhy = buildingDone
      ? 'Name, tax number, legal form and start date are all in.'
      : [
          if (!named) 'the building\'s name',
          if (!hasTin) 'the 10-digit TIN',
          if (!knowsOwner) 'who owns it in law',
          if (!hasGoLive) 'the start date',
        ].join(', ');

  // ── 2 · Shareholders ─────────────────────────────────────────────────
  final sharesProblemText = sharesProblem(b.shares, members: members);
  final sharesState = b.shares.isEmpty
      ? SetupState.todo
      : (sharesProblemText == null ? SetupState.done : SetupState.needed);

  // ── 3 · Bank accounts ────────────────────────────────────────────────
  final SetupState accountsState;
  final String accountsWhy;
  if (!hasGoLive) {
    accountsState = SetupState.needed;
    accountsWhy = 'Set the start date first — an opening balance needs a day to be true on.';
  } else if (accounts.isEmpty) {
    accountsState = SetupState.todo;
    accountsWhy = 'Add the current account, the savings account and any cash box.';
  } else {
    final unnamed = accounts.where((a) => a.type.isBank && a.bankName.trim().isEmpty).length;
    accountsState = unnamed == 0 ? SetupState.done : SetupState.needed;
    accountsWhy = unnamed == 0
        ? '${accounts.length} accounts, with what each held on the start date.'
        : '$unnamed ${unnamed == 1 ? 'account has' : 'accounts have'} no bank name.';
  }

  // ── 4 · Floors & units ───────────────────────────────────────────────
  final unitsState = units.isEmpty ? SetupState.todo : SetupState.done;

  // ── 5 · Tenants & leases ─────────────────────────────────────────────
  final let = {for (final l in leases) l.unitId};
  final rentless = leases.where((l) => l.monthlyRent <= 0).length;
  final empty = units.where((u) => !let.contains(u.id)).length;
  final SetupState leasesState;
  final String leasesWhy;
  if (leases.isEmpty) {
    leasesState = SetupState.todo;
    leasesWhy = 'Add a lease for every unit that is let, with what the tenant owed on the start date.';
  } else if (rentless > 0) {
    leasesState = SetupState.needed;
    leasesWhy = '$rentless ${rentless == 1 ? 'lease has' : 'leases have'} no rent, so nothing can be invoiced.';
  } else if (empty > 0) {
    leasesState = SetupState.inProgress;
    leasesWhy = '${leases.length} leases · $empty ${empty == 1 ? 'unit has' : 'units have'} none, '
        'which is right if they are empty.';
  } else {
    leasesState = SetupState.done;
    leasesWhy = 'Every unit has a lease.';
  }

  // ── 6 · Staff ────────────────────────────────────────────────────────
  final staffState = staff.isEmpty ? SetupState.todo : SetupState.done;

  // ── 7 · Tax & rules ──────────────────────────────────────────────────
  final ratesReviewed = b.taxRules != null;
  final hasDeadline = deadlines.isNotEmpty;
  final SetupState rulesState;
  if (ratesReviewed && hasDeadline) {
    rulesState = SetupState.done;
  } else if (ratesReviewed || hasDeadline) {
    rulesState = SetupState.inProgress;
  } else {
    rulesState = SetupState.todo;
  }

  // ── 8 · Seal ─────────────────────────────────────────────────────────
  final steps = <SetupStep>[
    SetupStep(
      id: SetupStepId.building,
      number: 1,
      name: 'Building',
      state: buildingDone
          ? SetupState.done
          : (buildingBits.any((x) => x) ? SetupState.inProgress : SetupState.todo),
      why: buildingDone ? buildingWhy : 'Still needed: $buildingWhy.',
    ),
    SetupStep(
      id: SetupStepId.shareholders,
      number: 2,
      name: 'Shareholders',
      state: sharesState,
      why: sharesProblemText ??
          (b.shares.isEmpty
              ? 'Who holds what share of the profit. Only owners may hold one.'
              : '${b.shares.length} shareholders, adding up to 100%.'),
    ),
    SetupStep(id: SetupStepId.accounts, number: 3, name: 'Bank accounts', state: accountsState, why: accountsWhy),
    SetupStep(
      id: SetupStepId.units,
      number: 4,
      name: 'Floors & units',
      state: unitsState,
      why: units.isEmpty
          ? 'Every floor and what is on it. There is a preset for a mixed-use B + G + 10.'
          : '${units.length} units across ${{for (final u in units) u.floor}.length} floors.',
    ),
    SetupStep(id: SetupStepId.leases, number: 5, name: 'Tenants & leases', state: leasesState, why: leasesWhy),
    SetupStep(
      id: SetupStepId.staff,
      number: 6,
      name: 'Staff',
      state: staffState,
      why: staff.isEmpty
          ? 'The guards, the cleaners and the manager — if the building has any.'
          : '${staff.length} on the payroll.',
    ),
    SetupStep(
      id: SetupStepId.rules,
      number: 7,
      name: 'Tax & rules',
      state: rulesState,
      why: [
        ratesReviewed ? 'rates confirmed' : 'the rates are still the app\'s own reading of the law',
        hasDeadline ? '${deadlines.length} deadlines entered' : 'no filing dates from the accountant yet',
      ].join(' · '),
    ),
  ];

  final blocked = steps.where((s) => s.state == SetupState.needed).toList();
  final mustBeDone = [SetupStepId.building, SetupStepId.shareholders, SetupStepId.accounts, SetupStepId.units];
  final missing = steps.where((s) => mustBeDone.contains(s.id) && s.state != SetupState.done).toList();

  final sealed = openingSealed;
  final SetupState sealState;
  final String sealWhy;
  if (sealed) {
    sealState = SetupState.done;
    sealWhy = 'The opening position is locked. Corrections are visible adjustments.';
  } else if (blocked.isNotEmpty) {
    sealState = SetupState.needed;
    sealWhy = 'Sort out ${blocked.map((s) => s.name.toLowerCase()).join(', ')} first.';
  } else if (missing.isNotEmpty) {
    sealState = SetupState.todo;
    sealWhy = 'Finish ${missing.map((s) => '${s.number} · ${s.name}').join(', ')} first.';
  } else {
    sealState = SetupState.inProgress;
    sealWhy = 'Ready. Two owners confirm, and the opening position is locked.';
  }

  return [
    ...steps,
    SetupStep(id: SetupStepId.seal, number: 8, name: 'Seal', state: sealState, why: sealWhy),
  ];
}

/// Whether the opening position may be sealed now.
bool canSealOpening(List<SetupStep> steps) =>
    steps.last.id == SetupStepId.seal && steps.last.state == SetupState.inProgress;

/// How many of the eight are done, for the "5 of 8" on the seal button.
int stepsDone(List<SetupStep> steps) => steps.where((s) => s.state == SetupState.done).length;
