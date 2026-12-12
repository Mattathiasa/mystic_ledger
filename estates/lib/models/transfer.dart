import 'approval.dart';
import 'firestore_codec.dart';
import 'money.dart';

/// Money moved between two of the building's own accounts.
///
/// Write-once where it counts: the amount, the accounts, the reason and the
/// date never change, and nothing is ever deleted. A mistake is corrected by
/// moving the money back with a reason, leaving both entries on the record.
///
/// The one thing that does change is the decision. Above the building's
/// approval threshold a transfer needs two different owners, so it starts
/// `pending` and waits; the rules allow an update only to the approvals and
/// the status, never to the money.
///
/// Unlike an expense, a PENDING transfer does not move either balance. An
/// expense records money already handed to a supplier, which rejecting cannot
/// un-pay; a transfer between the building's own accounts simply does not
/// happen if the owners say no. See [counts].
enum TransferStatus { pending, approved, rejected }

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

  final TransferStatus status;

  /// Owners who have approved, keyed by uid. Empty for a transfer under the
  /// threshold, which is approved as it is recorded.
  final Map<String, Approval> approvals;

  final String? decidedBy;
  final String? decidedByName;
  final DateTime? decidedAt;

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
    this.status = TransferStatus.approved,
    this.approvals = const {},
    this.decidedBy,
    this.decidedByName,
    this.decidedAt,
  });

  /// Whether this transfer has actually moved the money.
  ///
  /// Only once approved. A transfer waiting on a second owner has not
  /// happened yet, so neither balance changes — which is why this differs
  /// from `leftTheAccount` for expenses, where the cash is already gone by
  /// the time anybody approves. If finance moves it in the bank before the
  /// owners agree, the bank check will show the gap, which is the point.
  bool get counts => status == TransferStatus.approved;

  /// Records one owner's approval; the status flips at the required count.
  Transfer approvedBy({
    required String uid,
    required String name,
    required DateTime at,
    required Santim threshold,
    int requiredApprovers = 2,
  }) {
    final next = {...approvals, uid: Approval(name: name, at: at)};
    final enough = next.length >= approvalsRequired(amount, threshold, requiredApprovers: requiredApprovers);
    return _copy(
      status: enough ? TransferStatus.approved : TransferStatus.pending,
      approvals: next,
      decidedBy: enough ? uid : null,
      decidedByName: enough ? name : null,
      decidedAt: enough ? at : null,
    );
  }

  /// One owner alone can refuse, as with an expense.
  Transfer rejectedBy({required String uid, required String name, required DateTime at}) => _copy(
        status: TransferStatus.rejected,
        approvals: approvals,
        decidedBy: uid,
        decidedByName: name,
        decidedAt: at,
      );

  Transfer _copy({
    required TransferStatus status,
    required Map<String, Approval> approvals,
    String? decidedBy,
    String? decidedByName,
    DateTime? decidedAt,
  }) =>
      Transfer(
        id: id,
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        amount: amount,
        reason: reason,
        movedOn: movedOn,
        recordedBy: recordedBy,
        recordedByName: recordedByName,
        recordedAt: recordedAt,
        status: status,
        approvals: approvals,
        decidedBy: decidedBy,
        decidedByName: decidedByName,
        decidedAt: decidedAt,
      );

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
        'status': status.name,
        'approvals': writeApprovals(approvals),
        'decidedBy': decidedBy,
        'decidedByName': decidedByName,
        'decidedAt': decidedAt,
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
        // Documents written before approval existed are already-moved money.
        status: readEnum(TransferStatus.values, m['status'], TransferStatus.approved),
        approvals: readApprovals(m['approvals']),
        decidedBy: m['decidedBy'] as String?,
        decidedByName: m['decidedByName'] as String?,
        decidedAt: readDateOrNull(m['decidedAt']),
      );
}
