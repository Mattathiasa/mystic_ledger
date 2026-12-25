import '../models/building.dart';
import '../models/expense.dart';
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

  /// Monthly employment income tax, for staff on the payroll. A different
  /// schedule from [individualRentalBrackets], which is annual rental income
  /// for a co-owner — do not mix them up.
  final List<Bracket> employmentBrackets;

  /// Profit tax on a company's taxable rental income. The design's section 7
  /// calls this "Profit tax"; it is the same number.
  final BasisPoints companyRentalRate;
  final BasisPoints vatRate;

  // ── Withholding ─────────────────────────────────────────────────────────
  // Withheld at source and paid to the tax office on the supplier's behalf,
  // but only once the contract passes a threshold.

  final BasisPoints withholdingRate;
  final Santim withholdingGoodsOver;
  final Santim withholdingServicesOver;

  // ── Company taxes ───────────────────────────────────────────────────────

  /// Minimum tax on turnover, used when it comes out above the profit tax.
  final BasisPoints minTurnoverTaxRate;

  /// Each quarterly advance, as a share of last year's profit tax.
  final BasisPoints quarterlyAdvanceRate;

  /// Last year's profit tax, which the advances are a share of. Entered by
  /// the owner from the filed return — the app cannot know it.
  final Santim lastYearProfitTax;

  // ── Payroll ─────────────────────────────────────────────────────────────

  final BasisPoints pensionEmployeeRate;
  final BasisPoints pensionEmployerRate;

  // ── Leases ──────────────────────────────────────────────────────────────

  /// How many days before a lease ends the first alert appears on screen.
  final int leaseAlertDays;

  /// How many days before a lease ends the phone notifies somebody.
  ///
  /// Separate from [leaseAlertDays] on purpose: a building that wants a long
  /// list on screen does not usually want its phone to say so that early.
  final int leaseNotifyDays;

  /// How many days before a deadline — a filing date, a yearly tax — the
  /// phone warns and the row turns red.
  final int deadlineNotifyDays;

  /// The hour of the day reminders arrive, 0–23. Morning, so there is a
  /// working day left to do something about it.
  final int alertHour;

  /// First day of the fiscal year in the Gregorian calendar, for reference.
  /// [fiscalYearStart] computes Hamle 1 exactly instead.
  final int fiscalYearStartMonth;
  final int fiscalYearStartDay;

  const TaxRules({
    required this.label,
    required this.individualRentalBrackets,
    this.employmentBrackets = defaultEmploymentBrackets,
    required this.companyRentalRate,
    required this.vatRate,
    required this.fiscalYearStartMonth,
    required this.fiscalYearStartDay,
    this.withholdingRate = 300,
    this.withholdingGoodsOver = 2000000, // 20,000 birr
    this.withholdingServicesOver = 1000000, // 10,000 birr
    this.minTurnoverTaxRate = 250,
    this.quarterlyAdvanceRate = 2500,
    this.lastYearProfitTax = 0,
    this.pensionEmployeeRate = 700,
    this.pensionEmployerRate = 1100,
    this.leaseAlertDays = 3,
    this.leaseNotifyDays = 3,
    this.deadlineNotifyDays = 3,
    this.alertHour = 8,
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

  /// Monthly employment income tax, as the app reads it.
  ///
  /// The accountant must confirm these — especially the bands above 7,000,
  /// which the Payroll screen says in as many words. Verified against the
  /// design's worked figures: 6,000 gross pays 700, 4,500 pays 400 and
  /// 25,000 pays 6,700.
  static const defaultEmploymentBrackets = [
    Bracket(200000, 0), //         0 – 2,000 birr
    Bracket(400000, 1500), //  2,001 – 4,000
    Bracket(700000, 2000), //  4,001 – 7,000
    Bracket(1000000, 2500), // 7,001 – 10,000
    Bracket(1400000, 3000), // 10,001 – 14,000
    Bracket(null, 3500), //       over 14,000
  ];

  // ── Stored per building, so the owner can update rates when the law
  //    changes (Admin → Tax rates) without a new app release. ─────────────

  Map<String, Object?> toMap() => {
        'label': label,
        'companyRentalRate': companyRentalRate,
        'vatRate': vatRate,
        'brackets': [
          for (final b in individualRentalBrackets) {'upTo': b.upTo, 'rate': b.rate},
        ],
        'employmentBrackets': [
          for (final b in employmentBrackets) {'upTo': b.upTo, 'rate': b.rate},
        ],
        'withholdingRate': withholdingRate,
        'withholdingGoodsOver': withholdingGoodsOver,
        'withholdingServicesOver': withholdingServicesOver,
        'minTurnoverTaxRate': minTurnoverTaxRate,
        'quarterlyAdvanceRate': quarterlyAdvanceRate,
        'lastYearProfitTax': lastYearProfitTax,
        'pensionEmployeeRate': pensionEmployeeRate,
        'pensionEmployerRate': pensionEmployerRate,
        'leaseAlertDays': leaseAlertDays,
        'leaseNotifyDays': leaseNotifyDays,
        'deadlineNotifyDays': deadlineNotifyDays,
        'alertHour': alertHour,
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
        // Absent on a map written before payroll existed: fall back to the
        // seeded schedule rather than to no tax at all.
        employmentBrackets: m['employmentBrackets'] == null
            ? defaultEmploymentBrackets
            : [
                for (final b in (m['employmentBrackets'] as List?) ?? const [])
                  Bracket(
                    (b as Map)['upTo'] == null ? null : readInt(b['upTo']),
                    readInt(b['rate']),
                  ),
              ],
        fiscalYearStartMonth: 7,
        fiscalYearStartDay: 8,
        withholdingRate: readInt(m['withholdingRate'], ethiopia2025.withholdingRate),
        withholdingGoodsOver: readInt(m['withholdingGoodsOver'], ethiopia2025.withholdingGoodsOver),
        withholdingServicesOver: readInt(m['withholdingServicesOver'], ethiopia2025.withholdingServicesOver),
        minTurnoverTaxRate: readInt(m['minTurnoverTaxRate'], ethiopia2025.minTurnoverTaxRate),
        quarterlyAdvanceRate: readInt(m['quarterlyAdvanceRate'], ethiopia2025.quarterlyAdvanceRate),
        lastYearProfitTax: readInt(m['lastYearProfitTax'], ethiopia2025.lastYearProfitTax),
        pensionEmployeeRate: readInt(m['pensionEmployeeRate'], ethiopia2025.pensionEmployeeRate),
        pensionEmployerRate: readInt(m['pensionEmployerRate'], ethiopia2025.pensionEmployerRate),
        leaseAlertDays: readInt(m['leaseAlertDays'], ethiopia2025.leaseAlertDays),
        leaseNotifyDays: readInt(m['leaseNotifyDays'], ethiopia2025.leaseNotifyDays),
        deadlineNotifyDays: readInt(m['deadlineNotifyDays'], ethiopia2025.deadlineNotifyDays),
        alertHour: readInt(m['alertHour'], ethiopia2025.alertHour),
      );

  TaxRules copyWith({
    String? label,
    BasisPoints? companyRentalRate,
    BasisPoints? vatRate,
    List<Bracket>? individualRentalBrackets,
    List<Bracket>? employmentBrackets,
    BasisPoints? withholdingRate,
    Santim? withholdingGoodsOver,
    Santim? withholdingServicesOver,
    BasisPoints? minTurnoverTaxRate,
    BasisPoints? quarterlyAdvanceRate,
    Santim? lastYearProfitTax,
    BasisPoints? pensionEmployeeRate,
    BasisPoints? pensionEmployerRate,
    int? leaseAlertDays,
    int? leaseNotifyDays,
    int? deadlineNotifyDays,
    int? alertHour,
  }) =>
      TaxRules(
        label: label ?? this.label,
        companyRentalRate: companyRentalRate ?? this.companyRentalRate,
        vatRate: vatRate ?? this.vatRate,
        individualRentalBrackets: individualRentalBrackets ?? this.individualRentalBrackets,
        employmentBrackets: employmentBrackets ?? this.employmentBrackets,
        fiscalYearStartMonth: fiscalYearStartMonth,
        fiscalYearStartDay: fiscalYearStartDay,
        withholdingRate: withholdingRate ?? this.withholdingRate,
        withholdingGoodsOver: withholdingGoodsOver ?? this.withholdingGoodsOver,
        withholdingServicesOver: withholdingServicesOver ?? this.withholdingServicesOver,
        minTurnoverTaxRate: minTurnoverTaxRate ?? this.minTurnoverTaxRate,
        quarterlyAdvanceRate: quarterlyAdvanceRate ?? this.quarterlyAdvanceRate,
        lastYearProfitTax: lastYearProfitTax ?? this.lastYearProfitTax,
        pensionEmployeeRate: pensionEmployeeRate ?? this.pensionEmployeeRate,
        pensionEmployerRate: pensionEmployerRate ?? this.pensionEmployerRate,
        leaseAlertDays: leaseAlertDays ?? this.leaseAlertDays,
        leaseNotifyDays: leaseNotifyDays ?? this.leaseNotifyDays,
        deadlineNotifyDays: deadlineNotifyDays ?? this.deadlineNotifyDays,
        alertHour: alertHour ?? this.alertHour,
      );

  /// Why these rates can't be used, or null when they are coherent.
  String? get problem {
    bool rateOk(int r) => r >= 0 && r <= 10000;
    if (!rateOk(companyRentalRate)) return 'The company rate must be between 0% and 100%.';
    if (!rateOk(vatRate)) return 'The VAT rate must be between 0% and 100%.';
    if (!rateOk(withholdingRate)) return 'The withholding rate must be between 0% and 100%.';
    if (!rateOk(minTurnoverTaxRate)) return 'The minimum turnover tax must be between 0% and 100%.';
    if (!rateOk(quarterlyAdvanceRate)) return 'The quarterly advance must be between 0% and 100%.';
    if (!rateOk(pensionEmployeeRate)) return "The staff pension rate must be between 0% and 100%.";
    if (!rateOk(pensionEmployerRate)) return "The employer pension rate must be between 0% and 100%.";
    if (withholdingGoodsOver < 0) return 'The goods threshold cannot be negative.';
    if (withholdingServicesOver < 0) return 'The services threshold cannot be negative.';
    if (lastYearProfitTax < 0) return "Last year's profit tax cannot be negative.";
    if (leaseAlertDays < 1 || leaseAlertDays > 365) {
      return 'Rent alerts must start between 1 and 365 days before the end.';
    }
    if (leaseNotifyDays < 1 || leaseNotifyDays > 365) {
      return 'A rent reminder must arrive between 1 and 365 days before the end.';
    }
    if (leaseNotifyDays > leaseAlertDays) {
      return 'A rent reminder cannot arrive before the alert it is reminding '
          'about — set it to $leaseAlertDays days or fewer.';
    }
    if (deadlineNotifyDays < 1 || deadlineNotifyDays > 365) {
      return 'A deadline alert must arrive between 1 and 365 days before the date.';
    }
    if (alertHour < 0 || alertHour > 23) {
      return 'Reminders arrive at an hour between 0 and 23.';
    }
    final eb = employmentBrackets;
    if (eb.isEmpty) return 'Add at least one employment bracket.';
    if (eb.last.upTo != null) {
      return 'The last employment bracket must be open-ended ("and above").';
    }
    var ePrev = 0;
    for (var i = 0; i < eb.length; i++) {
      if (!rateOk(eb[i].rate)) {
        return 'Employment bracket ${i + 1}: the rate must be between 0% and 100%.';
      }
      final up = eb[i].upTo;
      if (i < eb.length - 1) {
        if (up == null) return 'Only the last employment bracket can be open-ended.';
        if (up <= ePrev) {
          return 'Employment bracket ${i + 1} must end above ${Money.format(ePrev)}.';
        }
        ePrev = up;
      }
    }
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
    if (withholdingRate != other.withholdingRate ||
        withholdingGoodsOver != other.withholdingGoodsOver ||
        withholdingServicesOver != other.withholdingServicesOver ||
        minTurnoverTaxRate != other.minTurnoverTaxRate ||
        quarterlyAdvanceRate != other.quarterlyAdvanceRate ||
        lastYearProfitTax != other.lastYearProfitTax ||
        pensionEmployeeRate != other.pensionEmployeeRate ||
        pensionEmployerRate != other.pensionEmployerRate ||
        leaseAlertDays != other.leaseAlertDays) {
      return false;
    }
    final a = individualRentalBrackets, b = other.individualRentalBrackets;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].upTo != b[i].upTo || a[i].rate != b[i].rate) return false;
    }
    return true;
  }

  /// Walks a progressive schedule: each band taxed at its own rate.
  static Santim progressive(List<Bracket> brackets, Santim amount) {
    if (amount <= 0) return 0;
    var tax = 0;
    var lower = 0;
    for (final b in brackets) {
      final upper = b.upTo;
      final top = (upper == null || amount < upper) ? amount : upper;
      if (top > lower) tax += Money.percentOf(top - lower, b.rate);
      if (upper == null || amount <= upper) break;
      lower = upper;
    }
    return tax;
  }

  /// Progressive tax on one person's annual taxable rental income.
  Santim individualRentalTax(Santim annualTaxable) =>
      progressive(individualRentalBrackets, annualTaxable);

  /// Monthly employment income tax on one person's gross pay.
  Santim employmentTax(Santim monthlyGross) => progressive(employmentBrackets, monthlyGross);

  Santim companyRentalTax(Santim annualTaxable) =>
      annualTaxable <= 0 ? 0 : Money.percentOf(annualTaxable, companyRentalRate);

  /// Start of the fiscal year that contains [day]: Hamle 1 in the Ethiopian
  /// calendar, computed exactly (it is 8 July in recent years). The
  /// month/day fields above are kept for display and older callers.
  DateTime fiscalYearStart(DateTime day) => ethiopianFiscalYearStart(day);
}

/// Tax to withhold from a supplier's bill, or zero when none applies.
///
/// Withholding starts once a bill passes its threshold: a higher one for
/// goods than for services, both set in [TaxRules]. Salaries are excluded —
/// payroll has employment income tax instead, which is a different thing
/// entirely.
///
/// IMPORTANT: the law sets the threshold **per contract**, and the ledger
/// only knows about individual bills. A single contract split across several
/// invoices, each under the threshold, will not be caught here — the
/// accountant has to spot that. This computes the common case and leaves the
/// figure editable.
Santim supplierWithholdingOn({
  required Santim amount,
  required SupplyKind supply,
  required TaxRules rules,
}) {
  if (amount <= 0) return 0;
  final over = switch (supply) {
    SupplyKind.payroll || SupplyKind.government => null,
    SupplyKind.goods => rules.withholdingGoodsOver,
    SupplyKind.services => rules.withholdingServicesOver,
  };
  if (over == null || amount <= over) return 0;
  return Money.percentOf(amount, rules.withholdingRate);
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
