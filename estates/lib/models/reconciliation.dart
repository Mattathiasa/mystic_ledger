import 'firestore_codec.dart';
import 'money.dart';

/// "The bank says X on day D" — a record that somebody checked the ledger
/// against the real statement.
///
/// A reconciliation **never moves money**. It stores what the bank said and
/// what the ledger said at that moment, so the gap stays a historical fact
/// rather than a number that quietly changes as later entries arrive. Closing
/// a gap means recording the missing entry (a bank fee, a payment nobody
/// wrote down); correcting a sealed figure with a visible adjustment is a
/// later step.
///
/// Write-once, like payments and transfers.
class Reconciliation {
  final String id;
  final String accountId;

  /// The statement figure, as typed. May be zero, and may be negative if the
  /// account is overdrawn.
  final Santim bankSays;

  /// What the ledger showed for the same day, kept so the gap can be read
  /// back later exactly as it stood.
  final Santim ledgerSaid;

  final DateTime checkedOn;
  final String note;
  final String checkedBy;
  final String checkedByName;
  final DateTime checkedAt;

  const Reconciliation({
    required this.id,
    required this.accountId,
    required this.bankSays,
    required this.ledgerSaid,
    required this.checkedOn,
    this.note = '',
    required this.checkedBy,
    required this.checkedByName,
    required this.checkedAt,
  });

  /// Bank minus ledger. Positive: the bank holds more than the ledger knows
  /// about. Negative: the ledger expects money the bank does not have.
  Santim get gap => bankSays - ledgerSaid;

  bool get matches => gap == 0;

  Map<String, Object?> toMap() => {
        'accountId': accountId,
        'bankSays': bankSays,
        'ledgerSaid': ledgerSaid,
        'checkedOn': checkedOn,
        'note': note,
        'checkedBy': checkedBy,
        'checkedByName': checkedByName,
        'checkedAt': checkedAt,
      };

  factory Reconciliation.fromMap(String id, Map<String, Object?> m) => Reconciliation(
        id: id,
        accountId: readString(m['accountId']),
        bankSays: readInt(m['bankSays']),
        ledgerSaid: readInt(m['ledgerSaid']),
        checkedOn: readDate(m['checkedOn']),
        note: readString(m['note']),
        checkedBy: readString(m['checkedBy']),
        checkedByName: readString(m['checkedByName']),
        checkedAt: readDate(m['checkedAt']),
      );
}
