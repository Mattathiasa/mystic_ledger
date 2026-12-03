import '../models/money.dart';
import '../models/unit.dart';

/// "Floors 2 to 8 have 4 apartments each" — how an owner describes the
/// building in the setup wizard instead of typing 54 units by hand.
class FloorPlan {
  const FloorPlan({
    required this.fromFloor,
    required this.toFloor,
    required this.unitsPerFloor,
    required this.type,
    this.description = '',
    this.sizeSqm = 0,
    this.defaultRent = 0,
    this.chargesVat,
  });

  final int fromFloor;
  final int toFloor;
  final int unitsPerFloor;
  final UnitType type;
  final String description;
  final int sizeSqm;
  final Santim defaultRent;

  /// Null means "whatever the unit type normally does".
  final bool? chargesVat;

  UnitUse get use => type.use;

  int get floorCount => toFloor - fromFloor + 1;
  int get unitCount => floorCount * unitsPerFloor;
}

/// The lowest floor the app will take: one basement level, shown as "B".
const int lowestFloor = -1;

/// How a floor is written: "B" for the basement, "G" for the ground floor,
/// the number otherwise.
String floorPrefix(int floor) => switch (floor) {
      -1 => 'B',
      0 => 'G',
      _ => '$floor',
    };

/// The id and label of one unit, e.g. "G-01", "2-01", "9-PH", "10-T", "P1".
///
/// Parking bays are numbered across the whole building rather than per floor,
/// because that is how people refer to them. A penthouse or terrace is named
/// for what it is; a second one on the same floor gets a number after it.
String unitLabel(int floor, int number, UnitType type) => switch (type) {
      UnitType.parking => 'P$number',
      UnitType.penthouse => '${floorPrefix(floor)}-PH${number > 1 ? number : ''}',
      UnitType.terrace => '${floorPrefix(floor)}-T${number > 1 ? number : ''}',
      _ => '${floorPrefix(floor)}-${number.toString().padLeft(2, '0')}',
    };

/// Compares unit labels the way people read them: `P2` before `P10`, and
/// `2-02` before `2-10`.
///
/// A plain string sort puts `P10` between `P1` and `P2`, which makes a row of
/// 20 bays read "P1 … P9" and lists them in an order nobody expects. So each
/// label is compared in runs: digits against digits numerically, everything
/// else as text.
int compareUnitLabels(String a, String b) {
  final ai = _runs(a), bi = _runs(b);
  for (var i = 0; i < ai.length && i < bi.length; i++) {
    final x = ai[i], y = bi[i];
    final xn = int.tryParse(x), yn = int.tryParse(y);
    final c = (xn != null && yn != null) ? xn.compareTo(yn) : x.compareTo(y);
    if (c != 0) return c;
  }
  return ai.length.compareTo(bi.length);
}

/// "P10" → ["P", "10"];  "2-02" → ["2", "-", "02"]
List<String> _runs(String s) {
  final out = <String>[];
  for (var i = 0; i < s.length;) {
    final digit = _isDigit(s[i]);
    var j = i;
    while (j < s.length && _isDigit(s[j]) == digit) {
      j++;
    }
    out.add(s.substring(i, j));
    i = j;
  }
  return out;
}

bool _isDigit(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;

/// Returns a human message if the plans can't make a building, else null.
String? validatePlans(List<FloorPlan> plans) {
  if (plans.isEmpty) return 'Add at least one group of floors.';
  final seen = <int>{};
  for (final p in plans) {
    if (p.fromFloor < lowestFloor || p.toFloor < p.fromFloor) {
      return 'Floors ${floorPrefix(p.fromFloor)}–${floorPrefix(p.toFloor)}: '
          'the last floor must be at or above the first, and no lower than B.';
    }
    if (p.toFloor > 200) return 'More than 200 floors is not supported.';
    if (p.unitsPerFloor < 1 || p.unitsPerFloor > 99) {
      return 'Floors ${floorPrefix(p.fromFloor)}–${floorPrefix(p.toFloor)}: '
          'units per floor must be between 1 and 99.';
    }
    for (var f = p.fromFloor; f <= p.toFloor; f++) {
      if (!seen.add(f)) return 'Floor ${floorPrefix(f)} appears in two groups.';
    }
  }
  return null;
}

/// Expands the plans into units, lowest floor first. The id is the label, so
/// running the wizard's unit step twice writes the same ids and cannot
/// duplicate units.
List<Unit> unitsFromPlans(List<FloorPlan> plans) {
  final error = validatePlans(plans);
  if (error != null) throw ArgumentError(error);
  final out = <Unit>[];
  // Parking bays are numbered once across the building, not per floor.
  var parkingBay = 0;
  for (final p in [...plans]..sort((a, b) => a.fromFloor.compareTo(b.fromFloor))) {
    for (var f = p.fromFloor; f <= p.toFloor; f++) {
      for (var n = 1; n <= p.unitsPerFloor; n++) {
        final number = p.type == UnitType.parking ? ++parkingBay : n;
        final label = unitLabel(f, number, p.type);
        out.add(Unit(
          id: label,
          floor: f,
          label: label,
          type: p.type,
          description: p.description.isNotEmpty ? p.description : p.type.describe,
          sizeSqm: p.sizeSqm,
          defaultRent: p.defaultRent,
          chargesVat: p.chargesVat,
        ));
      }
    }
  }
  return out;
}

/// The building the design was drawn for: one basement of parking, three
/// ground-floor offices, an office on 1, four apartments each on 2–8, a
/// penthouse on 9 and the roof terrace on 10.
///
/// 34 units plus 20 parking bays. Rent and sizes are deliberately left at 0:
/// they are the building's real figures and are entered in Admin.
List<FloorPlan> mixedUseBGPlus10() => const [
      FloorPlan(fromFloor: -1, toFloor: -1, unitsPerFloor: 20, type: UnitType.parking),
      FloorPlan(fromFloor: 0, toFloor: 0, unitsPerFloor: 3, type: UnitType.office),
      FloorPlan(fromFloor: 1, toFloor: 1, unitsPerFloor: 1, type: UnitType.office),
      FloorPlan(fromFloor: 2, toFloor: 8, unitsPerFloor: 4, type: UnitType.apartment),
      FloorPlan(fromFloor: 9, toFloor: 9, unitsPerFloor: 1, type: UnitType.penthouse),
      FloorPlan(fromFloor: 10, toFloor: 10, unitsPerFloor: 1, type: UnitType.terrace),
    ];

/// The name the design gives the preset above.
const String mixedUsePresetName = 'Mixed-use B + G + 10';

/// One row of the Admin floors table: every unit of the same type on one
/// floor, e.g. "2 · Apartments · 4 · 2-01 … 2-04".
class FloorGroup {
  const FloorGroup({required this.floor, required this.type, required this.units});

  final int floor;
  final UnitType type;
  final List<Unit> units;

  int get count => units.length;

  /// "2-01 … 2-04", or just the one id when there is a single unit.
  String get idRange =>
      count == 1 ? units.first.label : '${units.first.label} … ${units.last.label}';

  /// The shared size, or null when the units differ.
  int? get sharedSizeSqm => _shared((u) => u.sizeSqm);

  /// The shared default rent, or null when the units differ.
  Santim? get sharedDefaultRent => _shared((u) => u.defaultRent);

  /// Whether every unit charges VAT, none does, or null when they differ.
  bool? get sharedChargesVat => _shared((u) => u.chargesVat);

  T? _shared<T>(T Function(Unit) of) {
    final first = of(units.first);
    return units.every((u) => of(u) == first) ? first : null;
  }
}
