import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/money.dart';

void main() {
  const rules = TaxRules.ethiopia2025;

  group('employment income tax', () {
    // Every figure here is read off design/Payroll.dc.html. If the brackets
    // are ever edited by hand these are what prove the schedule still
    // produces the numbers the building was shown.
    test('matches the design worked figures, person by person', () {
      expect(rules.employmentTax(Money.birr(25000)), Money.birr(6700)); // manager
      expect(rules.employmentTax(Money.birr(6000)), Money.birr(700)); //   guard
      expect(rules.employmentTax(Money.birr(4500)), Money.birr(400)); //   cleaner
    });

    test('the whole payroll reconciles to the design totals', () {
      const gross = [25000, 6000, 6000, 6000, 4500, 4500];
      final total = gross.fold<int>(0, (t, g) => t + Money.birr(g));
      final tax = gross.fold<int>(0, (t, g) => t + rules.employmentTax(Money.birr(g)));
      final employee = gross.fold<int>(
          0, (t, g) => t + Money.percentOf(Money.birr(g), rules.pensionEmployeeRate));
      final employer = gross.fold<int>(
          0, (t, g) => t + Money.percentOf(Money.birr(g), rules.pensionEmployerRate));

      expect(total, Money.birr(52000));
      expect(tax, Money.birr(9600));
      expect(employee, Money.birr(3640));
      expect(employer, Money.birr(5720));
      // Take home, and what the building really spends.
      expect(total - tax - employee, Money.birr(38760));
      expect(total + employer, Money.birr(57720));
      // The pension agency gets both halves.
      expect(employee + employer, Money.birr(9360));
    });

    test('the first band is free, and the boundaries are inclusive', () {
      expect(rules.employmentTax(0), 0);
      expect(rules.employmentTax(Money.birr(2000)), 0, reason: 'top of the free band');
      // One birr into the next band is taxed only on that birr.
      expect(rules.employmentTax(Money.birr(2001)), Money.percentOf(Money.birr(1), 1500));
    });

    test('each band is taxed at its own rate, not the whole salary', () {
      // 10,000 is the top of the 25% band: 0 + 300 + 600 + 750.
      expect(rules.employmentTax(Money.birr(10000)), Money.birr(1650));
      // A flat 25% of 10,000 would be 2,500 — the mistake this guards.
      expect(rules.employmentTax(Money.birr(10000)), isNot(Money.birr(2500)));
    });

    test('a negative or zero gross pays nothing', () {
      expect(rules.employmentTax(-Money.birr(1000)), 0);
    });

    test('is a separate schedule from rental income tax', () {
      // The same amount is taxed differently as salary and as annual rent.
      final asSalary = rules.employmentTax(Money.birr(25000));
      final asRent = rules.individualRentalTax(Money.birr(25000));
      expect(asSalary, isNot(asRent));
      expect(rules.employmentBrackets, isNot(rules.individualRentalBrackets));
    });
  });

  group('editing the schedule', () {
    test('round-trips through toMap/fromMap', () {
      final custom = rules.copyWith(employmentBrackets: const [
        Bracket(300000, 0),
        Bracket(null, 2000),
      ]);
      final back = TaxRules.fromMap(custom.toMap());
      expect(back.employmentBrackets, hasLength(2));
      expect(back.employmentTax(Money.birr(5000)), Money.percentOf(Money.birr(2000), 2000));
    });

    test('a map written before payroll existed keeps the seeded schedule', () {
      final old = TaxRules.fromMap({
        'label': 'Old',
        'companyRentalRate': 3000,
        'vatRate': 1500,
        'brackets': [
          {'upTo': null, 'rate': 3500},
        ],
      });
      expect(old.employmentBrackets, TaxRules.defaultEmploymentBrackets);
      expect(old.employmentTax(Money.birr(6000)), Money.birr(700));
    });

    test('an incoherent schedule is refused with a reason', () {
      expect(rules.copyWith(employmentBrackets: const []).problem, contains('employment bracket'));
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 0)]).problem,
        contains('open-ended'),
      );
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 0), Bracket(100000, 1500), Bracket(null, 3500)])
            .problem,
        contains('must end above'),
      );
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 20000), Bracket(null, 3500)]).problem,
        contains('between 0% and 100%'),
      );
    });
  });
}
