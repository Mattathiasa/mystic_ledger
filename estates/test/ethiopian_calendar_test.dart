import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/ethiopian_calendar.dart';

void main() {
  test('known dates', () {
    expect(EthiopianDate.fromGregorian(DateTime(2026, 9, 11)), const EthiopianDate(2019, 1, 1));
    expect(EthiopianDate.fromGregorian(DateTime(2027, 9, 12)), const EthiopianDate(2020, 1, 1));
    expect(EthiopianDate.fromGregorian(DateTime(2027, 9, 11)), const EthiopianDate(2019, 13, 6)); // Pagume 6
    expect(EthiopianDate.fromGregorian(DateTime(2026, 1, 7)), const EthiopianDate(2018, 4, 29)); // Genna
    expect(EthiopianDate.fromGregorian(DateTime(2026, 11, 30)).toString(), 'Hidar 21, 2019 EC');
  });

  test('there and back for every day 1990–2060', () {
    var d = DateTime(1990, 1, 1);
    final end = DateTime(2060, 1, 1);
    while (d.isBefore(end)) {
      expect(EthiopianDate.fromGregorian(d).toGregorian(), d, reason: '$d');
      d = DateTime(d.year, d.month, d.day + 1);
    }
  });

  test('fiscal year starts on Hamle 1', () {
    expect(ethiopianFiscalYearStart(DateTime(2026, 12, 30)), DateTime(2026, 7, 8));
    expect(ethiopianFiscalYearStart(DateTime(2026, 7, 7)), DateTime(2025, 7, 8));
    expect(ethiopianFiscalYearStart(DateTime(2026, 7, 8)), DateTime(2026, 7, 8));
  });

  test('Amharic month names', () {
    expect(const EthiopianDate(2019, 3, 21).toAmharic(), 'ኅዳር 21, 2019');
  });
}
