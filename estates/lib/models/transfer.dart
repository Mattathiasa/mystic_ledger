import 'firestore_codec.dart';
import 'money.dart';

/// Money moved between two of the building's own accounts.
///
/// Write-once, like a payment: a transfer is never edited or deleted. The
/// rules refuse an update, so a mistake is corrected by moving the money back
/// with a reason, leaving both entries on the record.
///
/// Transfers above the building's approval threshold are meant to need two
/// different owners (design: "Over … needs a second owner's approval"). That
/// gate is a later step; this model leaves room for the `approvals` map it
/// will need, and nothing here claims the gate exists yet.
class Transfer {
  final String id;
  final String fromAccountId;
  final String toAccountId;

  /// Always positive. Direction is carried by the two account ids.
  final Santim amount;

  /// Why the money moved — "Q2 profit tax advance". Required: a transfer with
  /// no reason is the kind of entry stakeholders ask about a year later.
  final String reason;

  final DateTime movedOn;
  final String recordedBy;
  final String recordedByName;
  final DateTime recordedAt;

  const Transfer({
    required this.id,
    required this.fromAccountId,
    required this.toAccountId,
    required this.amount,
    required this.reason,
    required this.movedOn,
    required this.recordedBy,
    required this.recordedByName,
    required this.recordedAt,
  });

  /// Why this transfer can't be recorded, or null when it is sound.
  String? get problem {
    if (amount <= 0) return 'How much is moving?';
    if (fromAccountId.isEmpty || toAccountId.isEmpty) return 'Choose both accounts.';
    if (fromAccountId == toAccountId) return 'Money cannot move to the account it came from.';
    if (reason.trim().isEmpty) return 'Say why the money is moving.';
    return null;
  }

  Map<String, Object?> toMap() => {
        'fromAccountId': fromAccountId,
        'toAccountId': toAccountId,
        'amount': amount,
        'reason': reason,
        'movedOn': movedOn,
        'recordedBy': recordedBy,
        'recordedByName': recordedByName,
        'recordedAt': recordedAt,
      };

  factory Transfer.fromMap(String id, Map<String, Object?> m) => Transfer(
        id: id,
        fromAccountId: readString(m['fromAccountId']),
        toAccountId: readString(m['toAccountId']),
        amount: readInt(m['amount']),
        reason: readString(m['reason']),
        movedOn: readDate(m['movedOn']),
        recordedBy: readString(m['recordedBy']),
        recordedByName: readString(m['recordedByName']),
        recordedAt: readDate(m['recordedAt']),
      );
}
