import 'firestore_codec.dart';

enum UnitUse { commercial, residential }

class Unit {
  final String id;
  final int floor;

  /// Human label shown everywhere, e.g. "3-02".
  final String label;
  final UnitUse use;
  final String description;

  /// Commercial units charge VAT by default; set false for a commercial unit
  /// your accountant says is exempt.
  final bool chargesVat;

  const Unit({
    required this.id,
    required this.floor,
    required this.label,
    required this.use,
    this.description = '',
    bool? chargesVat,
  }) : chargesVat = chargesVat ?? (use == UnitUse.commercial);

  Unit copyWith({String? description, UnitUse? use, bool? chargesVat}) => Unit(
        id: id,
        floor: floor,
        label: label,
        use: use ?? this.use,
        description: description ?? this.description,
        chargesVat: chargesVat ?? this.chargesVat,
      );

  Map<String, Object?> toMap() => {
        'floor': floor,
        'label': label,
        'use': use.name,
        'description': description,
        'chargesVat': chargesVat,
      };

  factory Unit.fromMap(String id, Map<String, Object?> m) {
    final use = readEnum(UnitUse.values, m['use'], UnitUse.residential);
    return Unit(
      id: id,
      floor: readInt(m['floor']),
      label: readString(m['label']),
      use: use,
      description: readString(m['description']),
      chargesVat: m['chargesVat'] is bool ? m['chargesVat'] as bool : null,
    );
  }
}
