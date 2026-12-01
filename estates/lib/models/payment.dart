import 'firestore_codec.dart';
import 'money.dart';

enum PaymentMethod { bank, telebirr, cash, cheque }

extension PaymentMethodLabel on PaymentMethod {
  String get label => switch (this) {
        PaymentMethod.bank => 'Bank transfer',
        PaymentMethod.telebirr => 'Telebirr',
        PaymentMethod.cash => 'Cash',
        PaymentMethod.cheque => 'Cheque',
      };
}

/// Money received from a tenant. Payments are write-once.
///
/// A mistake is never edited or deleted: a *reversal* is recorded instead — a
/// new payment with a negative amount that points at the original through
/// [reversesPaymentId]. Both stay in the ledger, so stakeholders can see what
/// happened and who did it.
class Payment {
  final String id;
  final String unitId;

  /// Which of the building's accounts the money landed in.
  final String accountId;

  /// invoiceId → amount applied to it. Sums to [amount].
  final Map<String, Santim> allocations;
  final Santim amount;
  final PaymentMethod method;
  final String reference;
  final DateTime receivedOn;
  final String recordedBy;
  final String recordedByName;
  final DateTime recordedAt;
  final String? reversesPaymentId;
  final String note;

  const Payment({
    required this.id,
    required this.unitId,
    required this.accountId,
    required this.allocations,
    required this.amount,
    required this.method,
    this.reference = '',
    required this.receivedOn,
    required this.recordedBy,
    required this.recordedByName,
    required this.recordedAt,
    this.reversesPaymentId,
    this.note = '',
  });

  bool get isReversal => reversesPaymentId != null;

  bool get allocationsBalance =>
      allocations.values.fold<int>(0, (s, v) => s + v) == amount;

  Map<String, Object?> toMap() => {
        'unitId': unitId,
        'accountId': accountId,
        'allocations': allocations,
        'amount': amount,
        'method': method.name,
        'reference': reference,
        'receivedOn': receivedOn,
        'recordedBy': recordedBy,
        'recordedByName': recordedByName,
        'recordedAt': recordedAt,
        'reversesPaymentId': reversesPaymentId,
        'note': note,
      };

  factory Payment.fromMap(String id, Map<String, Object?> m) => Payment(
        id: id,
        unitId: readString(m['unitId']),
        accountId: readString(m['accountId']),
        allocations: ((m['allocations'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k as String, readInt(v))),
        amount: readInt(m['amount']),
        method: readEnum(PaymentMethod.values, m['method'], PaymentMethod.bank),
        reference: readString(m['reference']),
        receivedOn: readDate(m['receivedOn']),
        recordedBy: readString(m['recordedBy']),
        recordedByName: readString(m['recordedByName']),
        recordedAt: readDate(m['recordedAt']),
        reversesPaymentId: m['reversesPaymentId'] as String?,
        note: readString(m['note']),
      );
}
