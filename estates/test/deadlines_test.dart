import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/screens/deadlines.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  test('deadlines: add, list soonest first, mark done, permissions', () async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    expect(s.deadlines, isEmpty); // the app never invents filing dates

    await s.saveDeadline(title: 'Rental tax', dueDate: DateTime(2027, 3, 1));
    await s.saveDeadline(title: 'VAT return', dueDate: DateTime(2027, 1, 5), amount: Money.birr(78210));
    await _settle();
    expect(s.openDeadlines.map((d) => d.title), ['VAT return', 'Rental tax']);
    expect(s.deadlinesWithin(14).map((d) => d.title), ['VAT return']);
    expect(deadlineWhen(s.openDeadlines.first, today), 'IN 6 DAYS');

    await s.markDeadlineDone(s.openDeadlines.first);
    await _settle();
    expect(s.openDeadlines.map((d) => d.title), ['Rental tax']);

    // Everybody in the sample building owns it or keeps its books, so a
    // member without the settings capability has to be tested through
    // finance, which does not hold it by default.
    s.actAs('accountant'); // finance cannot save a deadline
    expect(() => s.saveDeadline(title: 'x', dueDate: today), throwsStateError);
    s.actAs('netsanet'); // finance cannot delete one either, only owners
    expect(() => s.deleteDeadline(s.deadlines.first), throwsStateError);
  });
}
