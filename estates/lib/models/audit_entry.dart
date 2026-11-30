import 'firestore_codec.dart';

enum AuditKind { payment, reversal, expense, approval, invoice, member, setting, lease }

/// One line of the write-once audit scroll.
///
/// Every money write is committed in the same batch as its audit entry, and
/// the Firestore rules refuse the money write if its entry is missing, so the
/// scroll cannot fall out of step with the ledger.
class AuditEntry {
  final String id;
  final DateTime at;
  final String actorUid;
  final String actorName;
  final AuditKind kind;
  final String summary;

  /// Path of the document this entry is about, e.g. "payments/abc".
  final String ref;

  const AuditEntry({
    required this.id,
    required this.at,
    required this.actorUid,
    required this.actorName,
    required this.kind,
    required this.summary,
    required this.ref,
  });

  Map<String, Object?> toMap() => {
        'at': at,
        'actorUid': actorUid,
        'actorName': actorName,
        'kind': kind.name,
        'summary': summary,
        'ref': ref,
      };

  factory AuditEntry.fromMap(String id, Map<String, Object?> m) => AuditEntry(
        id: id,
        at: readDate(m['at']),
        actorUid: readString(m['actorUid']),
        actorName: readString(m['actorName']),
        kind: readEnum(AuditKind.values, m['kind'], AuditKind.setting),
        summary: readString(m['summary']),
        ref: readString(m['ref']),
      );
}
