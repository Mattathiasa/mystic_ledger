import '../domain/tax_rules.dart';
import 'firestore_codec.dart';
import 'money.dart';

/// Who legally owns the building. This decides which rental income tax rule
/// applies, so it is a stored setting — never assumed in code.
enum OwnershipType { unset, company, individuals }

class CoOwner {
  final String name;

  /// Share of the building, in basis points (50% = 5000). All co-owners must
  /// add up to 10000.
  final BasisPoints shareBps;

  const CoOwner({required this.name, required this.shareBps});

  Map<String, Object?> toMap() => {'name': name, 'shareBps': shareBps};

  factory CoOwner.fromMap(Map<String, Object?> m) =>
      CoOwner(name: readString(m['name']), shareBps: readInt(m['shareBps']));
}

class Building {
  final String id;
  final String name;
  final String city;
  final int floorCount;
  final OwnershipType ownership;
  final List<CoOwner> coOwners;

  /// Whether the owner is VAT-registered. VAT is charged only when this is
  /// true AND the unit is commercial.
  final bool vatRegistered;

  /// Expenses at or above this amount stay "pending" until an owner approves.
  final Santim approvalThreshold;
  final String createdBy;

  /// Last day of the latest closed month, or null. Nothing dated on or before
  /// it can be added or changed (the rules enforce it), so reported figures
  /// stay put.
  final DateTime? closedThrough;

  /// Rates the owner set in Admin; null means the built-in
  /// [TaxRules.ethiopia2025].
  final TaxRules? taxRules;

  TaxRules get effectiveTaxRules => taxRules ?? TaxRules.ethiopia2025;

  bool isClosed(DateTime day) {
    final c = closedThrough;
    return c != null && !dateOnly(day).isAfter(dateOnly(c));
  }

  const Building({
    required this.id,
    required this.name,
    required this.city,
    required this.floorCount,
    required this.ownership,
    required this.coOwners,
    required this.vatRegistered,
    required this.approvalThreshold,
    required this.createdBy,
    this.closedThrough,
    this.taxRules,
  });

  bool get coOwnerSharesValid =>
      coOwners.fold<int>(0, (s, o) => s + o.shareBps) == 10000;

  Building copyWith({
    String? name,
    String? city,
    OwnershipType? ownership,
    List<CoOwner>? coOwners,
    bool? vatRegistered,
    Santim? approvalThreshold,
    DateTime? closedThrough,
    bool reopenAll = false,
    TaxRules? taxRules,
    bool defaultTaxRules = false,
  }) =>
      Building(
        id: id,
        name: name ?? this.name,
        city: city ?? this.city,
        floorCount: floorCount,
        ownership: ownership ?? this.ownership,
        coOwners: coOwners ?? this.coOwners,
        vatRegistered: vatRegistered ?? this.vatRegistered,
        approvalThreshold: approvalThreshold ?? this.approvalThreshold,
        taxRules: defaultTaxRules ? null : (taxRules ?? this.taxRules),
        createdBy: createdBy,
        closedThrough: reopenAll ? null : (closedThrough ?? this.closedThrough),
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'city': city,
        'floorCount': floorCount,
        'ownership': ownership.name,
        'coOwners': coOwners.map((o) => o.toMap()).toList(),
        'vatRegistered': vatRegistered,
        'approvalThreshold': approvalThreshold,
        'createdBy': createdBy,
        'closedThrough': closedThrough,
        'taxRules': taxRules?.toMap(),
      };

  factory Building.fromMap(String id, Map<String, Object?> m) => Building(
        id: id,
        name: readString(m['name']),
        city: readString(m['city']),
        floorCount: readInt(m['floorCount']),
        ownership: readEnum(OwnershipType.values, m['ownership'], OwnershipType.unset),
        coOwners: ((m['coOwners'] as List?) ?? const [])
            .map((e) => CoOwner.fromMap(Map<String, Object?>.from(e as Map)))
            .toList(),
        vatRegistered: m['vatRegistered'] == true,
        approvalThreshold: readInt(m['approvalThreshold']),
        createdBy: readString(m['createdBy']),
        closedThrough: readDateOrNull(m['closedThrough']),
        taxRules: m['taxRules'] is Map ? TaxRules.fromMap(Map<String, Object?>.from(m['taxRules'] as Map)) : null,
      );
}
