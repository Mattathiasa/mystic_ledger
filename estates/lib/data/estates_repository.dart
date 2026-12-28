import '../domain/tax_rules.dart';
import '../models/account.dart';
import '../models/audit_entry.dart';
import '../models/building.dart';
import '../models/building_policy.dart';
import '../models/deadline.dart';
import '../models/expense.dart';
import '../models/invite.dart';
import '../models/invoice.dart';
import '../models/lease.dart';
import '../models/member.dart';
import '../models/money.dart';
import '../models/pay_run.dart';
import '../models/opening_seal.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
import '../models/staff.dart';
import '../models/transfer.dart';
import '../models/unit.dart';

/// Everything the screens may read or write, for ONE building.
///
/// Two implementations: [FirestoreEstatesRepository] (real, shared between
/// stakeholders) and [DemoEstatesRepository] (in memory, seeded with sample
/// data so the UI runs before Firebase is configured).
///
/// Every write method records its audit entry itself. Screens never write
/// audit entries directly.
abstract class EstatesRepository {
  /// True for the in-memory sample building.
  bool get isDemo;

  String get currentUid;
  String get currentName;

  /// Which building this is. `'demo'` for the sample one, which is not a
  /// Firestore document and never will be — the push sender checks [isDemo]
  /// before it uses this.
  String get buildingId;

  Stream<Building?> watchBuilding();
  Stream<List<Member>> watchMembers();
  Stream<List<Unit>> watchUnits();
  Stream<List<Lease>> watchLeases();
  Stream<List<Invoice>> watchInvoices();
  Stream<List<Payment>> watchPayments();
  Stream<List<Expense>> watchExpenses();
  Stream<List<AuditEntry>> watchAudit();
  Stream<List<Deadline>> watchDeadlines();

  /// Problems with writes that were saved offline and refused later by the
  /// server. The shell shows them as they arrive.
  Stream<String> get syncErrors;

  /// A fresh document id for a payment or expense about to be created.
  String newId();

  /// Writes [invoices] (built by `invoicesForMonth` or
  /// `openingBalanceInvoice`) with one audit line, [summary]. Existing ids
  /// are skipped by the caller; the rules refuse overwrites anyway.
  Future<void> issueInvoices(List<Invoice> invoices, {required String summary});

  /// Marks [invoice] void, with its audit line in the same write. The invoice
  /// stays in the ledger; it only stops being owed.
  Future<void> voidInvoice(Invoice invoice, {required String summary});

  Future<void> recordPayment(Payment payment, {required String summary});

  /// Records a negative payment that cancels [original].
  Future<void> reversePayment(Payment original, {required String reason});

  Future<void> addExpense(Expense expense);

  /// Persists an expense whose decision the state has already worked out —
  /// the approvals map, the resulting status and who completed it. The
  /// threshold lives on the building, so the decision is not the repository's
  /// to make.
  Future<void> decideExpense(Expense decided, {required String summary});

  Future<void> updateOwnership(OwnershipType type, List<CoOwner> coOwners);

  /// Replaces the whole share list in one write, so the rules can check the
  /// total makes 100%.
  Future<void> updateShares(List<Share> shares, {required String summary});

  /// Owner settings from the Admin page. Only the given fields change;
  /// [resetTaxRules] goes back to the built-in rates.
  Future<void> updateSettings({
    String? name,
    String? city,
    String? tin,
    String? vatNumber,
    DateTime? goLiveDate,
    bool? vatRegistered,
    Santim? approvalThreshold,
    TaxRules? taxRules,
    bool resetTaxRules = false,
    required String summary,
  });

  Future<void> saveDeadline(Deadline deadline, {required String summary});

  Future<void> deleteDeadline(Deadline deadline);

  /// Closes the books through [lastDay] (null reopens everything).
  Future<void> setClosedThrough(DateTime? lastDay, {required String summary});

  // ── Units and leases (owner/finance) ────────────────────────────────────

  // ── Accounts, transfers and bank checks ─────────────────────────────────

  Stream<List<Account>> watchAccounts();

  Stream<List<Transfer>> watchTransfers();

  Stream<List<Reconciliation>> watchReconciliations();

  /// Creates or edits an account. Configuration, so owners only.
  Future<void> saveAccount(Account account, {required String summary});

  /// Moves money between two of the building's accounts. The money fields are
  /// write-once; only the decision changes afterwards.
  Future<void> recordTransfer(Transfer transfer, {required String summary});

  /// Persists a transfer whose decision the state has worked out.
  Future<void> decideTransfer(Transfer decided, {required String summary});

  /// Records that somebody checked an account against the real statement.
  /// Write-once, and it never moves money.
  Future<void> recordReconciliation(Reconciliation check, {required String summary});

  // ── Staff and payroll ───────────────────────────────────────────────────

  /// The seal on the opening position. Absent until an owner confirms it.
  Stream<OpeningSeal?> watchSeal();

  /// Configurable operational knobs. Absent until an owner sets any —
  /// EstatesState.policy falls back to BuildingPolicy()'s defaults, same
  /// shape as how a null Building.taxRules falls back to
  /// TaxRules.ethiopia2025.
  Stream<BuildingPolicy?> watchPolicy();

  /// Replaces the whole policy document. EstatesState.updatePolicy composes
  /// [policy] from the current one plus whatever the caller is changing, so
  /// the repository layer never has to reason about partial merges.
  Future<void> updatePolicy(BuildingPolicy policy, {required String summary});

  Stream<List<Staff>> watchStaff();

  Stream<List<PayRun>> watchPayRuns();

  /// Adds or edits somebody on the payroll. Owners only: a salary is a
  /// standing commitment, not a day-to-day entry.
  Future<void> saveStaff(Staff person, {required String summary});

  /// Records one owner's confirmation of the opening position, and seals it
  /// when theirs is the second. Once [seal] is sealed the rules refuse any
  /// change to the figures it locked.
  Future<void> sealOpening(OpeningSeal seal, {required String summary});

  /// Seals one month's payroll. Write-once: the id is the month, so a month
  /// cannot be run twice.
  Future<void> sealPayRun(PayRun run, {required String summary});

  /// Records that the staff, the tax office or the pension agency have
  /// actually been paid, with the receipt number.
  ///
  /// [kind] says which of the three [run] carries newly filled in, so the
  /// write touches that one field alone — which is what lets the rules refuse
  /// a second attempt to re-date or re-reference a payment already recorded.
  Future<void> recordPayOver(PayRun run, PayOverKind kind, {required String summary});

  Future<void> saveUnit(Unit unit, {required String summary});

  /// Writes many units in one batch with a single audit entry — applying a
  /// floor preset, where 54 separate writes would make 54 audit lines.
  Future<void> saveUnits(List<Unit> units, {required String summary});

  Future<void> saveLease(Lease lease, {required String summary});

  // ── Members (owners only; the rules enforce it) ─────────────────────────

  /// Creates a one-time invite code granting [roles] (at least one).
  Future<Invite> createInvite(Set<MemberRole> roles, {String note = ''});

  /// Replaces [member]'s roles with [roles] — the whole set, not one hat.
  Future<void> changeRoles(Member member, Set<MemberRole> roles);

  Future<void> removeMember(Member member);
}
