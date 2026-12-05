import 'firestore_codec.dart';
import 'money.dart';

/// Somebody on the building's payroll: the guards, the cleaners, the manager.
///
/// Not a [Member]: staff are paid, members hold a key to the ledger. A
/// manager might be both, but they are separate records — one is employment,
/// the other is access.
class Staff {
  final String id;
  final String name;

  /// "Guard · night", "Cleaner", "Building manager" — free text, because job
  /// titles in a building are not a fixed list.
  final String role;

  /// Monthly basic salary before any deduction. Pension is calculated on
  /// this, and so is employment income tax.
  final Santim monthlyGross;

  /// For the reminder and receipt messages, same as a tenant's.
  final String phone;

  final DateTime startedOn;

  /// Last day employed, or null while they are still on the payroll. A pay
  /// run only includes people employed during its month.
  final DateTime? endedOn;

  const Staff({
    required this.id,
    required this.name,
    required this.role,
    required this.monthlyGross,
    this.phone = '',
    required this.startedOn,
    this.endedOn,
  });

  /// Whether this person was on the payroll during [year]/[month].
  bool employedIn(int year, int month) {
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month, daysInMonth(year, month));
    if (dateOnly(startedOn).isAfter(last)) return false;
    final e = endedOn;
    return e == null || !dateOnly(e).isBefore(first);
  }

  bool isActiveOn(DateTime day) {
    final d = dateOnly(day);
    if (dateOnly(startedOn).isAfter(d)) return false;
    final e = endedOn;
    return e == null || !dateOnly(e).isBefore(d);
  }

  /// Why this record can't be saved, or null when it is sound.
  String? get problem {
    if (name.trim().isEmpty) return 'Enter the person\'s name.';
    if (role.trim().isEmpty) return 'What do they do?';
    if (monthlyGross <= 0) return 'Enter the monthly salary.';
    final e = endedOn;
    if (e != null && dateOnly(e).isBefore(dateOnly(startedOn))) {
      return 'They cannot have left before they started.';
    }
    return null;
  }

  Staff copyWith({
    String? name,
    String? role,
    Santim? monthlyGross,
    String? phone,
    DateTime? startedOn,
    DateTime? endedOn,
    bool clearEnd = false,
  }) =>
      Staff(
        id: id,
        name: name ?? this.name,
        role: role ?? this.role,
        monthlyGross: monthlyGross ?? this.monthlyGross,
        phone: phone ?? this.phone,
        startedOn: startedOn ?? this.startedOn,
        endedOn: clearEnd ? null : (endedOn ?? this.endedOn),
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'role': role,
        'monthlyGross': monthlyGross,
        'phone': phone,
        'startedOn': startedOn,
        'endedOn': endedOn,
      };

  factory Staff.fromMap(String id, Map<String, Object?> m) => Staff(
        id: id,
        name: readString(m['name']),
        role: readString(m['role']),
        monthlyGross: readInt(m['monthlyGross']),
        phone: readString(m['phone']),
        startedOn: readDate(m['startedOn']),
        endedOn: readDateOrNull(m['endedOn']),
      );
}
