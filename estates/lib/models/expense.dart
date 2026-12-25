import 'approval.dart';
import 'firestore_codec.dart';
import 'money.dart';

enum ExpenseCategory { salaries, utilities, fuel, repairs, elevator, cleaning, insurance, propertyTax, other }

extension ExpenseCategoryLabel on ExpenseCategory {
  String get label => switch (this) {
        ExpenseCategory.salaries => 'Salaries',
        ExpenseCategory.utilities => 'Electricity & water',
        ExpenseCategory.fuel => 'Generator fuel',
        ExpenseCategory.repairs => 'Repairs',
        ExpenseCategory.elevator => 'Elevator service',
        ExpenseCategory.cleaning => 'Cleaning',
        ExpenseCategory.insurance => 'Insurance',
        ExpenseCategory.propertyTax => 'Property tax',
        ExpenseCategory.other => 'Other',
      };

  /// Two-letter tag used on the expense tiles.
  String get tag => switch (this) {
        ExpenseCategory.salaries => 'SA',
        ExpenseCategory.utilities => 'UT',
        ExpenseCategory.fuel => 'FU',
        ExpenseCategory.repairs => 'RP',
        ExpenseCategory.elevator => 'EL',
        ExpenseCategory.cleaning => 'CL',
        ExpenseCategory.insurance => 'IN',
        ExpenseCategory.propertyTax => 'PT',
        ExpenseCategory.other => 'OT',
      };
}

/// Whether a supplier sold the building goods or services — the two have
/// different withholding thresholds. Salaries are neither: payroll has its
/// own tax, not supplier withholding — and nor is a tax paid to the
/// government, which nobody withholds tax from.
enum SupplyKind { goods, services, payroll, government }

extension ExpenseCategorySupply on ExpenseCategory {
  SupplyKind get supply => switch (this) {
        ExpenseCategory.salaries => SupplyKind.payroll,
        ExpenseCategory.propertyTax => SupplyKind.government,
        ExpenseCategory.fuel => SupplyKind.goods,
        // "Other" is taken as a service, which withholds at the lower
        // threshold. It is the cautious reading, and the figure is editable
        // when the accountant says a particular bill is goods.
        ExpenseCategory.utilities ||
        ExpenseCategory.repairs ||
        ExpenseCategory.elevator ||
        ExpenseCategory.cleaning ||
        ExpenseCategory.insurance ||
        ExpenseCategory.other =>
          SupplyKind.services,
      };
}

enum ExpenseStatus { pending, approved, rejected }

class Expense {
  final String id;
  final String title;
  final ExpenseCategory category;

  /// What was paid, VAT included.
  final Santim amount;

  /// VAT contained in [amount] when a VAT invoice was received (input VAT);
  /// 0 otherwise.
  final Santim inputVat;
  final int? floor;

  /// Which of the building's accounts paid for this. Replaces the old
  /// free-text "Bank account" / "Cash box" label.
  final String accountId;
  final DateTime spentOn;
  final ExpenseStatus status;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final String? decidedBy;
  final String? decidedByName;
  final DateTime? decidedAt;

  /// Tax withheld from the supplier and owed to the revenue office.
  ///
  /// [amount] is what the supplier invoiced; this much of it never leaves the
  /// building's account — see [cashPaid]. The expense, and the VAT inside it,
  /// are still the full amount.
  final Santim withheldSantim;

  /// The number on the withholding receipt given to the supplier. Required
  /// whenever [withheldSantim] is more than zero: the supplier needs it to
  /// claim the credit.
  final String withholdingReceiptNo;

  /// Owners who have approved, keyed by uid so one person cannot count twice.
  ///
  /// A spend above the building's threshold stays `pending` until two
  /// different owners are in here. Below it, the expense is approved on
  /// creation and this stays empty.
  final Map<String, Approval> approvals;

  const Expense({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    this.inputVat = 0,
    this.floor,
    required this.accountId,
    required this.spentOn,
    required this.status,
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.decidedBy,
    this.decidedByName,
    this.decidedAt,
    this.approvals = const {},
    this.withheldSantim = 0,
    this.withholdingReceiptNo = '',
  });

  /// Cost to the building excluding recoverable VAT.
  Santim get netOfVat => amount - inputVat;

  /// What actually left the account: the invoice less anything withheld.
  Santim get cashPaid => amount - withheldSantim;

  bool get counts => status == ExpenseStatus.approved;

  /// Records one owner's approval. The status only flips once enough
  /// different owners are in [approvals] — see [approvalsRequired].
  Expense approvedBy({
    required String uid,
    required String name,
    required DateTime at,
    required Santim threshold,
    int requiredApprovers = 2,
  }) {
    final next = {...approvals, uid: Approval(name: name, at: at)};
    final enough = next.length >= approvalsRequired(amount, threshold, requiredApprovers: requiredApprovers);
    return _copy(
      status: enough ? ExpenseStatus.approved : ExpenseStatus.pending,
      approvals: next,
      // Who completed it, for the row that says "approved by".
      decidedBy: enough ? uid : null,
      decidedByName: enough ? name : null,
      decidedAt: enough ? at : null,
    );
  }

  /// One owner refusing is enough to stop a spend.
  ///
  /// Deliberately not symmetrical with approval: spending the building's money
  /// needs agreement, declining to spend it does not. Requiring two to refuse
  /// would let a single owner push a payment through by simply never being
  /// outvoted.
  Expense rejectedBy({required String uid, required String name, required DateTime at}) => _copy(
        status: ExpenseStatus.rejected,
        approvals: approvals,
        decidedBy: uid,
        decidedByName: name,
        decidedAt: at,
      );

  Expense _copy({
    required ExpenseStatus status,
    required Map<String, Approval> approvals,
    String? decidedBy,
    String? decidedByName,
    DateTime? decidedAt,
  }) =>
      Expense(
        id: id,
        title: title,
        category: category,
        amount: amount,
        inputVat: inputVat,
        floor: floor,
        accountId: accountId,
        spentOn: spentOn,
        status: status,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        approvals: approvals,
        withheldSantim: withheldSantim,
        withholdingReceiptNo: withholdingReceiptNo,
        decidedBy: decidedBy,
        decidedByName: decidedByName,
        decidedAt: decidedAt,
      );

  Map<String, Object?> toMap() => {
        'title': title,
        'category': category.name,
        'amount': amount,
        'inputVat': inputVat,
        'floor': floor,
        'accountId': accountId,
        'spentOn': spentOn,
        'status': status.name,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt,
        'approvals': writeApprovals(approvals),
        'withheldSantim': withheldSantim,
        'withholdingReceiptNo': withholdingReceiptNo,
        'decidedBy': decidedBy,
        'decidedByName': decidedByName,
        'decidedAt': decidedAt,
      };

  factory Expense.fromMap(String id, Map<String, Object?> m) => Expense(
        id: id,
        title: readString(m['title']),
        category: readEnum(ExpenseCategory.values, m['category'], ExpenseCategory.other),
        amount: readInt(m['amount']),
        inputVat: readInt(m['inputVat']),
        floor: m['floor'] == null ? null : readInt(m['floor']),
        accountId: readString(m['accountId']),
        spentOn: readDate(m['spentOn']),
        status: readEnum(ExpenseStatus.values, m['status'], ExpenseStatus.pending),
        createdBy: readString(m['createdBy']),
        createdByName: readString(m['createdByName']),
        createdAt: readDate(m['createdAt']),
        approvals: readApprovals(m['approvals']),
        withheldSantim: readInt(m['withheldSantim']),
        withholdingReceiptNo: readString(m['withholdingReceiptNo']),
        decidedBy: m['decidedBy'] as String?,
        decidedByName: m['decidedByName'] as String?,
        decidedAt: readDateOrNull(m['decidedAt']),
      );
}
