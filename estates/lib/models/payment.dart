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

  /// invoiceId → amount credited to it. Sums to [settled], not to [amount]:
  /// a withheld amount settles the invoice without any cash arriving.
  final Map<String, Santim> allocations;

  /// The cash that actually moved. This is what changes an account balance.
  final Santim amount;

  /// Tax the tenant withheld at source and paid to the revenue office on the
  /// building's behalf.
  ///
  /// It never reaches the bank, but it does settle the invoice, and the
  /// receipt is what lets the building claim it back — so it is credited to
  /// the invoice and kept out of [amount].
  final Santim withheldSantim;

  /// The number on the withholding receipt the tenant hands over. Required
  /// whenever [withheldSantim] is more than zero: without it the credit
  /// cannot be claimed.
  final String withholdingReceiptNo;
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
    this.withheldSantim = 0,
    this.withholdingReceiptNo = '',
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

  /// What this entry took off the tenant's debt: the cash plus anything
  /// withheld. This is the figure the invoices are credited with.
  Santim get settled => amount + withheldSantim;

  bool get allocationsBalance =>
      allocations.values.fold<int>(0, (s, v) => s + v) == settled;

  Map<String, Object?> toMap() => {
        'unitId': unitId,
        'accountId': accountId,
        'allocations': allocations,
        'amount': amount,
        'withheldSantim': withheldSantim,
        'withholdingReceiptNo': withholdingReceiptNo,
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
        withheldSantim: readInt(m['withheldSantim']),
        withholdingReceiptNo: readString(m['withholdingReceiptNo']),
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
