import 'approval.dart';
import 'firestore_codec.dart';

/// The seal on a building's opening position: `seal/opening`.
///
/// Two different owners confirm, and from then on the bank balances on the
/// start date, the start date itself and what each tenant owed on it can only
/// be corrected with a visible adjustment — never edited.
///
/// It is its own document rather than a field on the building because the
/// building's update rule is within a handful of expressions of the thousand
/// Firestore will evaluate: see the note in `firestore.rules`.
class OpeningSeal {
  const OpeningSeal({this.approvals = const {}, this.sealedAt});

  /// Owners who have confirmed, keyed by uid so the same person cannot count
  /// twice.
  final Map<String, Approval> approvals;

  /// When the second confirmation landed. Null while it is still waiting.
  final DateTime? sealedAt;

  bool get sealed => sealedAt != null;

  /// Two, as the design says. A building with one owner has to invite a
  /// second before it can seal — the rules require two different uids, and
  /// loosening that would make the seal a formality.
  static const required = 2;

  int get confirmationsLeft => sealed ? 0 : required - approvals.length;

  bool confirmedBy(String uid) => approvals.containsKey(uid);

  /// The names, in the order they confirmed.
  List<String> get confirmedByNames {
    final entries = approvals.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
    return [for (final e in entries) e.value.name];
  }

  Map<String, Object?> toMap() => {
        'approvals': writeApprovals(approvals),
        'sealedAt': sealedAt,
      };

  factory OpeningSeal.fromMap(Map<String, Object?> m) => OpeningSeal(
        approvals: readApprovals(m['approvals']),
        sealedAt: readDateOrNull(m['sealedAt']),
      );
}
