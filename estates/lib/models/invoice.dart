import 'firestore_codec.dart';
import 'money.dart';

enum InvoiceStatus { paid, partial, due, overdue, voided }

/// rent: the monthly charge. opening: what a tenant already owed on the day
/// the building started using Estates (arrears carried in from paper/Excel).
enum InvoiceKind { rent, opening }

/// A rent charge for one lease and one month.
///
/// The document id is deterministic (`<leaseId>_<yyyymm>`), so issuing the
/// month's invoices twice cannot create duplicates — the second write is
/// refused by the Firestore rules because the document already exists.
class Invoice {
  final String id;
  final String number;
  final String leaseId;
  final String unitId;
  final String unitLabel;
  final String tenantName;
  final int year;
  final int month;
  final Santim rent;
  final Santim vat;
  final DateTime dueDate;
  final DateTime issuedAt;
  final bool voided;

  const Invoice({
    required this.id,
    required this.number,
    required this.leaseId,
    required this.unitId,
    required this.unitLabel,
    required this.tenantName,
    required this.year,
    required this.month,
    required this.rent,
    required this.vat,
    required this.dueDate,
    required this.issuedAt,
    this.voided = false,
    this.kind = InvoiceKind.rent,
  });

  final InvoiceKind kind;

  bool get isOpening => kind == InvoiceKind.opening;

  /// One opening balance per lease, so it can't be entered twice.
  static String openingIdFor(String leaseId) => '${leaseId}_opening';

  Santim get total => rent + vat;

  bool isFor(int y, int m) => year == y && month == m;

  static String idFor(String leaseId, int year, int month) =>
      '${leaseId}_$year${month.toString().padLeft(2, '0')}';

  Map<String, Object?> toMap() => {
        'number': number,
        'leaseId': leaseId,
        'unitId': unitId,
        'unitLabel': unitLabel,
        'tenantName': tenantName,
        'year': year,
        'month': month,
        'rent': rent,
        'vat': vat,
        'dueDate': dueDate,
        'issuedAt': issuedAt,
        'voided': voided,
        'kind': kind.name,
      };

  factory Invoice.fromMap(String id, Map<String, Object?> m) => Invoice(
        id: id,
        number: readString(m['number']),
        leaseId: readString(m['leaseId']),
        unitId: readString(m['unitId']),
        unitLabel: readString(m['unitLabel']),
        tenantName: readString(m['tenantName']),
        year: readInt(m['year']),
        month: readInt(m['month']),
        rent: readInt(m['rent']),
        vat: readInt(m['vat']),
        dueDate: readDate(m['dueDate']),
        issuedAt: readDate(m['issuedAt']),
        voided: m['voided'] == true,
        kind: readEnum(InvoiceKind.values, m['kind'], InvoiceKind.rent),
      );
}
