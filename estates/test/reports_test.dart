import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/reports.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  test('csvCell quotes only when needed', () {
    expect(csvCell('plain'), 'plain');
    expect(csvCell('Selam Trading, PLC'), '"Selam Trading, PLC"');
    expect(csvCell('say "hi"'), '"say ""hi"""');
    expect(csvCell(null), '');
  });

  test('month report on the sample building adds up', () async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    final r = buildMonthReport(year: 2026, month: 12, invoices: s.invoiceViews, payments: s.payments, expenses: s.expenses);

    final approvedDec = s.expenses
        .where((e) => e.counts && e.spentOn.year == 2026 && e.spentOn.month == 12)
        .fold<int>(0, (t, e) => t + e.amount);
    expect(r.cashOut, approvedDec);
    expect(r.expensesByCategory.values.fold<int>(0, (a, b) => a + b), r.cashOut);
    expect(r.netCash, r.cashIn - r.cashOut);
    expect(r.rentInvoiced, greaterThan(0));
  });

  test('trailingMonths ends with the given month, oldest first', () {
    final months = trailingMonths(DateTime(2026, 12), 6);
    expect(months, [
      DateTime(2026, 7), DateTime(2026, 8), DateTime(2026, 9),
      DateTime(2026, 10), DateTime(2026, 11), DateTime(2026, 12),
    ]);
  });

  test('trailingMonths rolls the year back across January', () {
    final months = trailingMonths(DateTime(2026, 2), 4);
    expect(months, [DateTime(2025, 11), DateTime(2025, 12), DateTime(2026, 1), DateTime(2026, 2)]);
  });

  test('exports have a header and one line per item', () async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    final roll = rentRollCsv(s.invoiceViews, 2026, 12).split('\n');
    expect(roll.first, startsWith('invoice,unit,tenant'));
    expect(roll.length - 1, s.invoiceViews.where((v) => v.invoice.isFor(2026, 12)).length);
    // Amounts are plain numbers a spreadsheet can sum.
    expect(roll[1].split(',')[5], matches(RegExp(r'^\d+\.\d{2}$')));
  });
}
