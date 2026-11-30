import 'firestore_codec.dart';
import 'money.dart';

class Lease {
  final String id;
  final String unitId;
  final String tenantName;
  final String tenantPhone;

  /// Monthly rent BEFORE VAT.
  final Santim monthlyRent;

  /// Day of the month rent is due. Clamped to the month's length, so 31 means
  /// "last day" in short months.
  final int dueDay;
  final DateTime start;
  final DateTime? end;
  final Santim deposit;

  const Lease({
    required this.id,
    required this.unitId,
    required this.tenantName,
    this.tenantPhone = '',
    required this.monthlyRent,
    required this.dueDay,
    required this.start,
    this.end,
    this.deposit = 0,
  });

  /// True when any day of [year]/[month] falls inside the lease.
  bool coversMonth(int year, int month) {
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month, daysInMonth(year, month));
    if (dateOnly(start).isAfter(last)) return false;
    final e = end;
    if (e != null && dateOnly(e).isBefore(first)) return false;
    return true;
  }

  bool isActiveOn(DateTime day) {
    final d = dateOnly(day);
    if (dateOnly(start).isAfter(d)) return false;
    final e = end;
    return e == null || !dateOnly(e).isBefore(d);
  }

  DateTime dueDateFor(int year, int month) {
    final dim = daysInMonth(year, month);
    return DateTime(year, month, dueDay.clamp(1, dim));
  }

  Map<String, Object?> toMap() => {
        'unitId': unitId,
        'tenantName': tenantName,
        'tenantPhone': tenantPhone,
        'monthlyRent': monthlyRent,
        'dueDay': dueDay,
        'start': start,
        'end': end,
        'deposit': deposit,
      };

  factory Lease.fromMap(String id, Map<String, Object?> m) => Lease(
        id: id,
        unitId: readString(m['unitId']),
        tenantName: readString(m['tenantName']),
        tenantPhone: readString(m['tenantPhone']),
        monthlyRent: readInt(m['monthlyRent']),
        dueDay: readInt(m['dueDay'], 1),
        start: readDate(m['start']),
        end: readDateOrNull(m['end']),
        deposit: readInt(m['deposit']),
      );
}
