import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/invoice_generator.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

void main() {
  const rules = TaxRules.ethiopia2025;

  Building building({bool vatRegistered = true}) => Building(
        id: 'b',
        name: 'TAMSS',
        city: 'Addis Ababa',
        floorCount: 10,
        ownership: OwnershipType.company,
        coOwners: const [],
        vatRegistered: vatRegistered,
        approvalThreshold: 3000000,
        createdBy: 'u',
      );

  Unit unit(UnitType type) => Unit(id: 'u', floor: 2, label: 'u', type: type, description: '');

  test('an office in a VAT-registered building shows rent, VAT and total', () {
    final priced = rentWithVat(
      rent: Money.birr(70000),
      unit: unit(UnitType.office),
      building: building(),
      rules: rules,
    );
    expect(priced.rent, Money.birr(70000));
    expect(priced.vat, Money.birr(10500), reason: '15%');
    expect(priced.total, Money.birr(80500));
    expect(priced.charged, isTrue);
  });

  test('a home charges none, and shows no VAT line rather than a zero', () {
    final priced = rentWithVat(
      rent: Money.birr(22000),
      unit: unit(UnitType.apartment),
      building: building(),
      rules: rules,
    );
    expect(priced.vat, 0);
    expect(priced.total, priced.rent);
    expect(priced.charged, isFalse, reason: 'a zero on screen reads as a mistake');
  });

  test('a building that is not VAT-registered charges none on anything', () {
    for (final t in [UnitType.office, UnitType.terrace, UnitType.parking]) {
      final priced = rentWithVat(
        rent: Money.birr(70000),
        unit: unit(t),
        building: building(vatRegistered: false),
        rules: rules,
      );
      expect(priced.charged, isFalse, reason: t.name);
    }
  });

  test('a missing unit or building is treated as charging nothing, not as a crash', () {
    expect(rentWithVat(rent: 100, unit: null, building: building(), rules: rules).charged, isFalse);
    expect(rentWithVat(rent: 100, unit: unit(UnitType.office), building: null, rules: rules).charged, isFalse);
  });

  test('the rate comes from the building, so a changed rate moves the total', () {
    final priced = rentWithVat(
      rent: Money.birr(70000),
      unit: unit(UnitType.office),
      building: building(),
      rules: rules.copyWith(vatRate: 1000),
    );
    expect(priced.vat, Money.birr(7000));
  });
}
