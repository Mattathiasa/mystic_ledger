import 'firestore_codec.dart';
import 'money.dart';

/// Whether a unit is let commercially or as a home. Kept as its own idea
/// because the rental-tax rules and the VAT question both turn on it, and it
/// is still what `firestore.rules` validates.
enum UnitUse { commercial, residential }

/// What the unit actually is. The building has offices on the lower floors,
/// apartments in the middle, one penthouse, a terrace and basement parking.
enum UnitType { office, apartment, penthouse, terrace, parking, storage }

extension UnitTypeFacts on UnitType {
  /// Homes are residential; everything else is let commercially.
  UnitUse get use => switch (this) {
        UnitType.apartment || UnitType.penthouse => UnitUse.residential,
        UnitType.office || UnitType.terrace || UnitType.parking || UnitType.storage => UnitUse.commercial,
      };

  /// VAT is charged on office, terrace and parking rent. Apartments and the
  /// penthouse are homes, and storage follows them — the accountant confirms
  /// this before anything is filed, and each unit can override it.
  bool get chargesVatByDefault => switch (this) {
        UnitType.office || UnitType.terrace || UnitType.parking => true,
        UnitType.apartment || UnitType.penthouse || UnitType.storage => false,
      };

  String get label => switch (this) {
        UnitType.office => 'Office',
        UnitType.apartment => 'Apartment',
        UnitType.penthouse => 'Penthouse',
        UnitType.terrace => 'Terrace',
        UnitType.parking => 'Parking',
        UnitType.storage => 'Storage',
      };

  /// What goes in the description when nobody typed one.
  String get describe => switch (this) {
        UnitType.office => 'Office',
        UnitType.apartment => 'Apartment',
        UnitType.penthouse => 'Penthouse apartment',
        UnitType.terrace => 'Roof terrace',
        UnitType.parking => 'Parking bay',
        UnitType.storage => 'Store room',
      };
}

class Unit {
  /// The human id, which is also the document id: "G-01", "2-01", "9-PH",
  /// "10-T", "P1". People read these out to each other, so they are the id
  /// rather than something opaque sitting next to one.
  final String id;

  /// Storey. 0 is the ground floor ("G"), −1 the basement ("B").
  final int floor;

  /// Same as [id]. Kept as its own field because screens, invoices and the
  /// audit scroll all read `label`, and an id is not always a label.
  final String label;

  final UnitType type;
  final String description;

  /// Floor area in whole square metres; 0 when nobody has measured it.
  final int sizeSqm;

  /// What this unit normally rents for. A lease may still differ.
  final Santim defaultRent;

  /// Whether rent on this unit carries VAT. Defaults to
  /// [UnitTypeFacts.chargesVatByDefault]; set it false for a commercial unit
  /// your accountant says is exempt.
  final bool chargesVat;

  /// Commercial or residential, decided by [type] — never stored separately,
  /// so the two can't drift apart.
  UnitUse get use => type.use;

  const Unit({
    required this.id,
    required this.floor,
    required this.label,
    required this.type,
    this.description = '',
    this.sizeSqm = 0,
    this.defaultRent = 0,
    bool? chargesVat,
  }) : chargesVat = chargesVat ?? (type == UnitType.office || type == UnitType.terrace || type == UnitType.parking);

  Unit copyWith({
    String? description,
    UnitType? type,
    int? sizeSqm,
    Santim? defaultRent,
    bool? chargesVat,
  }) =>
      Unit(
        id: id,
        floor: floor,
        label: label,
        type: type ?? this.type,
        description: description ?? this.description,
        sizeSqm: sizeSqm ?? this.sizeSqm,
        defaultRent: defaultRent ?? this.defaultRent,
        chargesVat: chargesVat ?? this.chargesVat,
      );

  Map<String, Object?> toMap() => {
        'floor': floor,
        'label': label,
        'type': type.name,
        // Derived, but written so the security rules and older readers can
        // still see it without knowing the type list.
        'use': use.name,
        'description': description,
        'sizeSqm': sizeSqm,
        'defaultRent': defaultRent,
        'chargesVat': chargesVat,
      };

  factory Unit.fromMap(String id, Map<String, Object?> m) {
    // Documents written before unit types existed only carry `use`; read the
    // nearest type so they still load.
    final use = readEnum(UnitUse.values, m['use'], UnitUse.residential);
    final type = m['type'] == null
        ? (use == UnitUse.commercial ? UnitType.office : UnitType.apartment)
        : readEnum(UnitType.values, m['type'], UnitType.apartment);
    return Unit(
      id: id,
      floor: readInt(m['floor']),
      label: readString(m['label'], id),
      type: type,
      description: readString(m['description']),
      sizeSqm: readInt(m['sizeSqm']),
      defaultRent: readInt(m['defaultRent']),
      chargesVat: m['chargesVat'] is bool ? m['chargesVat'] as bool : null,
    );
  }
}
