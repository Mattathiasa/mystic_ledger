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

  /// An owner always has every capability; it is never stored, never shown
  /// as an unlocked checkbox, and cannot be taken away by these matrices.
  bool grants(MemberRole role, String capability) => switch (role) {
        MemberRole.owner => true,
        MemberRole.manager => managerCapabilities.contains(capability),
        MemberRole.finance => financeCapabilities.contains(capability),
      };

  BuildingPolicy copyWith({
    int? requiredApprovers,
    int? payday,
    bool clearPayday = false,
    int? defaultDueDay,
    Set<String>? financeCapabilities,
    Set<String>? managerCapabilities,
  }) =>
      BuildingPolicy(
        requiredApprovers: requiredApprovers ?? this.requiredApprovers,
        payday: clearPayday ? null : (payday ?? this.payday),
        defaultDueDay: defaultDueDay ?? this.defaultDueDay,
        financeCapabilities: financeCapabilities ?? this.financeCapabilities,
        managerCapabilities: managerCapabilities ?? this.managerCapabilities,
      );

  Map<String, Object?> toMap() => {
        'requiredApprovers': requiredApprovers,
        'payday': payday,
        'defaultDueDay': defaultDueDay,
        'financeCapabilities': financeCapabilities.toList(),
        'managerCapabilities': managerCapabilities.toList(),
      };

  factory BuildingPolicy.fromMap(Map<String, Object?> m) => BuildingPolicy(
        requiredApprovers: readInt(m['requiredApprovers'], 2),
        payday: m['payday'] == null ? null : readInt(m['payday']),
        defaultDueDay: readInt(m['defaultDueDay'], 5),
        financeCapabilities: readStringSet(m['financeCapabilities'], _defaultFinanceCapabilities),
        managerCapabilities: readStringSet(m['managerCapabilities'], _defaultManagerCapabilities),
      );
}
