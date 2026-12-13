import 'firestore_codec.dart';
import 'member.dart';

/// Every write a finance or stakeholder member could conceivably be given.
/// A closed list, not a free string: Admin can only ever check boxes next to
/// one of these, never invent a new one.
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
/// everything except settings and payroll; a stakeholder could write
/// nothing. `BuildingPolicy()` reproduces this exactly, so a building with
/// no policy document yet — or one from before the matrix existed — behaves
/// precisely as it always did.
const Set<String> _defaultFinanceCapabilities = {
  'invoices',
  'payments',
  'expenses-enter',
  'transfers-enter',
  'leases',
};
const Set<String> _defaultStakeholderCapabilities = {};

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
    this.stakeholderCapabilities = _defaultStakeholderCapabilities,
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

  /// Which of [kCapabilities] a stakeholder holds. Empty by default — the
  /// role exists to read, not to write.
  final Set<String> stakeholderCapabilities;

  /// An owner always has every capability; it is never stored, never shown
  /// as an unlocked checkbox, and cannot be taken away by this matrix.
  bool grants(MemberRole role, String capability) => switch (role) {
        MemberRole.owner => true,
        MemberRole.finance => financeCapabilities.contains(capability),
        MemberRole.stakeholder => stakeholderCapabilities.contains(capability),
      };

  BuildingPolicy copyWith({
    int? requiredApprovers,
    int? payday,
    bool clearPayday = false,
    int? defaultDueDay,
    Set<String>? financeCapabilities,
    Set<String>? stakeholderCapabilities,
  }) =>
      BuildingPolicy(
        requiredApprovers: requiredApprovers ?? this.requiredApprovers,
        payday: clearPayday ? null : (payday ?? this.payday),
        defaultDueDay: defaultDueDay ?? this.defaultDueDay,
        financeCapabilities: financeCapabilities ?? this.financeCapabilities,
        stakeholderCapabilities: stakeholderCapabilities ?? this.stakeholderCapabilities,
      );

  Map<String, Object?> toMap() => {
        'requiredApprovers': requiredApprovers,
        'payday': payday,
        'defaultDueDay': defaultDueDay,
        'financeCapabilities': financeCapabilities.toList(),
        'stakeholderCapabilities': stakeholderCapabilities.toList(),
      };

  factory BuildingPolicy.fromMap(Map<String, Object?> m) => BuildingPolicy(
        requiredApprovers: readInt(m['requiredApprovers'], 2),
        payday: m['payday'] == null ? null : readInt(m['payday']),
        defaultDueDay: readInt(m['defaultDueDay'], 5),
        financeCapabilities: readStringSet(m['financeCapabilities'], _defaultFinanceCapabilities),
        stakeholderCapabilities: readStringSet(m['stakeholderCapabilities'], _defaultStakeholderCapabilities),
      );
}
