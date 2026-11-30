import '../models/building.dart';
import '../models/firestore_codec.dart';
import '../models/money.dart';
import 'ethiopian_calendar.dart';

/// One slice of a progressive schedule. [upTo] is inclusive, in santim;
/// null means "and above".
class Bracket {
  final Santim? upTo;
  final BasisPoints rate;
  const Bracket(this.upTo, this.rate);
}

/// Tax parameters, kept as data so a law change is a new [TaxRules] value,
/// not a code hunt.
///
/// IMPORTANT: these are the app's reading of the law. The building's
/// accountant must confirm them (and which expenses are deductible) before
/// figures are filed.
class TaxRules {
  final String label;
  final List<Bracket> individualRentalBrackets;
  final BasisPoints companyRentalRate;
  final BasisPoints vatRate;

  /// First day of the fiscal year in the Gregorian calendar, for reference.
  /// [fiscalYearStart] computes Hamle 1 exactly instead.
  final int fiscalYearStartMonth;
  final int fiscalYearStartDay;

  const TaxRules({
    required this.label,
    required this.individualRentalBrackets,
    required this.companyRentalRate,
    required this.vatRate,
    required this.fiscalYearStartMonth,
    required this.fiscalYearStartDay,
  });

  /// Income Tax (Amendment) Proclamation No. 1395/2025 (rental income) and
  /// VAT Proclamation No. 1341/2024 (15% standard rate).
  static const ethiopia2025 = TaxRules(
    label: 'Proc. 1395/2025 · VAT Proc. 1341/2024',
    individualRentalBrackets: [
      Bracket(2400000, 0), //        0 – 24,000 birr
      Bracket(4800000, 1500), // 24,001 – 48,000
      Bracket(8400000, 2000), // 48,001 – 84,000
      Bracket(12000000, 2500), // 84,001 – 120,000
      Bracket(16800000, 3000), // 120,001 – 168,000
      Bracket(null, 3500), //       over 168,000
    ],
    companyRentalRate: 3000,
    vatRate: 1500,
    fiscalYearStartMonth: 7,
    fiscalYearStartDay: 8,
  );

  // ── Stored per building, so the owner can update rates when the law
  //    changes (Admin → Tax rates) without a new app release. ─────────────

  Map<String, Object?> toMap() => {
        'label': label,
        'companyRentalRate': companyRentalRate,
        'vatRate': vatRate,
        'brackets': [
          for (final b in individualRentalBrackets) {'upTo': b.upTo, 'rate': b.rate},
        ],
      };

  static TaxRules fromMap(Map<String, Object?> m) => TaxRules(
        label: readString(m['label'], 'Custom rates'),
        companyRentalRate: readInt(m['companyRentalRate'], ethiopia2025.companyRentalRate),
        vatRate: readInt(m['vatRate'], ethiopia2025.vatRate),
        individualRentalBrackets: [
          for (final b in (m['brackets'] as List?) ?? const [])
            Bracket(
              (b as Map)['upTo'] == null ? null : readInt(b['upTo']),
              readInt(b['rate']),
            ),
        ],
        fiscalYearStartMonth: 7,
        fiscalYearStartDay: 8,
      );

  TaxRules copyWith({
    String? label,
    BasisPoints? companyRentalRate,
    BasisPoints? vatRate,
    List<Bracket>? individualRentalBrackets,
  }) =>
      TaxRules(
        label: label ?? this.label,
        companyRentalRate: companyRentalRate ?? this.companyRentalRate,
        vatRate: vatRate ?? this.vatRate,
        individualRentalBrackets: individualRentalBrackets ?? this.individualRentalBrackets,
        fiscalYearStartMonth: fiscalYearStartMonth,
        fiscalYearStartDay: fiscalYearStartDay,
      );

  /// Why these rates can't be used, or null when they are coherent.
  String? get problem {
    bool rateOk(int r) => r >= 0 && r <= 10000;
    if (!rateOk(companyRentalRate)) return 'The company rate must be between 0% and 100%.';
    if (!rateOk(vatRate)) return 'The VAT rate must be between 0% and 100%.';
    final b = individualRentalBrackets;
    if (b.isEmpty) return 'Add at least one bracket.';
    if (b.last.upTo != null) return 'The last bracket must be open-ended ("and above").';
    var prev = 0;
    for (var i = 0; i < b.length; i++) {
      if (!rateOk(b[i].rate)) return 'Bracket ${i + 1}: the rate must be between 0% and 100%.';
      final up = b[i].upTo;
      if (i < b.length - 1) {
        if (up == null) return 'Only the last bracket can be open-ended.';
        if (up <= prev) return 'Bracket ${i + 1} must end above ${Money.format(prev)}.';
        prev = up;
      }
    }
    return null;
  }

  /// Same numbers as [other] (the label is ignored).
  bool sameRatesAs(TaxRules other) {
    if (companyRentalRate != other.companyRentalRate || vatRate != other.vatRate) return false;
    final a = individualRentalBrackets, b = other.individualRentalBrackets;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].upTo != b[i].upTo || a[i].rate != b[i].rate) return false;
    }
    return true;
  }

  /// Progressive tax on one person's annual taxable rental income.
  Santim individualRentalTax(Santim annualTaxable) {
    if (annualTaxable <= 0) return 0;
    var tax = 0;
    var lower = 0;
    for (final b in individualRentalBrackets) {
      final upper = b.upTo;
      final top = (upper == null || annualTaxable < upper) ? annualTaxable : upper;
      if (top > lower) tax += Money.percentOf(top - lower, b.rate);
      if (upper == null || annualTaxable <= upper) break;
      lower = upper;
    }
    return tax;
  }

  Santim companyRentalTax(Santim annualTaxable) =>
      annualTaxable <= 0 ? 0 : Money.percentOf(annualTaxable, companyRentalRate);

  /// Start of the fiscal year that contains [day]: Hamle 1 in the Ethiopian
  /// calendar, computed exactly (it is 8 July in recent years). The
  /// month/day fields above are kept for display and older callers.
  DateTime fiscalYearStart(DateTime day) => ethiopianFiscalYearStart(day);
}

class OwnerTax {
  final String name;
  final BasisPoints shareBps;
  final Santim taxableShare;
  final Santim tax;
  const OwnerTax(this.name, this.shareBps, this.taxableShare, this.tax);
}

class RentalTaxEstimate {
  final OwnershipType ownership;
  final Santim income;
  final Santim deductibleExpenses;
  final List<OwnerTax> perOwner;
  final Santim total;

  const RentalTaxEstimate({
    required this.ownership,
    required this.income,
    required this.deductibleExpenses,
    required this.perOwner,
    required this.total,
  });

  Santim get taxable {
    final t = income - deductibleExpenses;
    return t < 0 ? 0 : t;
  }
}

/// Estimates rental income tax for the building's current ownership setting.
///
/// Returns null while the ownership type is unset or co-owner shares do not
/// add up to 100% — the screen then asks the owner to fix the setting rather
/// than showing a number built on a guess.
RentalTaxEstimate? estimateRentalTax({
  required Building building,
  required Santim income,
  required Santim deductibleExpenses,
  TaxRules rules = TaxRules.ethiopia2025,
}) {
  final taxable = (income - deductibleExpenses) < 0 ? 0 : income - deductibleExpenses;
  switch (building.ownership) {
    case OwnershipType.unset:
      return null;
    case OwnershipType.company:
      final tax = rules.companyRentalTax(taxable);
      return RentalTaxEstimate(
        ownership: OwnershipType.company,
        income: income,
        deductibleExpenses: deductibleExpenses,
        perOwner: [OwnerTax(building.name, 10000, taxable, tax)],
        total: tax,
      );
    case OwnershipType.individuals:
      if (building.coOwners.isEmpty || !building.coOwnerSharesValid) return null;
      final owners = <OwnerTax>[];
      var allocated = 0;
      for (var i = 0; i < building.coOwners.length; i++) {
        final o = building.coOwners[i];
        // The last owner takes the rounding remainder so shares sum exactly.
        final share = i == building.coOwners.length - 1
            ? taxable - allocated
            : Money.percentOf(taxable, o.shareBps);
        allocated += share;
        owners.add(OwnerTax(o.name, o.shareBps, share, rules.individualRentalTax(share)));
      }
      return RentalTaxEstimate(
        ownership: OwnershipType.individuals,
        income: income,
        deductibleExpenses: deductibleExpenses,
        perOwner: owners,
        total: owners.fold<int>(0, (s, o) => s + o.tax),
      );
  }
}
