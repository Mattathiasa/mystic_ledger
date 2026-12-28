import 'firestore_codec.dart';
import 'money.dart';

enum InvoiceStatus { paid, partial, due, overdue, voided }

/// rent: the monthly charge. opening: what a tenant already owed on the day
/// the building started using Estates (arrears carried in from paper/Excel).
/// daily: a run of days on a rental charged by the day.
enum InvoiceKind { rent, opening, daily }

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
    this.from,
    this.to,
  });

  final InvoiceKind kind;

  /// First and last day charged, both included. Only on a daily invoice.
  final DateTime? from;
  final DateTime? to;

  bool get isOpening => kind == InvoiceKind.opening;
  bool get isDaily => kind == InvoiceKind.daily && from != null && to != null;

  /// How many days a daily invoice charges for; 0 on any other kind.
  int get days => isDaily ? daysBetween(from!, to!) + 1 : 0;

  /// One opening balance per lease, so it can't be entered twice.
  static String openingIdFor(String leaseId) => '${leaseId}_opening';

  Santim get total => rent + vat;

  Invoice asVoided() => Invoice(
        id: id,
        number: number,
        leaseId: leaseId,
        unitId: unitId,
        unitLabel: unitLabel,
        tenantName: tenantName,
        year: year,
        month: month,
        rent: rent,
        vat: vat,
        dueDate: dueDate,
        issuedAt: issuedAt,
        voided: true,
        kind: kind,
        from: from,
        to: to,
      );

  bool isFor(int y, int m) => year == y && month == m;

  static String idFor(String leaseId, int year, int month) =>
      '${leaseId}_$year${month.toString().padLeft(2, '0')}';

  /// Named by the days it charges, so the same days cannot be billed twice,
  /// while a longer or shorter stay gets an invoice of its own.
  static String dailyIdFor(String leaseId, DateTime from, DateTime to) =>
      '${leaseId}_d${_ymd(from)}-${_ymd(to)}';

  static String _ymd(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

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
        if (from != null) 'from': from,
        if (to != null) 'to': to,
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
        from: readDateOrNull(m['from']),
        to: readDateOrNull(m['to']),
      );
}
