import '../domain/tax_rules.dart';
import 'firestore_codec.dart';
import 'money.dart';

/// Who legally owns the building. This decides which rental income tax rule
/// applies, so it is a stored setting — never assumed in code.
enum OwnershipType { unset, company, individuals }

/// One shareholder's slice of the building, pointing at the member who holds
/// it. Names are never copied in here — they are read from `members/{uid}`,
/// so renaming a member renames them everywhere at once.
///
/// This is NOT the same idea as [CoOwner]. Shares split the profit between
/// the people who own the company and drive the "Five Shares" card;
/// [CoOwner] exists only for the `individuals` legal form, where each owner
/// is taxed personally on their slice of rental income. A company-owned
/// building uses [Building.shares] and leaves [Building.coOwners] empty.
class Share {
  final String uid;

  /// Basis points: 20% = 2000. Every share together must make 10000.
  final BasisPoints bps;

  const Share({required this.uid, required this.bps});

  Map<String, Object?> toMap() => {'uid': uid, 'bps': bps};

  factory Share.fromMap(Map<String, Object?> m) =>
      Share(uid: readString(m['uid']), bps: readInt(m['bps']));
}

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

  /// Taxpayer Identification Number, as printed on the company's licence.
  /// Goes on invoices and every filing, so it is stored, never typed twice.
  final String tin;

  /// VAT registration number. Empty until the owner registers for VAT;
  /// [vatRegistered] is what decides whether invoices carry VAT.
  final String vatNumber;

  /// The day the ledger starts counting. Bank balances, what tenants owed and
  /// the opening leases are all entered as they stood on this date, so nothing
  /// before it is the app's business.
  final DateTime? goLiveDate;

  final int floorCount;
  final OwnershipType ownership;

  /// Legal co-owners, used only when [ownership] is
  /// [OwnershipType.individuals] — see [CoOwner].
  final List<CoOwner> coOwners;

  /// How the profit is split between the people who own the building.
  /// Empty until an owner sets it; once any share is set they must total
  /// 10000 basis points, which `firestore.rules` enforces.
  final List<Share> shares;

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
    this.tin = '',
    this.vatNumber = '',
    this.goLiveDate,
    required this.floorCount,
    required this.ownership,
    required this.coOwners,
    this.shares = const [],
    required this.vatRegistered,
    required this.approvalThreshold,
    required this.createdBy,
    this.closedThrough,
    this.taxRules,
  });

  /// Whether somebody has actually named this building.
  ///
  /// A building created by the wizard always has a name; the sample one and
  /// anything half-set-up may still carry a `[placeholder]`, which is not a
  /// name and must not be shown as one.
  bool get isNamed => name.trim().isNotEmpty && !name.startsWith('[');

  bool get coOwnerSharesValid =>
      coOwners.fold<int>(0, (s, o) => s + o.shareBps) == 10000;

  Building copyWith({
    String? name,
    String? city,
    String? tin,
    String? vatNumber,
    DateTime? goLiveDate,
    OwnershipType? ownership,
    List<CoOwner>? coOwners,
    List<Share>? shares,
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
        tin: tin ?? this.tin,
        vatNumber: vatNumber ?? this.vatNumber,
        goLiveDate: goLiveDate ?? this.goLiveDate,
        floorCount: floorCount,
        ownership: ownership ?? this.ownership,
        coOwners: coOwners ?? this.coOwners,
        shares: shares ?? this.shares,
        vatRegistered: vatRegistered ?? this.vatRegistered,
        approvalThreshold: approvalThreshold ?? this.approvalThreshold,
        taxRules: defaultTaxRules ? null : (taxRules ?? this.taxRules),
        createdBy: createdBy,
        closedThrough: reopenAll ? null : (closedThrough ?? this.closedThrough),
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'city': city,
        'tin': tin,
        'vatNumber': vatNumber,
        'goLiveDate': goLiveDate,
        'floorCount': floorCount,
        'ownership': ownership.name,
        'coOwners': coOwners.map((o) => o.toMap()).toList(),
        'shares': shares.map((s) => s.toMap()).toList(),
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
        tin: readString(m['tin']),
        vatNumber: readString(m['vatNumber']),
        goLiveDate: readDateOrNull(m['goLiveDate']),
        floorCount: readInt(m['floorCount']),
        ownership: readEnum(OwnershipType.values, m['ownership'], OwnershipType.unset),
        coOwners: ((m['coOwners'] as List?) ?? const [])
            .map((e) => CoOwner.fromMap(Map<String, Object?>.from(e as Map)))
            .toList(),
        shares: ((m['shares'] as List?) ?? const [])
            .map((e) => Share.fromMap(Map<String, Object?>.from(e as Map)))
            .toList(),
        vatRegistered: m['vatRegistered'] == true,
        approvalThreshold: readInt(m['approvalThreshold']),
        createdBy: readString(m['createdBy']),
        closedThrough: readDateOrNull(m['closedThrough']),
        taxRules: m['taxRules'] is Map ? TaxRules.fromMap(Map<String, Object?>.from(m['taxRules'] as Map)) : null,
      );
}
