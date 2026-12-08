import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/dates.dart';
import 'package:mystic_ledger_estates/domain/ethiopian_calendar.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';

void main() {
  // 8 Dec 2026 is Hidar 29, 2019 in the Ethiopian calendar.
  final today = DateTime(2026, 12, 8);

  test('a date reads in both calendars', () {
    expect(ethiopian(today), 'Hidar 29, 2019');
    expect(gregorian(today), 'Dec 8, 2026');
    expect(bothCalendars(today), 'Hidar 29, 2019 · Dec 8, 2026');
    expect(bothShort(today), 'Hidar 29 · Dec 8');
  });

  group('the fiscal year', () {
    final start = TaxRules.ethiopia2025.fiscalYearStart(today);

    test('starts on Hamle 1, which is what the rules already compute', () {
      expect(EthiopianDate.fromGregorian(start).month, 11, reason: 'Hamle');
      expect(EthiopianDate.fromGregorian(start).day, 1);
      expect(start, DateTime(2026, 7, 8));
    });

    test('ends on Sene 30 of the following Ethiopian year', () {
      final end = fiscalYearEnd(start);
      final e = EthiopianDate.fromGregorian(end);
      expect(e.month, 10, reason: 'Sene');
      expect(e.day, 30);
      expect(e.year, 2019);
      expect(end, DateTime(2027, 7, 7));
    });

    test('reads as the span Matty describes, in both calendars', () {
      expect(
        fiscalYearSpan(start),
        'Hamle 1, 2018 – Sene 30, 2019 · Jul 8, 2026 – Jul 7, 2027',
      );
      expect(fiscalYearName(start), '2018/19');
    });

    test('the next year begins the day after this one ends', () {
      final end = fiscalYearEnd(start);
      final next = TaxRules.ethiopia2025.fiscalYearStart(end.add(const Duration(days: 1)));
      expect(next, end.add(const Duration(days: 1)));
      expect(EthiopianDate.fromGregorian(next).month, 11);
    });

    test('a day inside the year belongs to it, and Pagume is not skipped', () {
      // Pagume 2018 falls between Nehase and Meskerem, inside this year.
      final pagume = const EthiopianDate(2018, 13, 3).toGregorian();
      expect(pagume.isAfter(start), isTrue);
      expect(pagume.isBefore(fiscalYearEnd(start)), isTrue);
      expect(TaxRules.ethiopia2025.fiscalYearStart(pagume), start);
    });
  });
}
