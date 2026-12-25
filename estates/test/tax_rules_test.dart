import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/money.dart';

Building _building(OwnershipType t, [List<CoOwner> owners = const []]) => Building(
      id: 'b',
      name: 'Test Tower',
      city: 'Addis Ababa',
      floorCount: 10,
      ownership: t,
      coOwners: owners,
      vatRegistered: true,
      approvalThreshold: Money.birr(30000),
      createdBy: 'u',
    );

void main() {
  const rules = TaxRules.ethiopia2025;

  group('individual rental brackets', () {
    test('exempt up to 24,000 birr', () {
      expect(rules.individualRentalTax(Money.birr(24000)), 0);
      expect(rules.individualRentalTax(0), 0);
    });

    test('first taxed slice is 15%', () {
      // 6,000 over the exemption × 15% = 900
      expect(rules.individualRentalTax(Money.birr(30000)), Money.birr(900));
    });

    test('tax at the top of the 30% bracket is 34,200', () {
      // 0 + 3,600 + 7,200 + 9,000 + 14,400
      expect(rules.individualRentalTax(Money.birr(168000)), Money.birr(34200));
    });

    test('35% above 168,000', () {
      expect(rules.individualRentalTax(Money.birr(7930000)), Money.birr(2750900));
    });
  });

  test('company pays a flat 30%', () {
    expect(rules.companyRentalTax(Money.birr(15860000)), Money.birr(4758000));
  });

  group('estimateRentalTax', () {
    test('refuses to guess when ownership is unset', () {
      expect(
        estimateRentalTax(
          building: _building(OwnershipType.unset),
          income: Money.birr(1000000),
          deductibleExpenses: 0,
        ),
        isNull,
      );
    });

    test('refuses when co-owner shares do not add up to 100%', () {
      final b = _building(OwnershipType.individuals, const [
        CoOwner(name: 'A', shareBps: 5000),
        CoOwner(name: 'B', shareBps: 3000),
      ]);
      expect(estimateRentalTax(building: b, income: Money.birr(100000), deductibleExpenses: 0), isNull);
    });

    test('splits taxable income by share and taxes each owner separately', () {
      final b = _building(OwnershipType.individuals, const [
        CoOwner(name: 'Yonas', shareBps: 5000),
        CoOwner(name: 'Tigist', shareBps: 3000),
        CoOwner(name: 'Kebede', shareBps: 2000),
      ]);
      final est = estimateRentalTax(
        building: b,
        income: Money.birr(19700000),
        deductibleExpenses: Money.birr(3840000),
      )!;
      expect(est.taxable, Money.birr(15860000));
      expect(est.perOwner.map((o) => o.taxableShare).reduce((a, b) => a + b), est.taxable);
      expect(est.perOwner.map((o) => o.tax).toList(),
          [Money.birr(2750900), Money.birr(1640700), Money.birr(1085600)]);
      expect(est.total, Money.birr(5477200));
    });

    test('expenses larger than income give zero tax, not negative', () {
      final est = estimateRentalTax(
        building: _building(OwnershipType.company),
        income: Money.birr(1000),
        deductibleExpenses: Money.birr(5000),
      )!;
      expect(est.taxable, 0);
      expect(est.total, 0);
    });
  });

  test('fiscal year starts on 8 July', () {
    expect(rules.fiscalYearStart(DateTime(2026, 12, 30)), DateTime(2026, 7, 8));
    expect(rules.fiscalYearStart(DateTime(2026, 7, 7)), DateTime(2025, 7, 8));
  });

  group('Money', () {
    test('percentOf rounds half up to the santim', () {
      expect(Money.percentOf(Money.birr(83000), 1500), Money.birr(12450));
      expect(Money.percentOf(1, 5000), 1); // 0.5 santim → 1
    });

    test('vatInsideGross extracts VAT from an inclusive amount', () {
      expect(Money.vatInsideGross(Money.birr(115), 1500), Money.birr(15));
    });

    test('parse accepts commas and rejects junk', () {
      expect(Money.parse('95,450'), Money.birr(95450));
      expect(Money.parse('12.5'), 1250);
      expect(Money.parse('abc'), isNull);
      expect(Money.parse('-5'), isNull);
    });
  });

  group('configurable rates', () {
    test('round-trips through a map', () {
      final back = TaxRules.fromMap(rules.toMap());
      expect(back.sameRatesAs(rules), isTrue);
      expect(back.individualRentalTax(Money.birr(7930000)), Money.birr(2750900));
    });

    test('the built-in rates are coherent', () {
      expect(rules.problem, isNull);
    });

    test('incoherent rates are refused with a reason', () {
      expect(rules.copyWith(vatRate: 12000).problem, contains('VAT'));
      expect(
        rules.copyWith(individualRentalBrackets: const [Bracket(2400000, 0), Bracket(1000000, 1500), Bracket(null, 3500)]).problem,
        contains('Bracket 2'),
      );
      expect(rules.copyWith(individualRentalBrackets: const [Bracket(2400000, 0)]).problem, contains('open-ended'));
    });

    test('a building with custom rates uses them', () {
      final custom = rules.copyWith(companyRentalRate: 2500);
      final b = _building(OwnershipType.company).copyWith(taxRules: custom);
      expect(b.effectiveTaxRules.companyRentalRate, 2500);
      expect(b.copyWith(defaultTaxRules: true).effectiveTaxRules.companyRentalRate, 3000);
      expect(Building.fromMap('b', b.toMap()).effectiveTaxRules.companyRentalRate, 2500);
    });
  });

  group('the full rate table', () {
    test('round-trips every rate and threshold through toMap/fromMap', () {
      final custom = TaxRules.ethiopia2025.copyWith(
        label: 'Custom',
        withholdingRate: 250,
        withholdingGoodsOver: Money.birr(25000),
        withholdingServicesOver: Money.birr(12000),
        minTurnoverTaxRate: 200,
        quarterlyAdvanceRate: 2000,
        lastYearProfitTax: Money.birr(840000),
        pensionEmployeeRate: 800,
        pensionEmployerRate: 1200,
        leaseAlertDays: 60,
      );
      final back = TaxRules.fromMap(custom.toMap());
      expect(back.withholdingRate, 250);
      expect(back.withholdingGoodsOver, Money.birr(25000));
      expect(back.withholdingServicesOver, Money.birr(12000));
      expect(back.minTurnoverTaxRate, 200);
      expect(back.quarterlyAdvanceRate, 2000);
      expect(back.lastYearProfitTax, Money.birr(840000));
      expect(back.pensionEmployeeRate, 800);
      expect(back.pensionEmployerRate, 1200);
      expect(back.leaseAlertDays, 60);
      expect(back.sameRatesAs(custom), isTrue);
      expect(back.sameRatesAs(TaxRules.ethiopia2025), isFalse);
    });

    test('a map written before these fields existed loads the seeded values', () {
      // What an older building has stored: only the original four keys.
      final old = TaxRules.fromMap({
        'label': 'Old',
        'companyRentalRate': 3000,
        'vatRate': 1500,
        'brackets': [
          {'upTo': null, 'rate': 3500},
        ],
      });
      expect(old.withholdingRate, TaxRules.ethiopia2025.withholdingRate);
      expect(old.withholdingGoodsOver, Money.birr(20000));
      expect(old.withholdingServicesOver, Money.birr(10000));
      expect(old.minTurnoverTaxRate, 250);
      expect(old.quarterlyAdvanceRate, 2500);
      expect(old.pensionEmployeeRate, 700);
      expect(old.pensionEmployerRate, 1100);
      expect(old.leaseAlertDays, 3);
      expect(old.problem, isNull);
    });

    test('the seeded values are the ones the design shows', () {
      const r = TaxRules.ethiopia2025;
      expect(r.vatRate, 1500); //            VAT 15%
      expect(r.withholdingRate, 300); //     Withholding 3%
      expect(r.withholdingGoodsOver, Money.birr(20000));
      expect(r.withholdingServicesOver, Money.birr(10000));
      expect(r.companyRentalRate, 3000); //  Profit tax 30%
      expect(r.minTurnoverTaxRate, 250); //  2.5% on turnover
      expect(r.pensionEmployeeRate, 700); // 7% staff
      expect(r.pensionEmployerRate, 1100); // 11% employer
      expect(r.quarterlyAdvanceRate, 2500); // 25% per quarter
      expect(r.leaseAlertDays, 3);
      expect(r.leaseNotifyDays, 3);
      expect(r.deadlineNotifyDays, 3);
      expect(r.problem, isNull);
    });

    test('each new rate and threshold is validated', () {
      const base = TaxRules.ethiopia2025;
      expect(base.copyWith(withholdingRate: 10001).problem, contains('withholding'));
      expect(base.copyWith(minTurnoverTaxRate: -1).problem, contains('minimum turnover'));
      expect(base.copyWith(quarterlyAdvanceRate: 10001).problem, contains('quarterly advance'));
      expect(base.copyWith(pensionEmployeeRate: 10001).problem, contains('staff pension'));
      expect(base.copyWith(pensionEmployerRate: -1).problem, contains('employer pension'));
      expect(base.copyWith(withholdingGoodsOver: -1).problem, contains('goods threshold'));
      expect(base.copyWith(withholdingServicesOver: -1).problem, contains('services threshold'));
      expect(base.copyWith(lastYearProfitTax: -1).problem, contains("Last year's profit tax"));
      expect(base.copyWith(leaseAlertDays: 0).problem, contains('Rent alerts'));
      expect(base.copyWith(leaseAlertDays: 366).problem, contains('Rent alerts'));
      expect(base.copyWith(leaseAlertDays: 90).problem, isNull);
    });
  });

  group('supplier withholding', () {
    const rules = TaxRules.ethiopia2025;

    Santim wht(Santim amount, SupplyKind supply) =>
        supplierWithholdingOn(amount: amount, supply: supply, rules: rules);

    test('goods withhold only above 20,000, services above 10,000', () {
      // Exactly at the threshold is not "over" it.
      expect(wht(Money.birr(20000), SupplyKind.goods), 0);
      expect(wht(Money.birr(20001), SupplyKind.goods), Money.birr(600.03));
      expect(wht(Money.birr(10000), SupplyKind.services), 0);
      expect(wht(Money.birr(10001), SupplyKind.services), Money.birr(300.03));
    });

    test('the same bill withholds as a service but not as goods', () {
      // 15,000 is over the services threshold and under the goods one — the
      // single most likely thing to get wrong.
      expect(wht(Money.birr(15000), SupplyKind.services), Money.birr(450));
      expect(wht(Money.birr(15000), SupplyKind.goods), 0);
    });

    test('the design worked example: 42,000 of elevator service', () {
      // Accounts.dc.html shows 42,000 with 1,260 withheld and 40,740 paid.
      expect(wht(Money.birr(42000), SupplyKind.services), Money.birr(1260));
    });

    test('salaries are never supplier withholding', () {
      expect(wht(Money.birr(500000), SupplyKind.payroll), 0);
    });

    test('nothing to withhold on nothing', () {
      expect(wht(0, SupplyKind.services), 0);
      expect(wht(-100, SupplyKind.services), 0);
    });

    test('follows the building rates, not a hardcoded 3%', () {
      final custom = rules.copyWith(
        withholdingRate: 500,
        withholdingServicesOver: Money.birr(1000),
      );
      expect(
        supplierWithholdingOn(amount: Money.birr(2000), supply: SupplyKind.services, rules: custom),
        Money.birr(100),
      );
    });

    test('every category is classified, and only salaries is payroll', () {
      for (final c in ExpenseCategory.values) {
        expect(c.supply, isNotNull, reason: c.name);
      }
      expect(ExpenseCategory.salaries.supply, SupplyKind.payroll);
      expect(ExpenseCategory.fuel.supply, SupplyKind.goods);
      // Everything else is treated as a service — the lower threshold.
      expect(ExpenseCategory.elevator.supply, SupplyKind.services);
      expect(ExpenseCategory.other.supply, SupplyKind.services);
    });
  });

  group('the reminder settings', () {
    const rules = TaxRules.ethiopia2025;

    test('a lease reminder cannot arrive before the alert it reminds about', () {
      expect(rules.copyWith(leaseAlertDays: 90, leaseNotifyDays: 30).problem, isNull);
      expect(
        rules.copyWith(leaseAlertDays: 30, leaseNotifyDays: 90).problem,
        contains('cannot arrive before'),
      );
    });

    test('the hour has to be an hour', () {
      expect(rules.copyWith(alertHour: 0).problem, isNull);
      expect(rules.copyWith(alertHour: 23).problem, isNull);
      expect(rules.copyWith(alertHour: 24).problem, contains('between 0 and 23'));
      expect(rules.copyWith(alertHour: -1).problem, contains('between 0 and 23'));
    });

    test('both survive a round trip, and a map written before them still loads', () {
      final back = TaxRules.fromMap(rules.copyWith(leaseNotifyDays: 14, alertHour: 17).toMap());
      expect(back.leaseNotifyDays, 14);
      expect(back.alertHour, 17);

      expect(TaxRules.fromMap(rules.copyWith(deadlineNotifyDays: 10).toMap()).deadlineNotifyDays, 10);
      expect(rules.copyWith(deadlineNotifyDays: 0).problem, contains('deadline alert'));
      expect(TaxRules.fromMap(rules.toMap()..remove('deadlineNotifyDays')).deadlineNotifyDays, 3);

      final older = rules.toMap()..remove('leaseNotifyDays')..remove('alertHour');
      final loaded = TaxRules.fromMap(older);
      expect(loaded.leaseNotifyDays, rules.leaseNotifyDays, reason: 'falls back to the seed');
      expect(loaded.alertHour, rules.alertHour);
    });
  });
}
