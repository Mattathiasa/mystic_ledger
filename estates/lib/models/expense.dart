import 'firestore_codec.dart';
import 'money.dart';

enum ExpenseCategory { salaries, utilities, fuel, repairs, elevator, cleaning, insurance, other }

extension ExpenseCategoryLabel on ExpenseCategory {
  String get label => switch (this) {
        ExpenseCategory.salaries => 'Salaries',
        ExpenseCategory.utilities => 'Electricity & water',
        ExpenseCategory.fuel => 'Generator fuel',
        ExpenseCategory.repairs => 'Repairs',
        ExpenseCategory.elevator => 'Elevator service',
        ExpenseCategory.cleaning => 'Cleaning',
        ExpenseCategory.insurance => 'Insurance',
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
        ExpenseCategory.other => 'OT',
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
  });

  /// Cost to the building excluding recoverable VAT.
  Santim get netOfVat => amount - inputVat;

  bool get counts => status == ExpenseStatus.approved;

  Expense decided({required bool approve, required String uid, required String name, required DateTime at}) =>
      Expense(
        id: id,
        title: title,
        category: category,
        amount: amount,
        inputVat: inputVat,
        floor: floor,
        accountId: accountId,
        spentOn: spentOn,
        status: approve ? ExpenseStatus.approved : ExpenseStatus.rejected,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        decidedBy: uid,
        decidedByName: name,
        decidedAt: at,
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
        decidedBy: m['decidedBy'] as String?,
        decidedByName: m['decidedByName'] as String?,
        decidedAt: readDateOrNull(m['decidedAt']),
      );
}
