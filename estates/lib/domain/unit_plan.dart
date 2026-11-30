import '../models/unit.dart';

/// "Floors 4 to 10 have 6 apartments each" — how an owner describes the
/// building in the setup wizard instead of typing 54 units by hand.
class FloorPlan {
  const FloorPlan({
    required this.fromFloor,
    required this.toFloor,
    required this.unitsPerFloor,
    required this.use,
    this.description = '',
  });

  final int fromFloor;
  final int toFloor;
  final int unitsPerFloor;
  final UnitUse use;
  final String description;

  int get floorCount => toFloor - fromFloor + 1;
  int get unitCount => floorCount * unitsPerFloor;
}

/// Label as used across the app: "3-02", ground floor "G-01".
String unitLabel(int floor, int number) =>
    '${floor == 0 ? 'G' : floor}-${number.toString().padLeft(2, '0')}';

/// Returns a human message if the plans can't make a building, else null.
String? validatePlans(List<FloorPlan> plans) {
  if (plans.isEmpty) return 'Add at least one group of floors.';
  final seen = <int>{};
  for (final p in plans) {
    if (p.fromFloor < 0 || p.toFloor < p.fromFloor) {
      return 'Floors ${p.fromFloor}–${p.toFloor}: the last floor must be at or above the first.';
    }
    if (p.toFloor > 200) return 'More than 200 floors is not supported.';
    if (p.unitsPerFloor < 1 || p.unitsPerFloor > 99) {
      return 'Floors ${p.fromFloor}–${p.toFloor}: units per floor must be between 1 and 99.';
    }
    for (var f = p.fromFloor; f <= p.toFloor; f++) {
      if (!seen.add(f)) return 'Floor $f appears in two groups.';
    }
  }
  return null;
}

/// Expands the plans into units, ground floor first. Ids are stable
/// ("f3n2"), so running the wizard's unit step twice can't duplicate units.
List<Unit> unitsFromPlans(List<FloorPlan> plans) {
  final error = validatePlans(plans);
  if (error != null) throw ArgumentError(error);
  final out = <Unit>[];
  for (final p in [...plans]..sort((a, b) => a.fromFloor.compareTo(b.fromFloor))) {
    for (var f = p.fromFloor; f <= p.toFloor; f++) {
      for (var n = 1; n <= p.unitsPerFloor; n++) {
        out.add(Unit(
          id: 'f${f}n$n',
          floor: f,
          label: unitLabel(f, n),
          use: p.use,
          description: p.description.isNotEmpty
              ? p.description
              : (p.use == UnitUse.commercial ? 'Shop / office' : 'Apartment'),
        ));
      }
    }
  }
  return out;
}
