import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/unit_plan.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

void main() {
  const twoGroups = [
    FloorPlan(fromFloor: 1, toFloor: 3, unitsPerFloor: 4, type: UnitType.office),
    FloorPlan(fromFloor: 4, toFloor: 10, unitsPerFloor: 6, type: UnitType.apartment),
  ];

  test('plans expand to one unit each, lowest floor first', () {
    final units = unitsFromPlans(twoGroups);
    expect(units, hasLength(54));
    expect(units.first.label, '1-01');
    expect(units.last.label, '10-06');
    expect(units.where((u) => u.use == UnitUse.commercial), hasLength(12));
  });

  test('offices charge VAT by default, homes do not', () {
    final units = unitsFromPlans(twoGroups);
    expect(units.firstWhere((u) => u.floor == 2).chargesVat, isTrue);
    expect(units.firstWhere((u) => u.floor == 7).chargesVat, isFalse);
  });

  test('ground floor is G, the basement is B', () {
    expect(floorPrefix(0), 'G');
    expect(floorPrefix(-1), 'B');
    expect(floorPrefix(7), '7');
    final ground = unitsFromPlans(
      const [FloorPlan(fromFloor: 0, toFloor: 0, unitsPerFloor: 2, type: UnitType.office)],
    );
    expect(ground.map((u) => u.label), ['G-01', 'G-02']);
  });

  test('the id is the label, and both are stable across runs', () {
    final a = unitsFromPlans(twoGroups);
    final b = unitsFromPlans(twoGroups);
    expect(a.map((u) => u.id).toSet(), hasLength(a.length));
    expect(a.map((u) => u.id), b.map((u) => u.id));
    expect(a.every((u) => u.id == u.label), isTrue);
  });

  test('penthouse, terrace and parking are named for what they are', () {
    expect(unitLabel(9, 1, UnitType.penthouse), '9-PH');
    expect(unitLabel(10, 1, UnitType.terrace), '10-T');
    expect(unitLabel(-1, 7, UnitType.parking), 'P7');
    expect(unitLabel(2, 3, UnitType.apartment), '2-03');
    // A second penthouse on the same floor still gets a distinct id.
    expect(unitLabel(9, 2, UnitType.penthouse), '9-PH2');
  });

  test('overlapping floors are refused, and nothing below B', () {
    expect(
      validatePlans(const [
        FloorPlan(fromFloor: 1, toFloor: 5, unitsPerFloor: 4, type: UnitType.office),
        FloorPlan(fromFloor: 5, toFloor: 8, unitsPerFloor: 4, type: UnitType.apartment),
      ]),
      contains('Floor 5'),
    );
    expect(validatePlans(const []), isNotNull);
    expect(
      validatePlans(const [FloorPlan(fromFloor: 3, toFloor: 2, unitsPerFloor: 1, type: UnitType.apartment)]),
      isNotNull,
    );
    // One basement level is allowed; two are not.
    expect(
      validatePlans(const [FloorPlan(fromFloor: -1, toFloor: -1, unitsPerFloor: 20, type: UnitType.parking)]),
      isNull,
    );
    expect(
      validatePlans(const [FloorPlan(fromFloor: -2, toFloor: -1, unitsPerFloor: 4, type: UnitType.parking)]),
      isNotNull,
    );
  });

  group('the Mixed-use B + G + 10 preset', () {
    final units = unitsFromPlans(mixedUseBGPlus10());

    test('is 34 units plus 7 parking bays', () {
      expect(units.where((u) => u.type != UnitType.parking), hasLength(34));
      expect(units.where((u) => u.type == UnitType.parking), hasLength(7));
      expect(units, hasLength(41));
    });

    test('names every unit the way the design does', () {
      final ids = units.map((u) => u.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      // Basement parking, numbered across the building.
      expect(ids, containsAll(['P1', 'P7']));
      expect(ids, isNot(contains('P8')));
      // Three ground-floor offices and one on floor 1.
      expect(ids, containsAll(['G-01', 'G-02', 'G-03', '1-01']));
      // Four apartments each on 2 to 8.
      expect(ids, containsAll(['2-01', '8-04']));
      expect(units.where((u) => u.type == UnitType.apartment), hasLength(28));
      // The penthouse and the roof terrace.
      expect(ids, containsAll(['9-PH', '10-T']));
      expect(ids, isNot(contains('9-01')));
      expect(ids, isNot(contains('10-01')));
    });

    test('charges VAT on offices, parking and the terrace only', () {
      bool vatFor(String id) => units.firstWhere((u) => u.id == id).chargesVat;
      expect(vatFor('G-01'), isTrue);
      expect(vatFor('1-01'), isTrue);
      expect(vatFor('P1'), isTrue);
      expect(vatFor('10-T'), isTrue);
      expect(vatFor('2-01'), isFalse);
      expect(vatFor('9-PH'), isFalse);
    });

    test('leaves sizes and rents at zero — they are the building\'s real figures', () {
      expect(units.every((u) => u.sizeSqm == 0 && u.defaultRent == 0), isTrue);
    });
  });

  group('the preset is one description of the building', () {
    // The setup wizard builds its floor-group rows straight from
    // mixedUseBGPlus10(), and Admin applies the same function. These guard the
    // shape both of them depend on, so a change to one cannot silently give
    // the two screens different buildings.
    test('is exactly six floor groups', () {
      final plans = mixedUseBGPlus10();
      expect(plans, hasLength(6));
      expect(
        plans.map((p) => '${p.fromFloor}..${p.toFloor}:${p.unitsPerFloor}:${p.type.name}'),
        [
          '-1..-1:7:parking',
          '0..0:3:office',
          '1..1:1:office',
          '2..8:4:apartment',
          '9..9:1:penthouse',
          '10..10:1:terrace',
        ],
      );
    });

    test('every group is valid on its own and together', () {
      expect(validatePlans(mixedUseBGPlus10()), isNull);
      for (final p in mixedUseBGPlus10()) {
        expect(validatePlans([p]), isNull, reason: 'floor ${p.fromFloor}');
      }
    });

    test('round-tripping the groups through the wizard gives the same units', () {
      // What the wizard does: read each group's numbers back out as text and
      // rebuild the plan from them.
      final rebuilt = [
        for (final p in mixedUseBGPlus10())
          FloorPlan(
            fromFloor: int.parse('${p.fromFloor}'),
            toFloor: int.parse('${p.toFloor}'),
            unitsPerFloor: int.parse('${p.unitsPerFloor}'),
            type: p.type,
          ),
      ];
      expect(
        unitsFromPlans(rebuilt).map((u) => u.id),
        unitsFromPlans(mixedUseBGPlus10()).map((u) => u.id),
      );
      expect(unitsFromPlans(rebuilt), hasLength(41));
    });
  });

  group('compareUnitLabels reads numbers as numbers', () {
    test('bays sort P1, P2 ... P10, P20 — not P1, P10, P2', () {
      final bays = [for (var n = 1; n <= 21; n++) 'P$n']..shuffle();
      bays.sort(compareUnitLabels);
      expect(bays.first, 'P1');
      expect(bays[1], 'P2');
      expect(bays[9], 'P10');
      expect(bays.last, 'P21');
      // The bug this replaces: a plain string sort puts P10 second.
      final plain = [for (var n = 1; n <= 21; n++) 'P$n']..sort();
      expect(plain[1], 'P10');
    });

    test('a 7-bay row reads P1 … P7, which is what the table shows', () {
      final units = unitsFromPlans(mixedUseBGPlus10())
          .where((u) => u.type == UnitType.parking)
          .toList()
        ..sort((a, b) => compareUnitLabels(a.label, b.label));
      final group = FloorGroup(floor: -1, type: UnitType.parking, units: units);
      expect(group.idRange, 'P1 … P7');
    });

    test('ordinary unit labels sort by floor number, then within the floor', () {
      final out = ['2-10', '2-02', '2-01', '10-T', '9-PH', 'G-03', 'G-01']..sort(compareUnitLabels);
      // Floor 2, then 9, then 10 — a string sort would put "10-T" first,
      // before floor 2. Letters come after digits, so G lands last.
      expect(out, ['2-01', '2-02', '2-10', '9-PH', '10-T', 'G-01', 'G-03']);
      expect(['10-T', '2-01']..sort(), ['10-T', '2-01'], reason: 'the string sort this replaces');
    });

    test('equal prefixes fall back to length, and identical labels tie', () {
      expect(compareUnitLabels('9-PH', '9-PH'), 0);
      expect(compareUnitLabels('9-PH', '9-PH2'), lessThan(0));
      expect(compareUnitLabels('P02', 'P2'), 0, reason: 'leading zeros compare numerically');
    });
  });
}
