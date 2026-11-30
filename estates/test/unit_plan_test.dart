import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/unit_plan.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

void main() {
  const designBuilding = [
    FloorPlan(fromFloor: 1, toFloor: 3, unitsPerFloor: 4, use: UnitUse.commercial),
    FloorPlan(fromFloor: 4, toFloor: 10, unitsPerFloor: 6, use: UnitUse.residential),
  ];

  test('the design building has 54 units', () {
    final units = unitsFromPlans(designBuilding);
    expect(units, hasLength(54));
    expect(units.first.label, '1-01');
    expect(units.last.label, '10-06');
    expect(units.where((u) => u.use == UnitUse.commercial), hasLength(12));
  });

  test('commercial units charge VAT by default, homes do not', () {
    final units = unitsFromPlans(designBuilding);
    expect(units.firstWhere((u) => u.floor == 2).chargesVat, isTrue);
    expect(units.firstWhere((u) => u.floor == 7).chargesVat, isFalse);
  });

  test('ground floor is labelled G', () {
    final units = unitsFromPlans(const [FloorPlan(fromFloor: 0, toFloor: 0, unitsPerFloor: 2, use: UnitUse.commercial)]);
    expect(units.map((u) => u.label), ['G-01', 'G-02']);
  });

  test('ids are unique and stable', () {
    final a = unitsFromPlans(designBuilding).map((u) => u.id).toList();
    final b = unitsFromPlans(designBuilding).map((u) => u.id).toList();
    expect(a.toSet(), hasLength(a.length));
    expect(a, b);
  });

  test('overlapping floors are refused', () {
    expect(
      validatePlans(const [
        FloorPlan(fromFloor: 1, toFloor: 5, unitsPerFloor: 4, use: UnitUse.commercial),
        FloorPlan(fromFloor: 5, toFloor: 8, unitsPerFloor: 4, use: UnitUse.residential),
      ]),
      contains('Floor 5'),
    );
    expect(validatePlans(const []), isNotNull);
    expect(validatePlans(const [FloorPlan(fromFloor: 3, toFloor: 2, unitsPerFloor: 1, use: UnitUse.residential)]), isNotNull);
  });
}
