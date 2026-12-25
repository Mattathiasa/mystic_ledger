import 'firestore_codec.dart';
import 'money.dart';

/// What one unit of a rental's rent buys: a month, or a single day for the
/// people who stay for days rather than months.
enum RentPeriod { monthly, daily }

class Lease {
  final String id;
  final String unitId;
  final String tenantName;
  final String tenantPhone;

  /// Rent for one [period], BEFORE VAT — a month's, or a day's.
  ///
  /// Stored under `monthlyRent`, the name it had when every rental was
  /// monthly, so rentals written before daily rent existed still read.
  final Santim rent;
  final RentPeriod period;

  /// Day of the month rent is due, for a monthly rental; a daily one is due
  /// on its first day. Clamped to the month's length, so 31 means
  /// "last day" in short months.
  final int dueDay;
  final DateTime start;

  /// Last day of the lease, or null while it runs on. Drives the expiry
  /// alerts — see `domain/lease_alerts.dart`.
  final DateTime? end;
  final Santim deposit;

  /// Whether this tenant withholds tax at source: a company tenant pays the
  /// rent less withholding and hands over a receipt for the difference, which
  /// the building claims as a credit.
  ///
  /// The flag belongs to the lease because it follows the tenant, not the
  /// unit. The rate and what it applies to live in `TaxRules`; recording the
  /// withheld amount against a payment is a later step.
  final bool tenantWithholds;

  const Lease({
    required this.id,
    required this.unitId,
    required this.tenantName,
    this.tenantPhone = '',
    required this.rent,
    this.period = RentPeriod.monthly,
    required this.dueDay,
    required this.start,
    this.end,
    this.deposit = 0,
    this.tenantWithholds = false,
  });

  /// [clearEnd] reopens an ended lease (e.g. a move-out entered by mistake).
  Lease copyWith({
    String? tenantName,
    String? tenantPhone,
    Santim? rent,
    RentPeriod? period,
    int? dueDay,
    DateTime? start,
    DateTime? end,
    bool clearEnd = false,
    Santim? deposit,
    bool? tenantWithholds,
  }) =>
      Lease(
        id: id,
        unitId: unitId,
        tenantName: tenantName ?? this.tenantName,
        tenantPhone: tenantPhone ?? this.tenantPhone,
        rent: rent ?? this.rent,
        period: period ?? this.period,
        dueDay: dueDay ?? this.dueDay,
        start: start ?? this.start,
        end: clearEnd ? null : (end ?? this.end),
        deposit: deposit ?? this.deposit,
        tenantWithholds: tenantWithholds ?? this.tenantWithholds,
      );

  /// True when the two leases share at least one day.
  bool overlaps(Lease other) {
    final aEnd = end, bEnd = other.end;
    final aStartsAfterB = bEnd != null && dateOnly(start).isAfter(dateOnly(bEnd));
    final bStartsAfterA = aEnd != null && dateOnly(other.start).isAfter(dateOnly(aEnd));
    return !aStartsAfterB && !bStartsAfterA;
  }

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

  bool get isDaily => period == RentPeriod.daily;

  /// How many days of [year]/[month] fall inside the rental, both ends
  /// included.
  int daysInside(int year, int month) {
    if (!coversMonth(year, month)) return 0;
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month, daysInMonth(year, month));
    final from = dateOnly(start).isAfter(first) ? dateOnly(start) : first;
    final e = end;
    final to = e != null && dateOnly(e).isBefore(last) ? dateOnly(e) : last;
    return daysBetween(from, to) + 1;
  }

  /// What the rental costs in [year]/[month], before VAT.
  Santim rentFor(int year, int month) => isDaily ? rent * daysInside(year, month) : rent;

  DateTime dueDateFor(int year, int month) {
    if (isDaily) {
      final first = DateTime(year, month, 1);
      return dateOnly(start).isAfter(first) ? dateOnly(start) : first;
    }
    final dim = daysInMonth(year, month);
    return DateTime(year, month, dueDay.clamp(1, dim));
  }

  Map<String, Object?> toMap() => {
        'unitId': unitId,
        'tenantName': tenantName,
        'tenantPhone': tenantPhone,
        'monthlyRent': rent,
        'rentPeriod': period.name,
        'dueDay': dueDay,
        'start': start,
        'end': end,
        'deposit': deposit,
        'tenantWithholds': tenantWithholds,
      };

  factory Lease.fromMap(String id, Map<String, Object?> m) => Lease(
        id: id,
        unitId: readString(m['unitId']),
        tenantName: readString(m['tenantName']),
        tenantPhone: readString(m['tenantPhone']),
        rent: readInt(m['monthlyRent']),
        period: readEnum(RentPeriod.values, m['rentPeriod'], RentPeriod.monthly),
        dueDay: readInt(m['dueDay'], 1),
        start: readDate(m['start']),
        end: readDateOrNull(m['end']),
        deposit: readInt(m['deposit']),
        tenantWithholds: m['tenantWithholds'] == true,
      );
}
