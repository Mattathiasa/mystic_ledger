import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/alerts.dart';
import 'package:mystic_ledger_estates/domain/ethiopian_calendar.dart';
import 'package:mystic_ledger_estates/models/deadline.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  final today = DateTime(2026, 12, 25);
  final due = DateTime(2027, 1, 8); // Tahsas 30, 2019

  Future<EstatesState> load() async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    return s;
  }

  test('next year falls on the same Ethiopian date, and Pagume 6 has one to fall back to', () {
    // Meskerem 1 is 11 September in 2026 and 12 September in 2027.
    expect(sameEthiopianDayNextYear(DateTime(2026, 9, 11)), DateTime(2027, 9, 12));
    final pagume6 = const EthiopianDate(2019, 13, 6).toGregorian();
    expect(EthiopianDate.fromGregorian(sameEthiopianDayNextYear(pagume6)), const EthiopianDate(2020, 13, 5));
  });

  test('nothing is due until somebody enters it', () async {
    final s = await load();
    expect(s.propertyTaxDue, isNull);
    expect(() => s.savePropertyTax(amount: 0, dueDate: due), throwsArgumentError);
  });

  test('paying one year keeps the receipt and puts the next in its place', () async {
    final s = await load();
    await s.savePropertyTax(amount: Money.birr(120000), dueDate: due);
    await _settle();
    final first = s.propertyTaxDue!;
    expect(first.id, 'property-tax-2019');

    await expectLater(s.markPropertyTaxPaid(first, receiptNo: ' '), throwsArgumentError);
    expect(() => s.markDeadlineDone(first), throwsArgumentError, reason: 'not without a receipt');

    await s.markPropertyTaxPaid(first, receiptNo: 'AA-77');
    await _settle();
    expect(s.propertyTaxPaid!.receiptNo, 'AA-77');
    final next = s.propertyTaxDue!;
    expect(next.id, 'property-tax-2020');
    expect(next.amount, Money.birr(120000));
    expect(next.dueDate, sameEthiopianDayNextYear(due));
  });

  test('changing it edits the year owed; reopening and paying again adds no second year', () async {
    final s = await load();
    await s.savePropertyTax(amount: Money.birr(100000), dueDate: due);
    await _settle();
    await s.savePropertyTax(amount: Money.birr(110000), dueDate: due);
    await _settle();
    expect(s.deadlines.where((d) => d.isPropertyTax), hasLength(1));

    await s.markPropertyTaxPaid(s.propertyTaxDue!, receiptNo: 'R1');
    await _settle();
    await s.savePropertyTax(amount: Money.birr(130000), dueDate: s.propertyTaxDue!.dueDate);
    await _settle();
    await s.markDeadlineDone(s.propertyTaxPaid!, done: false);
    await _settle();
    expect(s.propertyTaxDue!.receiptNo, isEmpty);
    await s.markPropertyTaxPaid(s.propertyTaxDue!, receiptNo: 'R2');
    await _settle();
    expect(s.deadlines.where((d) => d.isPropertyTax), hasLength(2));
    expect(s.propertyTaxDue!.amount, Money.birr(130000), reason: 'the edited year is left alone');
  });

  test('only somebody who may change settings sets it or pays it', () async {
    final s = await load();
    s.actAs('accountant');
    expect(() => s.savePropertyTax(amount: 100, dueDate: due), throwsStateError);
  });

  test('the phone warns three days before, like any deadline', () async {
    final s = await load();
    await s.savePropertyTax(amount: Money.birr(120000), dueDate: due);
    await _settle();
    final alerts = s.scheduledAlerts.where((a) => a.kind == AlertKind.deadline).toList();
    expect(alerts.map((a) => a.when.day), [5, 8]);
    expect(alerts.first.body, contains('Property tax'));
  });

  test('it is stored with its kind, and an older deadline is an ordinary one', () {
    final d = Deadline(
        id: 'x', title: 'Property tax', dueDate: due, createdByName: 'A', kind: DeadlineKind.propertyTax, receiptNo: 'R');
    expect(Deadline.fromMap('x', d.toMap()).isPropertyTax, isTrue);
    expect(Deadline.fromMap('x', d.toMap()).receiptNo, 'R');
    expect(Deadline.fromMap('x', d.toMap()..remove('kind')..remove('receiptNo')).isPropertyTax, isFalse);
  });

  test('nothing is withheld from a tax', () {
    expect(ExpenseCategory.propertyTax.supply, SupplyKind.government);
  });
}
