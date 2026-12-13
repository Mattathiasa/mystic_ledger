import '../l10n/l10n.dart';
import 'ethiopian_calendar.dart';

/// Dates in both calendars, from one place.
///
/// The ledger is kept in Addis: rent falls due on an Ethiopian day, the
/// fiscal year runs Hamle to Sene, and the bank statement is Gregorian.
/// Showing one calendar makes somebody convert in their head; showing two,
/// formatted differently on each screen, makes them check which is which.
/// So every date on screen comes through here.
///
/// Amharic month names are used when the interface is in Amharic — the month
/// is a name, not data, and "ኅዳር" is what it is called.

const _gregorianMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Hidar 29, 2019" — or "ኅዳር 29, 2019" in Amharic.
String ethiopian(DateTime day) {
  final e = EthiopianDate.fromGregorian(day);
  return L10n.instance.isAmharic ? e.toAmharic() : '${e.monthName} ${e.day}, ${e.year}';
}

/// "Hidar 29" — the same, without the year, for a row that already says it.
String ethiopianShort(DateTime day) {
  final e = EthiopianDate.fromGregorian(day);
  return '${L10n.instance.isAmharic ? e.monthNameAm : e.monthName} ${e.day}';
}

/// "Hidar" — or "ኅዳር" in Amharic — the month alone, for a chart axis
/// where there's no single day to anchor on, unlike every other date
/// this file formats.
String ethiopianMonthName(DateTime day) {
  final e = EthiopianDate.fromGregorian(day);
  return L10n.instance.isAmharic ? e.monthNameAm : e.monthName;
}

/// "Dec 8, 2026".
String gregorian(DateTime day) => '${_gregorianMonths[day.month - 1]} ${day.day}, ${day.year}';

/// "Hidar 29, 2019 · Dec 8, 2026" — the full form, for anywhere a date is
/// the subject rather than an aside.
String bothCalendars(DateTime day) => '${ethiopian(day)} · ${gregorian(day)}';

/// "Hidar 29 · Dec 8" — for a table that cannot spare the width.
String bothShort(DateTime day) =>
    '${ethiopianShort(day)} · ${_gregorianMonths[day.month - 1]} ${day.day}';

/// The fiscal year as Ethiopia keeps it: Hamle 1 to Sene 30, written out in
/// both calendars.
///
/// [start] is the Hamle 1 the year began on — `TaxRules.fiscalYearStart`
/// already works it out. The year ends on the last day before the next one
/// begins, which is Sene 30 of the following Ethiopian year.
String fiscalYearSpan(DateTime start) {
  final end = fiscalYearEnd(start);
  return '${ethiopian(start)} – ${ethiopian(end)} · '
      '${gregorian(start)} – ${gregorian(end)}';
}

/// "2018/19" — the two Ethiopian years a fiscal year spans.
String fiscalYearName(DateTime start) {
  final from = EthiopianDate.fromGregorian(start);
  return '${from.year}/${(from.year + 1) % 100}';
}

/// Sene 30 of the Ethiopian year after the one [start] falls in: the last
/// day of the fiscal year that began on that Hamle 1.
DateTime fiscalYearEnd(DateTime start) {
  final from = EthiopianDate.fromGregorian(start);
  return EthiopianDate(from.year + 1, 10, 30).toGregorian();
}
