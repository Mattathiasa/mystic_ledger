import 'firestore_codec.dart';
import 'money.dart';

/// One person's pay for one month, worked out and then frozen.
///
/// The figures are stored rather than recalculated on every read: a sealed
/// pay run has to keep saying what was actually paid, even after somebody's
/// salary changes or the tax brackets are edited.
class PayLine {
  const PayLine({
    required this.staffId,
    required this.name,
    required this.role,
    required this.gross,
    required this.incomeTax,
    required this.employeePension,
    required this.employerPension,
  });

  final String staffId;

  /// Copied at the time, so the run still reads correctly after a rename.
  final String name;
  final String role;

  final Santim gross;
  final Santim incomeTax;

  /// The employee's share, deducted from [gross].
  final Santim employeePension;

  /// The building's share, paid on top of [gross].
  final Santim employerPension;

  /// What the person actually receives.
  Santim get takeHome => gross - incomeTax - employeePension;

  /// What this person costs the building: their gross plus the employer's
  /// pension contribution.
  Santim get cost => gross + employerPension;

  Map<String, Object?> toMap() => {
        'staffId': staffId,
        'name': name,
        'role': role,
        'gross': gross,
        'incomeTax': incomeTax,
        'employeePension': employeePension,
        'employerPension': employerPension,
      };

  factory PayLine.fromMap(Map<String, Object?> m) => PayLine(
        staffId: readString(m['staffId']),
        name: readString(m['name']),
        role: readString(m['role']),
        gross: readInt(m['gross']),
        incomeTax: readInt(m['incomeTax']),
        employeePension: readInt(m['employeePension']),
        employerPension: readInt(m['employerPension']),
      );
}

/// What has actually been handed over after a pay run is sealed: the staff
/// paid, the tax declared, the pension remitted. Each carries the receipt
/// number, because that is what proves it.
class PayOver {
  const PayOver({this.at, this.receiptNo = ''});

  final DateTime? at;
  final String receiptNo;

  bool get done => at != null;

  Map<String, Object?> toMap() => {'at': at, 'receiptNo': receiptNo};

  factory PayOver.fromMap(Object? raw) {
    if (raw is! Map) return const PayOver();
    final m = Map<String, Object?>.from(raw);
    return PayOver(at: readDateOrNull(m['at']), receiptNo: readString(m['receiptNo']));
  }
}

/// The three things handed over after a pay run: the staff, the tax office
/// and the pension agency.
enum PayOverKind { salaries, tax, pension }

extension PayOverKindLabel on PayOverKind {
  String get label => switch (this) {
        PayOverKind.salaries => 'Salaries to staff',
        PayOverKind.tax => 'Income tax to the tax office',
        PayOverKind.pension => 'Pension to the pension agency',
      };
}

/// One month's payroll, keyed `<yyyymm>` so a month cannot be run twice.
///
/// Write-once in substance: the lines and the totals never change once
/// sealed, because they are what was paid. Only the three "paid over" records
/// are added afterwards, as the money actually goes out.
class PayRun {
  const PayRun({
    required this.id,
    required this.year,
    required this.month,
    required this.lines,
    required this.sealedBy,
    required this.sealedByName,
    required this.sealedAt,
    this.salariesPaid = const PayOver(),
    this.taxPaid = const PayOver(),
    this.pensionPaid = const PayOver(),
  });

  final String id;
  final int year;
  final int month;
  final List<PayLine> lines;

  final String sealedBy;
  final String sealedByName;
  final DateTime sealedAt;

  final PayOver salariesPaid;
  final PayOver taxPaid;
  final PayOver pensionPaid;

  /// `202611` — one run per month, which is what stops a month being paid
  /// twice: the id already exists.
  static String idFor(int year, int month) => '$year${month.toString().padLeft(2, '0')}';

  Santim get gross => lines.fold<int>(0, (t, l) => t + l.gross);
  Santim get incomeTax => lines.fold<int>(0, (t, l) => t + l.incomeTax);
  Santim get employeePension => lines.fold<int>(0, (t, l) => t + l.employeePension);
  Santim get employerPension => lines.fold<int>(0, (t, l) => t + l.employerPension);

  /// What the staff take home together.
  Santim get takeHome => lines.fold<int>(0, (t, l) => t + l.takeHome);

  /// Both halves, which go to the pension agency as one payment.
  Santim get pensionTotal => employeePension + employerPension;

  /// Everything the month costs the building: take-home, income tax and both
  /// pension shares. Equals [gross] plus [employerPension].
  Santim get realCost => takeHome + incomeTax + pensionTotal;

  bool get allPaidOver => salariesPaid.done && taxPaid.done && pensionPaid.done;

  Map<String, Object?> toMap() => {
        'year': year,
        'month': month,
        'lines': [for (final l in lines) l.toMap()],
        'sealedBy': sealedBy,
        'sealedByName': sealedByName,
        'sealedAt': sealedAt,
        'salariesPaid': salariesPaid.toMap(),
        'taxPaid': taxPaid.toMap(),
        'pensionPaid': pensionPaid.toMap(),
      };

  factory PayRun.fromMap(String id, Map<String, Object?> m) => PayRun(
        id: id,
        year: readInt(m['year']),
        month: readInt(m['month']),
        lines: [
          for (final l in (m['lines'] as List?) ?? const [])
            PayLine.fromMap(Map<String, Object?>.from(l as Map)),
        ],
        sealedBy: readString(m['sealedBy']),
        sealedByName: readString(m['sealedByName']),
        sealedAt: readDate(m['sealedAt']),
        salariesPaid: PayOver.fromMap(m['salariesPaid']),
        taxPaid: PayOver.fromMap(m['taxPaid']),
        pensionPaid: PayOver.fromMap(m['pensionPaid']),
      );
}
