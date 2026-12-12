import 'firestore_codec.dart';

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

  BuildingPolicy copyWith({
    int? requiredApprovers,
    int? payday,
    bool clearPayday = false,
    int? defaultDueDay,
  }) =>
      BuildingPolicy(
        requiredApprovers: requiredApprovers ?? this.requiredApprovers,
        payday: clearPayday ? null : (payday ?? this.payday),
        defaultDueDay: defaultDueDay ?? this.defaultDueDay,
      );

  Map<String, Object?> toMap() => {
        'requiredApprovers': requiredApprovers,
        'payday': payday,
        'defaultDueDay': defaultDueDay,
      };

  factory BuildingPolicy.fromMap(Map<String, Object?> m) => BuildingPolicy(
        requiredApprovers: readInt(m['requiredApprovers'], 2),
        payday: m['payday'] == null ? null : readInt(m['payday']),
        defaultDueDay: readInt(m['defaultDueDay'], 5),
      );
}
