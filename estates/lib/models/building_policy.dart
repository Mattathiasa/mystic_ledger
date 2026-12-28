import 'firestore_codec.dart';
import 'member.dart';

/// Every write a finance or building-manager member could conceivably be
/// given. A closed list, not a free string: Admin can only ever check boxes
/// next to one of these, never invent a new one.
///
/// Approving an expense or transfer above the threshold, and every
/// `canManage` action (the building's own settings, shares, invites, member
/// roles, the seal, this very policy, closing a month), are deliberately
/// absent — those stay owner-only floors no matter how the matrix is set.
const List<String> kCapabilities = [
  'invoices',
  'payments',
  'expenses-enter',
  'transfers-enter',
  'leases',
  'settings',
  'payroll',
];

/// One row an owner can switch for the manager and for finance.
///
/// There are two kinds, and the difference is what an older building's saved
/// policy says about them — nothing — and what that silence has to mean:
///
/// - **With a [parent]**: one action out of a stored capability. A member has
///   it when the capability is held and this part is not blocked, so
///   'payments' saved before the parts existed still means all three.
/// - **Without one**: something every member could always do (open a page,
///   copy an export). They have it unless it is blocked.
///
/// Either way what is newly stored is only what is *taken away*, which is why
/// a policy written before these rows existed keeps meaning what it meant.
class AccessControl {
  const AccessControl(this.id, this.label, {this.parent});
  final String id;

  /// English, and the translation key.
  final String label;

  /// The stored capability this is part of; null when open by default.
  final String? parent;
}

/// The pages, by the label the navigation uses.
const List<AccessControl> kPageControls = [
  AccessControl('page-overview', 'Overview'),
  AccessControl('page-units', 'Floors & Units'),
  AccessControl('page-rent', 'Rent & Invoices'),
  AccessControl('page-accounts', 'Bank Accounts'),
  AccessControl('page-expenses', 'Expenses'),
  AccessControl('page-payroll', 'Payroll'),
  AccessControl('page-tax', 'Tax Center'),
  AccessControl('page-reports', 'Reports'),
  AccessControl('page-members', 'Members & Audit'),
  AccessControl('page-admin', 'Admin'),
];

/// Everything a member can do, one action to a row.
const List<AccessControl> kActionControls = [
  AccessControl('leases-edit', 'Start, change and end a rental', parent: 'leases'),
  AccessControl('leases-import', 'Import a tenant list', parent: 'leases'),
  AccessControl('invoices-issue', 'Issue rent invoices', parent: 'invoices'),
  AccessControl('invoices-void', 'Void an invoice', parent: 'invoices'),
  AccessControl('messages', 'Send reminders and receipts'),
  AccessControl('payments-record', 'Record a payment', parent: 'payments'),
  AccessControl('payments-reverse', 'Reverse a payment', parent: 'payments'),
  AccessControl('bank-check', 'Check a balance against the bank', parent: 'payments'),
  AccessControl('transfers-enter', 'Move money between accounts', parent: 'transfers-enter'),
  AccessControl('expenses-enter', 'Enter an expense', parent: 'expenses-enter'),
  AccessControl('staff-edit', 'Add and change staff and salaries', parent: 'payroll'),
  AccessControl('payruns-run', 'Seal a pay run and record what was paid over', parent: 'payroll'),
  AccessControl('units-edit', 'Add and change units and floors', parent: 'settings'),
  AccessControl('accounts-edit', 'Add and change bank accounts', parent: 'settings'),
  AccessControl('deadlines-edit', 'Set deadlines and property tax', parent: 'settings'),
  AccessControl('export', 'Copy reports, statements and the tax pack'),
  AccessControl('backup', 'Back up the whole ledger'),
];

/// Shown in the matrix so it covers the whole app, but never switchable: the
/// rules give these to owners and to nobody else.
const List<String> kOwnerOnlyActions = [
  'Approve or refuse a large expense or transfer',
  'Invite, change and remove members',
  'Change the building, its shares and its tax rates',
  'Close and reopen a month',
  'Seal the opening balances',
  'Change these permissions',
];

/// Every id a blocked list may hold. `firestore.rules` mirrors it by hand;
/// `building_policy_test.dart` fails when the two drift apart.
final Set<String> kBlockable = {
  for (final c in [...kPageControls, ...kActionControls])
    if (c.id != c.parent) c.id,
};

final Map<String, AccessControl> _controls = {
  for (final c in [...kPageControls, ...kActionControls]) c.id: c,
};

/// The page control behind a navigation label, or null for a page the matrix
/// does not govern (the platform desk, which has its own key).
String? pageControlFor(String label) {
  for (final c in kPageControls) {
    if (c.label == label) return c.id;
  }
  return null;
}

/// Whether somebody holding [capabilities], less [blocked], has [control].
/// A stored capability may be asked about by its own name too.
bool accessAllows(Set<String> capabilities, Set<String> blocked, String control) {
  final parent = _controls[control]?.parent;
  if (parent == null && !_controls.containsKey(control)) return capabilities.contains(control);
  return (parent == null || capabilities.contains(parent)) && !blocked.contains(control);
}

/// [capabilities] and [blocked] after switching one row. A capability is held
/// while any of its parts is, and the parts that are not are blocked.
(Set<String>, Set<String>) withAccess(
  Set<String> capabilities,
  Set<String> blocked,
  AccessControl control,
  bool allowed,
) {
  final caps = {...capabilities}, off = {...blocked};
  final parent = control.parent;
  if (parent == null) {
    allowed ? off.remove(control.id) : off.add(control.id);
    return (caps, off);
  }
  final parts = [for (final c in kActionControls) if (c.parent == parent) c.id];
  final held = {
    for (final id in parts)
      if (id == control.id ? allowed : accessAllows(capabilities, blocked, id)) id,
  };
  held.isEmpty ? caps.remove(parent) : caps.add(parent);
  for (final id in parts) {
    // Nothing to block while the whole capability is off, or when the
    // capability has only the one part.
    held.isEmpty || held.contains(id) ? off.remove(id) : off.add(id);
  }
  return (caps, off);
}

/// Today's behaviour, unrolled into the matrix: finance could write
/// everything except settings and payroll. `BuildingPolicy()` reproduces
/// this exactly, so a building with no policy document yet — or one from
/// before the matrix existed — behaves precisely as it always did.
const Set<String> _defaultFinanceCapabilities = {
  'invoices',
  'payments',
  'expenses-enter',
  'transfers-enter',
  'leases',
};

/// What a building manager runs out of the box: the leases, the rent
/// invoices, the payments against them and the bills behind them — the
/// day-to-day — but never money moving between the building's own accounts,
/// never the books' settings and never payroll.
const Set<String> _defaultManagerCapabilities = {
  'invoices',
  'payments',
  'expenses-enter',
  'leases',
};

/// Configurable operational knobs, kept in their own document
/// (`policy/approvals`) for the same reason the opening seal is its own
/// document — the building's own update rule is already within a handful of
/// expressions of what Firestore will evaluate at all; see the note in
/// `firestore.rules`.
class BuildingPolicy {
  const BuildingPolicy({
    this.requiredApprovers = 2,
    this.payday,
    this.defaultDueDay = 5,
    this.financeCapabilities = _defaultFinanceCapabilities,
    this.managerCapabilities = _defaultManagerCapabilities,
    this.financeBlocked = const {},
    this.managerBlocked = const {},
  });

  /// How many different owners a spend at or above the threshold needs.
  /// 1–3; a building with fewer owners than this cannot reach it, same as
  /// today's fixed two.
  final int requiredApprovers;

  /// Day of the month staff are paid. Null means "the month's last day" —
  /// today's only behavior.
  final int? payday;

  /// Prefilled due day for a new lease.
  final int defaultDueDay;

  /// Which of [kCapabilities] a finance member holds.
  final Set<String> financeCapabilities;

  /// Which of [kCapabilities] a building manager holds.
  final Set<String> managerCapabilities;

  /// Pages and single actions taken away from finance; see [AccessControl].
  final Set<String> financeBlocked;

  /// Pages and single actions taken away from a building manager.
  final Set<String> managerBlocked;

  /// An owner always has every capability; it is never stored, never shown
  /// as an unlocked checkbox, and cannot be taken away by these matrices.
  bool grants(MemberRole role, String capability) => switch (role) {
        MemberRole.owner => true,
        MemberRole.manager => accessAllows(managerCapabilities, managerBlocked, capability),
        MemberRole.finance => accessAllows(financeCapabilities, financeBlocked, capability),
      };

  /// Whether the two give the manager and finance exactly the same.
  bool sameAccessAs(BuildingPolicy other) => [...kPageControls, ...kActionControls].every((c) =>
      grants(MemberRole.manager, c.id) == other.grants(MemberRole.manager, c.id) &&
      grants(MemberRole.finance, c.id) == other.grants(MemberRole.finance, c.id));

  BuildingPolicy copyWith({
    int? requiredApprovers,
    int? payday,
    bool clearPayday = false,
    int? defaultDueDay,
    Set<String>? financeCapabilities,
    Set<String>? managerCapabilities,
    Set<String>? financeBlocked,
    Set<String>? managerBlocked,
  }) =>
      BuildingPolicy(
        requiredApprovers: requiredApprovers ?? this.requiredApprovers,
        payday: clearPayday ? null : (payday ?? this.payday),
        defaultDueDay: defaultDueDay ?? this.defaultDueDay,
        financeCapabilities: financeCapabilities ?? this.financeCapabilities,
        managerCapabilities: managerCapabilities ?? this.managerCapabilities,
        financeBlocked: financeBlocked ?? this.financeBlocked,
        managerBlocked: managerBlocked ?? this.managerBlocked,
      );

  Map<String, Object?> toMap() => {
        'requiredApprovers': requiredApprovers,
        'payday': payday,
        'defaultDueDay': defaultDueDay,
        'financeCapabilities': financeCapabilities.toList(),
        'managerCapabilities': managerCapabilities.toList(),
        'financeBlocked': financeBlocked.toList(),
        'managerBlocked': managerBlocked.toList(),
      };

  factory BuildingPolicy.fromMap(Map<String, Object?> m) => BuildingPolicy(
        requiredApprovers: readInt(m['requiredApprovers'], 2),
        payday: m['payday'] == null ? null : readInt(m['payday']),
        defaultDueDay: readInt(m['defaultDueDay'], 5),
        financeCapabilities: readStringSet(m['financeCapabilities'], _defaultFinanceCapabilities),
        managerCapabilities: readStringSet(m['managerCapabilities'], _defaultManagerCapabilities),
        financeBlocked: readStringSet(m['financeBlocked'], const {}),
        managerBlocked: readStringSet(m['managerBlocked'], const {}),
      );
}
