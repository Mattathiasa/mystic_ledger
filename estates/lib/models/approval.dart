import 'firestore_codec.dart';
import 'money.dart';

/// One owner saying yes to a spend, kept under their uid so the same person
/// cannot count twice.
class Approval {
  const Approval({required this.name, required this.at});

  /// The owner's name as it was when they approved. Copied rather than looked
  /// up, so the record still reads correctly after somebody is renamed or
  /// leaves the building.
  final String name;
  final DateTime at;

  Map<String, Object?> toMap() => {'name': name, 'at': at};

  factory Approval.fromMap(Map<String, Object?> m) =>
      Approval(name: readString(m['name']), at: readDate(m['at']));
}

/// How many different owners have to approve a spend of [amount].
///
/// [requiredApprovers] above the building's threshold, one below it — the
/// building's `BuildingPolicy.requiredApprovers` (1–3, defaults to 2). A
/// single owner being unable to move a large sum alone (when the policy
/// asks for more than one) is what stakeholders are relying on.
///
/// A threshold of zero means every spend needs [requiredApprovers] — the
/// strictest reading of "nothing large goes through alone" when nothing
/// counts as small.
int approvalsRequired(Santim amount, Santim threshold, {int requiredApprovers = 2}) =>
    amount >= threshold ? requiredApprovers : 1;

/// Reads an `approvals` map off a stored document.
Map<String, Approval> readApprovals(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, Approval>{};
  raw.forEach((k, v) {
    if (k is String && v is Map) {
      out[k] = Approval.fromMap(Map<String, Object?>.from(v));
    }
  });
  return out;
}

Map<String, Object?> writeApprovals(Map<String, Approval> approvals) =>
    {for (final e in approvals.entries) e.key: e.value.toMap()};
