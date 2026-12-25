/// Ethiopian (Ge'ez) calendar dates for display and for the fiscal year.
///
/// Conversion goes through the Julian Day Number. Checked against known
/// dates: 11 Sep 2026 = Meskerem 1, 2019; 12 Sep 2027 = Meskerem 1, 2020
/// (the year before a Gregorian leap year starts a day later); 7 Jan 2026
/// (Genna) = Tahsas 29, 2018; and a there-and-back round trip for every day
/// from 1990 to 2060.
class EthiopianDate {
  const EthiopianDate(this.year, this.month, this.day);

  final int year;

  /// 1–13; month 13 is Pagume (5 days, 6 in a leap year).
  final int month;
  final int day;

  static const _epoch = 1723856; // JDN offset of the Amete Mihret era

  static const monthsEn = [
    'Meskerem', 'Tikimt', 'Hidar', 'Tahsas', 'Tir', 'Yekatit', 'Megabit',
    'Miyazia', 'Ginbot', 'Sene', 'Hamle', 'Nehase', 'Pagume',
  ];
  static const monthsAm = [
    'መስከረም', 'ጥቅምት', 'ኅዳር', 'ታኅሣሥ', 'ጥር', 'የካቲት', 'መጋቢት',
    'ሚያዝያ', 'ግንቦት', 'ሰኔ', 'ሐምሌ', 'ነሐሴ', 'ጳጉሜ',
  ];

  static int _jdnFromGregorian(int y, int m, int d) {
    final a = (14 - m) ~/ 12;
    final y2 = y + 4800 - a;
    final m2 = m + 12 * a - 3;
    return d + (153 * m2 + 2) ~/ 5 + 365 * y2 + y2 ~/ 4 - y2 ~/ 100 + y2 ~/ 400 - 32045;
  }

  static DateTime _gregorianFromJdn(int j) {
    final a = j + 32044;
    final b = (4 * a + 3) ~/ 146097;
    final c = a - 146097 * b ~/ 4;
    final d = (4 * c + 3) ~/ 1461;
    final e = c - 1461 * d ~/ 4;
    final m = (5 * e + 2) ~/ 153;
    return DateTime(100 * b + d - 4800 + m ~/ 10, m + 3 - 12 * (m ~/ 10), e - (153 * m + 2) ~/ 5 + 1);
  }

  factory EthiopianDate.fromGregorian(DateTime g) {
    final j = _jdnFromGregorian(g.year, g.month, g.day);
    final r = (j - _epoch) % 1461;
    final n = r % 365 + 365 * (r ~/ 1460);
    final year = 4 * ((j - _epoch) ~/ 1461) + r ~/ 365 - r ~/ 1460;
    return EthiopianDate(year, n ~/ 30 + 1, n % 30 + 1);
  }

  DateTime toGregorian() => _gregorianFromJdn(_epoch + 365 * year + year ~/ 4 + 30 * (month - 1) + day - 1);

  String get monthName => monthsEn[month - 1];
  String get monthNameAm => monthsAm[month - 1];

  /// "Hidar 21, 2019 EC"
  @override
  String toString() => '$monthName $day, $year EC';

  /// "ኅዳር 21, 2019"
  String toAmharic() => '$monthNameAm $day, $year';

  @override
  bool operator ==(Object other) =>
      other is EthiopianDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// The same Ethiopian date one year on. The government's yearly dates follow
/// the Ethiopian calendar, so the Gregorian day may move by one. Pagume 6
/// exists only in a leap year; otherwise it becomes Pagume 5.
DateTime sameEthiopianDayNextYear(DateTime day) {
  final e = EthiopianDate.fromGregorian(day);
  final next = EthiopianDate(e.year + 1, e.month, e.day);
  final g = next.toGregorian();
  return EthiopianDate.fromGregorian(g) == next ? g : EthiopianDate(e.year + 1, 13, 5).toGregorian();
}

/// Hamle 1 on or before [day]: the start of Ethiopia's fiscal year.
DateTime ethiopianFiscalYearStart(DateTime day) {
  final e = EthiopianDate.fromGregorian(day);
  final fyYear = e.month >= 11 ? e.year : e.year - 1;
  return EthiopianDate(fyYear, 11, 1).toGregorian();
}
