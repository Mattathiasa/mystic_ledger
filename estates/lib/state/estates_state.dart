import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_repository.dart';
import '../data/estates_repository.dart';
import '../domain/accounts.dart';
import '../domain/alerts.dart';
import '../domain/backup.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/invoice_generator.dart';
import '../domain/lease_alerts.dart';
import '../domain/ledger_math.dart';
import '../domain/payroll.dart';
import '../domain/push_kind.dart';
import '../domain/setup_progress.dart';
import '../domain/shares.dart';
import '../domain/tax_center.dart';
import '../domain/tax_rules.dart';
import '../domain/tenant_import.dart';
import '../domain/unit_plan.dart';
import '../models/account.dart';
import '../models/approval.dart';
import '../models/audit_entry.dart';
import '../models/building.dart';
import '../models/building_policy.dart';
import '../models/deadline.dart';
import '../models/expense.dart';
import '../models/firestore_codec.dart';
import '../models/invite.dart';
import '../models/invoice.dart';
import '../models/lease.dart';
import '../models/member.dart';
// Screens use state.canApprove / canManage (derived from the member's role
// SET) and role.label for stamps; re-export so they get the extension.
export '../models/member.dart' show Member, MemberRole, MemberRolePermissions;
export '../models/building_policy.dart' show BuildingPolicy, kCapabilities;
// Screens and the shell name push kinds; re-export so they need one import.
export '../domain/push_kind.dart' show Nudge, PushKind;
import '../models/money.dart';
import '../models/opening_seal.dart';
import '../models/pay_run.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
import '../models/staff.dart';
import '../models/transfer.dart';
import '../models/unit.dart';

/// Live view of one building for the whole widget tree.
///
/// Subscribes to every repository stream once and derives what the screens
/// show (balances, statuses, summaries) in one place, so two screens can
/// never disagree about a number.
class EstatesState extends ChangeNotifier {
  EstatesState(this.repo, {DateTime Function()? clock, Nudge? nudge})
      : _clock = clock ?? DateTime.now,
        _nudge = nudge {
    _subs.addAll([
      repo.watchBuilding().listen((v) => _set(() => building = v), onError: _fail),
      repo.watchMembers().listen((v) => _set(() => members = v), onError: _fail),
      repo.watchUnits().listen((v) => _set(() => units = [...v]..sort(_byLabel)), onError: _fail),
      repo.watchLeases().listen((v) => _set(() => leases = v), onError: _fail),
      repo.watchInvoices().listen((v) => _set(() => _invoices = v), onError: _fail),
      repo.watchPayments().listen((v) => _set(() => payments = v), onError: _fail),
      repo.watchExpenses().listen((v) => _set(() => expenses = [...v]..sort((a, b) => b.spentOn.compareTo(a.spentOn))),
          onError: _fail),
      repo.watchDeadlines().listen((v) => _set(() => deadlines = [...v]..sort((a, b) => a.dueDate.compareTo(b.dueDate))),
          onError: _fail),
      repo.watchAccounts().listen((v) => _set(() => accounts = [...v]..sort(_byAccount)), onError: _fail),
      repo.watchTransfers().listen((v) => _set(() => transfers = v), onError: _fail),
      repo.watchReconciliations().listen((v) => _set(() => checks = v), onError: _fail),
      repo.watchSeal().listen((v) => _set(() => seal = v), onError: _fail),
      repo.watchPolicy().listen(
          (v) => _set(() {
                _policy = v;
                _policyLoaded = true;
              }),
          onError: _fail),
    ]);
  }

  /// The three collections the rules refuse to a member whose page for them
  /// is closed: salaries, pay runs and the audit scroll. They are listened to
  /// only while that page is open, and emptied when an owner closes it.
  late final List<_PrivateFeed> _private = [
    _PrivateFeed(
      open: () => canSeePayroll,
      listen: (onError) => repo.watchStaff().listen((v) => _set(() => staff = [...v]..sort(_byPay)), onError: onError),
      clear: () => staff = const [],
    ),
    _PrivateFeed(
      open: () => canSeePayroll,
      listen: (onError) => repo
          .watchPayRuns()
          .listen((v) => _set(() => payRuns = [...v]..sort((a, b) => b.id.compareTo(a.id))), onError: onError),
      clear: () => payRuns = const [],
    ),
    _PrivateFeed(
      open: () => canSeeAudit,
      listen: (onError) => repo
          .watchAudit()
          .listen((v) => _set(() => _audit = [...v]..sort((a, b) => b.at.compareTo(a.at))), onError: onError),
      clear: () => _audit = const [],
    ),
  ];

  /// Opens and closes the private feeds to match what this person may see.
  /// Waits for both the members and the policy: until then nobody knows.
  void _syncPrivate() {
    if (!accessReady || _disposed) return;
    for (final feed in _private) {
      feed.sync(onError: (_) {
        // An owner closed the page and the server said so before the new
        // policy arrived. The rest of the ledger is unaffected.
        if (!_disposed) _set(feed.clear);
      });
    }
  }

  /// First error from any stream (typically permission-denied after the
  /// member was removed). The shell shows it instead of spinning forever.
  Object? loadError;

  void _fail(Object error) {
    loadError ??= error;
    notifyListeners();
  }

  final EstatesRepository repo;
  /// The building's rates (set in Admin), or the built-in defaults.
  TaxRules get rules => building?.effectiveTaxRules ?? TaxRules.ethiopia2025;
  final DateTime Function() _clock;

  /// Asks the shell to have somebody told, after a write that another person
  /// has to act on. Null in tests and on the demo, where there is nobody to
  /// tell. Failures are swallowed by the sender: the entry is already saved,
  /// and the in-app list is what people actually work from.
  final Nudge? _nudge;

  Future<void> _tell(PushKind kind, String docId) async {
    final nudge = _nudge;
    if (nudge == null) return;
    try {
      await nudge(kind, docId);
    } catch (_) {
      // Never let a notification take a saved entry's success with it.
    }
  }
  final List<StreamSubscription<Object?>> _subs = [];

  Building? building;
  List<Member> members = const [];
  List<Unit> units = const [];
  List<Lease> leases = const [];
  List<Invoice> _invoices = const [];
  List<Payment> payments = const [];
  List<Expense> expenses = const [];
  List<AuditEntry> _audit = const [];

  /// The audit scroll, newest first. Payroll lines name salaries, so they are
  /// left out for somebody whose Payroll page is closed.
  List<AuditEntry> get audit => canSeePayroll
      ? _audit
      : [
          for (final e in _audit)
            if (e.kind != AuditKind.payroll && !e.ref.startsWith('staff/')) e,
        ];

  List<Deadline> deadlines = const [];
  List<Account> accounts = const [];
  List<Transfer> transfers = const [];
  List<Reconciliation> checks = const [];
  List<Staff> staff = const [];

  /// The seal on the opening position; null until somebody confirms it.
  OpeningSeal? seal;
  List<PayRun> payRuns = const [];

  BuildingPolicy? _policy;
  bool _policyLoaded = false;
  bool _disposed = false;

  /// Configurable operational knobs. Falls back to BuildingPolicy()'s
  /// defaults until an owner sets any — same shape as Building's own
  /// effectiveTaxRules falling back to TaxRules.ethiopia2025.
  BuildingPolicy get policy => _policy ?? const BuildingPolicy();

  List<InvoiceView>? _views;

  static int _byLabel(Unit a, Unit b) =>
      a.floor != b.floor ? a.floor.compareTo(b.floor) : compareUnitLabels(a.label, b.label);

  /// Highest paid first, as the payroll table reads.
  static int _byPay(Staff a, Staff b) => a.monthlyGross != b.monthlyGross
      ? b.monthlyGross.compareTo(a.monthlyGross)
      : a.name.compareTo(b.name);

  /// Current, then savings, then cash boxes — the order the design shows.
  static int _byAccount(Account a, Account b) => a.type.index != b.type.index
      ? a.type.index.compareTo(b.type.index)
      : a.id.compareTo(b.id);

  void _set(void Function() change) {
    change();
    _views = null;
    _syncPrivate();
    notifyListeners();
  }

  DateTime get today => _clock();
  bool get ready => building != null && members.isNotEmpty;

  /// Whether it is known which pages this person may open. The policy comes
  /// on its own stream, and showing the pages before it lands would flash
  /// ones that are closed to them.
  bool get accessReady => ready && _policyLoaded;

  Member? get me {
    for (final m in members) {
      if (m.uid == repo.currentUid) return m;
    }
    return null;
  }

  /// The roles the signed-in person holds in this building — empty until
  /// the members load. Every gate below asks this set, never a single role,
  /// because a person may hold several hats at once.
  Set<MemberRole> get myRoles => me?.roles ?? const {};

  /// The one role to label them by: the first in enum order, so a two-hat
  /// member still has one stable line. Null only while nobody is loaded.
  MemberRole? get primaryRole => me?.orderedRoles.firstOrNull;

  /// Approving spends and managing members/settings — both owner-only
  /// floors, whoever else holds what.
  bool get canApprove => myRoles.contains(MemberRole.owner);
  bool get canManage => canApprove;

  /// "Owner + Finance" for messages; empty until the members load.
  String get myRoleLabel => me?.roleLabel ?? '';

  /// Demo only: act as another member to see their permissions.
  void actAs(String uid) {
    final r = repo;
    if (r is DemoEstatesRepository) {
      r.currentUid = uid;
      _syncPrivate();
      notifyListeners();
    }
  }

  // ── Derived views ───────────────────────────────────────────────────────

  List<InvoiceView> get invoiceViews {
    return _views ??= viewInvoices(_invoices, payments, today)
      ..sort((a, b) {
        final byDue = b.invoice.dueDate.compareTo(a.invoice.dueDate);
        return byDue != 0 ? byDue : a.invoice.unitLabel.compareTo(b.invoice.unitLabel);
      });
  }

  List<Invoice> get invoices => _invoices;

  MonthSummary get thisMonth => summarizeMonth(
        year: today.year,
        month: today.month,
        invoices: invoiceViews,
        expenses: expenses,
      );

  /// Unpaid invoices, most urgent first.
  List<InvoiceView> get owing {
    final out = invoiceViews.where((v) => v.balance > 0).toList()
      ..sort((a, b) => a.invoice.dueDate.compareTo(b.invoice.dueDate));
    return out;
  }

  Lease? leaseById(String id) {
    for (final l in leases) {
      if (l.id == id) return l;
    }
    return null;
  }

  Lease? activeLeaseFor(String unitId) {
    for (final l in leases) {
      if (l.unitId == unitId && l.isActiveOn(today)) return l;
    }
    return null;
  }

  Santim balanceForUnit(String unitId) =>
      invoiceViews.where((v) => v.invoice.unitId == unitId).fold<int>(0, (s, v) => s + v.balance);

  InvoiceStatus? worstStatusForUnit(String unitId) {
    InvoiceStatus? worst;
    for (final v in invoiceViews.where((v) => v.invoice.unitId == unitId)) {
      if (v.status == InvoiceStatus.overdue) return InvoiceStatus.overdue;
      if (v.status == InvoiceStatus.due || v.status == InvoiceStatus.partial) worst = v.status;
    }
    return worst ?? (activeLeaseFor(unitId) == null ? null : InvoiceStatus.paid);
  }

  Map<int, List<Unit>> get unitsByFloor {
    final out = <int, List<Unit>>{};
    for (final u in units) {
      (out[u.floor] ??= []).add(u);
    }
    return out;
  }

  int get occupiedCount => units.where((u) => activeLeaseFor(u.id) != null).length;

  Unit? unit(String id) {
    for (final u in units) {
      if (u.id == id) return u;
    }
    return null;
  }

  // ── Setup ───────────────────────────────────────────────────────────────

  /// The eight steps of moving a real building in, and where each stands.
  /// Worked out from what is entered, never from a checklist.
  List<SetupStep> get setupSteps {
    final b = building;
    if (b == null) return const [];
    return setupProgress(
      building: b,
      accounts: accounts,
      units: units,
      leases: leases,
      staff: staff,
      deadlines: deadlines,
      members: members,
      openingSealed: seal?.sealed ?? false,
    );
  }

  /// How many more owners have to confirm before the opening position is
  /// sealed. Zero once it is.
  int get sealConfirmationsLeft => seal?.confirmationsLeft ?? OpeningSeal.required;

  /// Confirms the opening position on this owner's behalf, and seals it if
  /// theirs is the second confirmation.
  Future<void> sealOpening() {
    _require(canManage);
    final current = seal ?? const OpeningSeal();
    if (current.sealed) {
      throw ArgumentError('The opening position is already sealed.');
    }
    if (!canSealOpening(setupSteps)) {
      throw ArgumentError(setupSteps.last.why);
    }
    if (current.confirmedBy(repo.currentUid)) {
      throw ArgumentError('You have already confirmed it. A second owner has to as well.');
    }
    if (members.where((m) => m.roles.contains(MemberRole.owner)).length < OpeningSeal.required) {
      throw ArgumentError('Sealing takes two owners. Invite the other owner first.');
    }

    final approvals = {
      ...current.approvals,
      repo.currentUid: Approval(name: repo.currentName, at: today),
    };
    final sealing = approvals.length >= OpeningSeal.required;
    return repo.sealOpening(
      OpeningSeal(approvals: approvals, sealedAt: sealing ? today : null),
      summary: sealing
          ? 'sealed the opening position: ${accounts.length} accounts and '
              '${openingInvoices.length} opening balances, confirmed by '
              '${approvals.values.map((a) => a.name).join(' and ')}'
          : 'confirmed the opening position — waiting for a second owner',
    );
  }

  /// The opening-balance invoices the seal locks.
  List<Invoice> get openingInvoices => [for (final i in _invoices) if (i.isOpening) i];

  /// The whole ledger as one JSON document, for an owner to keep. Nothing in
  /// the app reads it back.
  String backup() {
    _require(canBackUp);
    final b = building!;
    return backupJson(
      building: b,
      members: members,
      units: units,
      leases: leases,
      invoices: _invoices,
      payments: payments,
      expenses: expenses,
      accounts: accounts,
      transfers: transfers,
      reconciliations: checks,
      staff: staff,
      payRuns: payRuns,
      deadlines: deadlines,
      audit: audit,
      takenAt: today,
      takenByName: repo.currentName,
    );
  }

  /// What a backup holds, for the line that says what was copied.
  BackupCounts backupCounts(String json) => countBackup(json, {
        'members': members.length,
        'units': units.length,
        'leases': leases.length,
        'invoices': _invoices.length,
        'payments': payments.length,
        'expenses': expenses.length,
        'accounts': accounts.length,
        'transfers': transfers.length,
        'bank checks': checks.length,
        'staff': staff.length,
        'pay runs': payRuns.length,
        'deadlines': deadlines.length,
        'audit entries': audit.length,
      });

  // ── Tax ─────────────────────────────────────────────────────────────────

  DateTime get fiscalYearStart => rules.fiscalYearStart(today);

  /// Rent (before VAT) invoiced since the fiscal year began.
  Santim get fiscalYearRent => _invoices
      .where((i) => !i.voided && !i.isOpening && !i.dueDate.isBefore(fiscalYearStart))
      .fold<int>(0, (s, i) => s + i.rent);

  /// Approved expenses since the fiscal year began, excluding recoverable VAT.
  Santim get fiscalYearExpenses => expenses
      .where((e) => e.counts && !e.spentOn.isBefore(fiscalYearStart))
      .fold<int>(0, (s, e) => s + e.netOfVat);

  RentalTaxEstimate? get rentalTaxSoFar {
    final b = building;
    if (b == null) return null;
    return estimateRentalTax(
      building: b,
      income: fiscalYearRent,
      deductibleExpenses: fiscalYearExpenses,
      rules: rules,
    );
  }

  /// Newest first, the last [count] months.
  List<VatMonth> vatMonths(int count) => [
        for (var i = 0; i < count; i++)
          (() {
            final d = DateTime(today.year, today.month - i, 1);
            return vatForMonth(d.year, d.month, _invoices, expenses);
          })(),
      ];

  /// The month's four returns: VAT, supplier withholding, employee income tax
  /// and pension. The payroll two read their state from the sealed pay run,
  /// which is the only one of the four the ledger can know was handed over.
  List<MonthlyReturn> returnsFor(int year, int month) {
    final b = building;
    if (b == null) return const [];
    return monthlyReturns(
      year: year,
      month: month,
      building: b,
      invoices: _invoices,
      expenses: expenses,
      payRun: payRunFor(year, month),
      payrollHidden: !canSeePayroll,
      deadlines: deadlines,
      rules: rules,
    );
  }

  /// The fiscal year's four quarters, for the advance payments on profit tax.
  List<TaxQuarter> get quarters => taxQuarters(
        fiscalYearStart: fiscalYearStart,
        today: today,
        deadlines: deadlines,
        rules: rules,
      );

  /// Where the year's profit tax stands, with the advances and the tax
  /// tenants withheld taken off.
  YearlyReckoning get yearSoFar => reckonYear(
        turnover: fiscalYearRent,
        allowedExpenses: fiscalYearExpenses,
        quarters: quarters,
        payments: payments,
        payRuns: payRuns,
        fiscalYearStart: fiscalYearStart,
        rules: rules,
      );

  /// What the building held back from its suppliers in one month.
  List<WithholdingLine> supplierWithholding(int year, int month) => supplierWithholdingLines(
        year: year,
        month: month,
        expenses: expenses,
        rules: rules,
      );

  /// What tenants held back from their rent in one month, and who still owes
  /// a withholding receipt.
  List<WithholdingLine> tenantWithholding(int year, int month) => tenantWithholdingLines(
        year: year,
        month: month,
        payments: payments,
        tenantOf: (p) =>
            activeLeaseFor(p.unitId)?.tenantName ?? unit(p.unitId)?.label ?? p.unitId,
        shouldWithhold: (p) => activeLeaseFor(p.unitId)?.tenantWithholds ?? false,
      );

  // ── Actions (permission checks here mirror the Firestore rules) ─────────

  List<Invoice> invoicesToIssue(int year, int month) {
    final b = building;
    if (b == null) return const [];
    return invoicesForMonth(
      year: year,
      month: month,
      building: b,
      leases: leases,
      unitsById: {for (final u in units) u.id: u},
      existingInvoiceIds: {for (final i in _invoices) i.id},
      issued: _invoices,
      issuedAt: today,
      rules: rules,
    );
  }

  Future<int> issueInvoices(int year, int month, String periodLabel) async {
    _require(can('invoices-issue'));
    _requireOpen(DateTime(year, month + 1, 0), 'invoices for this month');
    final list = invoicesToIssue(year, month);
    await repo.issueInvoices(list, summary: 'issued ${list.length} rent invoices for $periodLabel');
    return list.length;
  }

  /// Whether to offer voiding [i] at all: allowed, not void already, and not
  /// in a part of the books that is settled.
  bool canVoid(Invoice i) =>
      can('invoices-void') && !i.voided && !isClosed(i.dueDate) && !(i.isOpening && (seal?.sealed ?? false));

  /// Cancels an invoice that should not have been issued. It stays in the
  /// ledger marked void, and nobody owes it any more.
  Future<void> voidInvoice(Invoice invoice, {required String reason}) {
    _require(can('invoices-void'));
    final why = reason.trim();
    if (why.isEmpty) throw ArgumentError('Say why the invoice is being voided.');
    // Read again from the ledger: a payment may have arrived, or somebody
    // else may have voided it, while the dialog was open.
    final view = invoiceViews.where((v) => v.invoice.id == invoice.id).firstOrNull;
    if (view == null) throw ArgumentError('That invoice is no longer in the ledger.');
    final i = view.invoice;
    if (i.voided) throw ArgumentError('That invoice is already void.');
    if (view.paid != 0) {
      throw ArgumentError('${Money.format(view.paid)} has been paid on this invoice. '
          'Reverse that payment first, or the money would belong to nothing.');
    }
    if (i.isOpening && (seal?.sealed ?? false)) {
      throw ArgumentError('The opening position is sealed, so this opening balance cannot be voided.');
    }
    _requireOpen(i.dueDate, 'voiding an invoice');
    return repo.voidInvoice(
      i,
      summary: 'voided ${i.number}, ${Money.format(i.total)} for ${i.tenantName} (${i.unitLabel}): $why',
    );
  }

  /// Unpaid invoices for one unit, oldest first.
  List<InvoiceView> owingFor(String unitId) => owing.where((v) => v.invoice.unitId == unitId).toList();

  /// What this tenant would withhold on the invoices currently owed: the
  /// building's rate applied to the rent, never to the VAT.
  ///
  /// Zero when the lease is not marked as withholding, so the sheet can show
  /// the field only where it applies.
  Santim suggestedWithholding(String unitId) {
    final lease = activeLeaseFor(unitId);
    if (lease == null || !lease.tenantWithholds) return 0;
    final rent = owingFor(unitId).fold<int>(0, (sum, v) => sum + v.invoice.rent);
    return withholdingOn(rent, rules.withholdingRate);
  }

  /// Records money received for [unitId], applied oldest invoice first.
  Future<void> recordPayment({
    required String unitId,
    required Santim amount,
    required PaymentMethod method,
    required String reference,
    required DateTime receivedOn,
    required String accountId,
    Santim withheldSantim = 0,
    String withholdingReceiptNo = '',
  }) {
    _require(can('payments-record'));
    _requireOpen(receivedOn, 'a payment');
    _requireAccount(accountId);
    final open = owingFor(unitId);
    if (open.isEmpty) throw ArgumentError('This unit owes nothing');

    final receipt = withholdingReceiptNo.trim();
    if (withheldSantim < 0) throw ArgumentError('Withheld tax cannot be negative.');
    if (withheldSantim > 0) {
      // Only a tenant marked as withholding may withhold — otherwise a typo
      // quietly writes off part of the rent as a tax credit nobody can claim.
      final lease = activeLeaseFor(unitId);
      if (lease == null || !lease.tenantWithholds) {
        throw ArgumentError('This tenant is not marked as withholding tax. '
            'Change the rental first if that is wrong.');
      }
      if (receipt.isEmpty) {
        throw ArgumentError('Enter the withholding receipt number — without it the '
            'credit cannot be claimed.');
      }
    } else if (receipt.isNotEmpty) {
      throw ArgumentError('There is a receipt number but no withheld amount.');
    }

    // Cash and withheld tax together are what comes off the debt.
    final settled = amount + withheldSantim;
    final allocations = allocateOldestFirst(open, settled);
    final byId = {for (final v in open) v.invoice.id: v.invoice};
    final covered = [
      for (final id in allocations.keys)
        byId[id]!.isOpening
            ? 'opening balance'
            : byId[id]!.isDaily
                ? '${byId[id]!.days} days from ${monthName3(byId[id]!.from!.month)} ${byId[id]!.from!.day}'
                : monthName3(byId[id]!.month),
    ].join(', ');
    final first = open.first.invoice;
    final ref = reference.trim();
    return repo.recordPayment(
      Payment(
        id: repo.newId(),
        unitId: unitId,
        accountId: accountId,
        allocations: allocations,
        amount: amount,
        withheldSantim: withheldSantim,
        withholdingReceiptNo: receipt,
        method: method,
        reference: ref,
        receivedOn: receivedOn,
        recordedBy: repo.currentUid,
        recordedByName: repo.currentName,
        recordedAt: today,
      ),
      summary: 'recorded payment ${Money.signed(amount)} from ${first.unitLabel} (${first.tenantName}) '
          'for $covered${ref.isEmpty ? '' : ', ref $ref'} into ${accountName(accountId)}'
          '${withheldSantim == 0 ? '' : ', ${Money.format(withheldSantim)} withheld by the tenant (receipt $receipt)'}',
    );
  }

  Future<void> reversePayment(Payment p, String reason) {
    _require(can('payments-reverse'));
    if (p.isReversal) throw StateError('A reversal cannot be reversed');
    if (reversedPaymentIds(payments).contains(p.id)) throw StateError('Already reversed');
    return repo.reversePayment(p, reason: reason);
  }

  Future<void> addExpense({
    required String title,
    required ExpenseCategory category,
    required Santim amount,
    required bool hasVatInvoice,
    required String accountId,
    required DateTime spentOn,
    int? floor,
    Santim withheldSantim = 0,
    String withholdingReceiptNo = '',
  }) {
    _require(can('expenses-enter'));
    _requireOpen(spentOn, 'an expense');
    _requireAccount(accountId);
    final receipt = withholdingReceiptNo.trim();
    if (withheldSantim < 0) throw ArgumentError('Withheld tax cannot be negative.');
    if (withheldSantim > amount) {
      throw ArgumentError('More would be withheld than the bill is for.');
    }
    if (withheldSantim > 0 && receipt.isEmpty) {
      throw ArgumentError('Enter the withholding receipt number you gave the supplier.');
    }
    if (withheldSantim == 0 && receipt.isNotEmpty) {
      throw ArgumentError('There is a receipt number but no withheld amount.');
    }
    if (category.supply == SupplyKind.government && withheldSantim > 0) {
      throw ArgumentError('Nothing is withheld from a tax paid to the government.');
    }
    if (category.supply == SupplyKind.payroll && withheldSantim > 0) {
      throw ArgumentError('Salaries are not supplier withholding — payroll has its own tax.');
    }
    final b = building!;
    // Above the threshold a spend needs the policy's configured number of
    // different owners. Their own approval is recorded up front — on its
    // own if that is all the policy asks for, or leaving the rest to find.
    final needsApproval = amount >= b.approvalThreshold;
    var e = Expense(
      id: repo.newId(),
      title: title.trim(),
      category: category,
      amount: amount,
      inputVat: hasVatInvoice ? Money.vatInsideGross(amount, rules.vatRate) : 0,
      withheldSantim: withheldSantim,
      withholdingReceiptNo: receipt,
      floor: floor,
      accountId: accountId,
      spentOn: spentOn,
      status: needsApproval ? ExpenseStatus.pending : ExpenseStatus.approved,
      createdBy: repo.currentUid,
      createdByName: repo.currentName,
      createdAt: today,
    );
    if (needsApproval && canApprove) {
      e = e.approvedBy(
        uid: repo.currentUid,
        name: repo.currentName,
        at: today,
        threshold: b.approvalThreshold,
        requiredApprovers: policy.requiredApprovers,
      );
    }
    return repo.addExpense(e).then((_) async {
      // Only a spend that is actually waiting on somebody. One that went
      // straight through needs no decision, so there is nobody to wake.
      if (e.status == ExpenseStatus.pending) {
        await _tell(PushKind.expenseApproval, e.id);
      }
    });
  }

  /// What should be withheld from a supplier bill of [amount] in [category],
  /// at the building's own rates. Zero when it is under the threshold, or
  /// when it is payroll.
  Santim suggestedSupplierWithholding(Santim amount, ExpenseCategory category) =>
      supplierWithholdingOn(amount: amount, supply: category.supply, rules: rules);

  /// How many more owners have to approve [e] before it counts.
  int approvalsStillNeeded(Expense e) {
    if (e.status != ExpenseStatus.pending) return 0;
    final need = approvalsRequired(e.amount, building?.approvalThreshold ?? 0,
        requiredApprovers: policy.requiredApprovers);
    final short = need - e.approvals.length;
    return short < 0 ? 0 : short;
  }

  /// True when this owner has already approved [e], so the button can say so
  /// instead of failing.
  bool hasApproved(Expense e) => e.approvals.containsKey(repo.currentUid);

  /// How many owners this building has — what caps how many approvals are
  /// reachable.
  int get ownerCount => members.where((m) => m.roles.contains(MemberRole.owner)).length;

  Future<void> decideExpense(Expense e, {required bool approve}) {
    _require(canApprove);
    _requireOpen(e.spentOn, 'a decision on this expense');
    if (e.status != ExpenseStatus.pending) {
      throw StateError('This expense has already been decided.');
    }
    final name = repo.currentName;
    if (!approve) {
      final rejected = e.rejectedBy(uid: repo.currentUid, name: name, at: today);
      return repo
          .decideExpense(
            rejected,
            summary: 'rejected "${e.title}" −${Money.format(e.amount)}',
          )
          .then((_) => _tell(PushKind.expenseDecision, e.id));
    }
    if (hasApproved(e)) {
      throw StateError('You have already approved this. It needs a different owner.');
    }
    final threshold = building?.approvalThreshold ?? 0;
    final requiredApprovers = policy.requiredApprovers;
    // A building with fewer owners than the policy asks for cannot reach it.
    // Say so plainly rather than letting the write fail at the rules with
    // nothing useful.
    if (approvalsRequired(e.amount, threshold, requiredApprovers: requiredApprovers) > ownerCount) {
      throw ArgumentError(
          'This needs ${approvalsRequired(e.amount, threshold, requiredApprovers: requiredApprovers)} owners and the '
          'building has $ownerCount. Invite another owner from Members & Audit.');
    }
    final next = e.approvedBy(
        uid: repo.currentUid, name: name, at: today, threshold: threshold, requiredApprovers: requiredApprovers);
    final need = approvalsRequired(e.amount, threshold, requiredApprovers: requiredApprovers);
    return repo
        .decideExpense(
          next,
          summary: next.status == ExpenseStatus.approved
              ? 'approved "${e.title}" −${Money.format(e.amount)}'
                  '${need > 1 ? ' — ${next.approvals.length} of $need owners' : ''}'
              : 'approved "${e.title}" −${Money.format(e.amount)} — '
                  '${next.approvals.length} of $need owners, waiting for another',
        )
        .then((_) async {
      // One owner's approval out of two decides nothing yet, so the raiser
      // has no news. The second one does.
      if (next.status == ExpenseStatus.approved) {
        await _tell(PushKind.expenseDecision, e.id);
      }
    });
  }

  Future<void> setOwnership(OwnershipType type, List<CoOwner> owners) {
    _require(canManage);
    if (type == OwnershipType.individuals && owners.fold<int>(0, (s, o) => s + o.shareBps) != 10000) {
      throw ArgumentError('Co-owner shares must add up to 100%');
    }
    return repo.updateOwnership(type, owners);
  }

  // ── Units and leases ────────────────────────────────────────────────────

  Future<void> addUnit({required int floor, required UnitType type, String description = ''}) {
    _require(can('units-edit'));
    // Parking is numbered across the building; everything else per floor.
    final onFloor = type == UnitType.parking
        ? units.where((u) => u.type == UnitType.parking).length
        : units.where((u) => u.floor == floor).length;
    var n = onFloor + 1;
    while (units.any((u) => u.id == unitLabel(floor, n, type))) {
      n++;
    }
    final label = unitLabel(floor, n, type);
    final unit = Unit(
      id: label,
      floor: floor,
      label: label,
      type: type,
      description: description.isNotEmpty ? description : type.describe,
    );
    return repo.saveUnit(unit, summary: 'added unit ${unit.label} (${type.label.toLowerCase()})');
  }

  Future<void> updateUnit(Unit unit) {
    _require(can('units-edit'));
    return repo.saveUnit(unit, summary: 'updated unit ${unit.label}');
  }

  /// Writes the design's "Mixed-use B + G + 10" building in one go.
  ///
  /// Refused once units exist: re-applying it would silently reset sizes,
  /// rents and VAT flags someone had already entered. Clearing a building is
  /// deliberately not possible — units are never deleted.
  Future<void> applyUnitPreset() {
    _require(can('units-edit'));
    if (units.isNotEmpty) {
      throw ArgumentError('This building already has ${units.length} units. Edit them instead.');
    }
    final made = unitsFromPlans(mixedUseBGPlus10());
    final parking = made.where((u) => u.type == UnitType.parking).length;
    return repo.saveUnits(
      made,
      summary: 'applied the "$mixedUsePresetName" preset: '
          '${made.length - parking} units and $parking parking bays',
    );
  }

  /// Sets the size, default rent or VAT flag for every unit of one type on
  /// one floor — the row the Admin page shows.
  Future<void> setFloorDefaults({
    required int floor,
    required UnitType type,
    int? sizeSqm,
    Santim? defaultRent,
    bool? chargesVat,
  }) {
    _require(can('units-edit'));
    if (sizeSqm != null && sizeSqm < 0) throw ArgumentError('A size cannot be negative.');
    if (defaultRent != null && defaultRent < 0) throw ArgumentError('A rent cannot be negative.');
    final affected = units.where((u) => u.floor == floor && u.type == type).toList();
    if (affected.isEmpty) throw ArgumentError('No ${type.label.toLowerCase()} units on floor ${floorPrefix(floor)}.');
    final changed = <String>[
      if (sizeSqm != null) '$sizeSqm m²',
      if (defaultRent != null) 'rent ${Money.format(defaultRent)}',
      if (chargesVat != null) chargesVat ? 'VAT on' : 'VAT off',
    ];
    if (changed.isEmpty) return Future.value();
    return repo.saveUnits(
      [
        for (final u in affected)
          u.copyWith(sizeSqm: sizeSqm, defaultRent: defaultRent, chargesVat: chargesVat),
      ],
      summary: 'floor ${floorPrefix(floor)} ${type.label.toLowerCase()}: ${changed.join(', ')} '
          '(${affected.length} unit${affected.length == 1 ? '' : 's'})',
    );
  }

  /// The units grouped the way Admin shows them: one row per floor and type,
  /// lowest floor first.
  List<FloorGroup> get floorGroups {
    final byKey = <String, List<Unit>>{};
    for (final u in units) {
      byKey.putIfAbsent('${u.floor}|${u.type.name}', () => []).add(u);
    }
    final out = [
      for (final g in byKey.values)
        FloorGroup(
          floor: g.first.floor,
          type: g.first.type,
          units: [...g]..sort((a, b) => compareUnitLabels(a.label, b.label)),
        ),
    ];
    out.sort((a, b) => a.floor != b.floor ? a.floor.compareTo(b.floor) : a.type.name.compareTo(b.type.name));
    return out;
  }

  /// Leases on [unitId] other than [exceptId], for overlap checks.
  List<Lease> leasesFor(String unitId, {String? exceptId}) =>
      leases.where((l) => l.unitId == unitId && l.id != exceptId).toList()
        ..sort((a, b) => b.start.compareTo(a.start));

  /// Returns a message explaining why [lease] can't be saved, or null.
  String? leaseProblem(Lease lease) {
    if (lease.tenantName.trim().isEmpty) return 'Enter the tenant\'s name.';
    if (lease.rent <= 0) return lease.isDaily ? 'Enter the rent for one day.' : 'Enter the monthly rent.';
    if (lease.dueDay < 1 || lease.dueDay > 31) return 'The due day must be between 1 and 31.';
    final e = lease.end;
    if (e != null && e.isBefore(lease.start)) return 'The rental cannot end before it starts.';
    if (lease.isDaily && e == null) return 'Enter the last day — daily rent is charged for each day of the stay.';
    // Months already invoiced and days already invoiced cannot be told apart
    // afterwards, so the same time could be charged both ways.
    final before = leaseById(lease.id);
    if (before != null && before.period != lease.period && _invoices.any((i) => i.leaseId == lease.id && !i.isOpening)) {
      return 'This rental has invoices already. End it and start a new one to change how it is charged.';
    }
    for (final other in leasesFor(lease.unitId, exceptId: lease.id)) {
      if (lease.overlaps(other)) {
        return 'This overlaps ${other.tenantName}\'s rental on the same unit. End that rental first.';
      }
    }
    return null;
  }

  Future<void> saveLease(Lease lease, {required bool isNew}) {
    _require(can('leases-edit'));
    final problem = leaseProblem(lease);
    if (problem != null) throw ArgumentError(problem);
    final label = unit(lease.unitId)?.label ?? lease.unitId;
    return repo.saveLease(
      lease,
      summary: isNew
          ? 'started a rental for $label with ${lease.tenantName} at ${Money.format(lease.rent)}/${lease.isDaily ? 'day' : 'month'}'
          : 'updated the rental for $label (${lease.tenantName})',
    );
  }

  /// Move-out: the lease ends on [lastDay]. Invoices already issued stay.
  Future<void> endLease(Lease lease, DateTime lastDay) {
    _require(can('leases-edit'));
    if (lastDay.isBefore(lease.start)) throw ArgumentError('The rental cannot end before it starts.');
    final label = unit(lease.unitId)?.label ?? lease.unitId;
    return repo.saveLease(
      lease.copyWith(end: lastDay),
      summary: 'ended the rental for $label (${lease.tenantName}) on ${lastDay.year}-${lastDay.month}-${lastDay.day}',
    );
  }

  String newLeaseId() => repo.newId();

  bool hasOpeningBalance(String leaseId) => _invoices.any((i) => i.id == Invoice.openingIdFor(leaseId));

  /// What this tenant owed on the go-live date, or 0 if nothing was recorded.
  Santim openingBalanceFor(String leaseId) {
    for (final i in _invoices) {
      if (i.id == Invoice.openingIdFor(leaseId)) return i.voided ? 0 : i.rent;
    }
    return 0;
  }

  /// Leases that are running or still to start, by unit label — the order
  /// Admin lists them in.
  List<Lease> get leasesByUnit {
    final labels = {for (final u in units) u.id: u.label};
    return [...leases]..sort((a, b) {
      final byUnit = (labels[a.unitId] ?? a.unitId).compareTo(labels[b.unitId] ?? b.unitId);
      return byUnit != 0 ? byUnit : a.start.compareTo(b.start);
    });
  }

  /// The day the whole opening position is true on. Opening balances are
  /// dated here, not on the day somebody typed them.
  DateTime get openingBalanceDay => building?.goLiveDate ?? today;

  /// Records what [lease]'s tenant already owed before Estates was used.
  Future<void> addOpeningBalance(Lease lease, Santim amount) {
    _require(canAddOpeningBalance);
    if (hasOpeningBalance(lease.id)) throw StateError('This rental already has an opening balance.');
    if (seal?.sealed ?? false) {
      throw ArgumentError('The opening position is sealed. What this tenant owes '
          'now is an ordinary invoice, not an opening balance.');
    }
    final u = unit(lease.unitId);
    if (u == null) throw StateError('Unknown unit');
    _requireOpen(openingBalanceDay, 'an opening balance');
    final inv = openingBalanceInvoice(lease: lease, unit: u, amount: amount, owedOn: openingBalanceDay);
    return repo.issueInvoices(
      [inv],
      summary: 'recorded an opening balance of ${Money.format(amount)} owed by ${lease.tenantName} (${u.label})',
    );
  }

  // ── Lease expiry ────────────────────────────────────────────────────────

  /// Leases ending inside the building's alert window, or already ended,
  /// most urgent first. The window comes from the rates an owner set.
  List<LeaseAlert> get expiringLeases => leaseAlerts(
        leases: leases,
        unitsById: {for (final u in units) u.id: u},
        today: today,
        firstAlertDays: rules.leaseAlertDays,
      );

  /// Those that have already passed their last day.
  List<LeaseAlert> get expiredLeases => expiringLeases.where((a) => a.expired).toList();

  /// What this building would have the phone remind somebody about: rent
  /// days, the accountant's dates, leases ending, and the new month.
  ///
  /// Only the dated things. Anything that depends on what has *not* happened
  /// — rent unpaid, a spend waiting for a second owner — cannot be scheduled
  /// in advance by a device that may be offline, and belongs to the server
  /// digest and the list on the Overview instead.
  List<ScheduledAlert> get scheduledAlerts => alertsFor(
        today: today,
        leases: leases,
        unitLabels: {for (final u in units) u.id: u.label},
        deadlines: deadlines,
        leaseAlerts: expiringLeases,
        leaseNotifyDays: rules.leaseNotifyDays,
        deadlineNotifyDays: rules.deadlineNotifyDays,
        alertHour: rules.alertHour,
      );

  // ── Tenant import ───────────────────────────────────────────────────────

  /// Matches parsed rows to units and says which can be imported.
  List<ImportCheck> checkImport(ImportParse parse) {
    final byLabel = {for (final u in units) u.label.toUpperCase(): u};
    return [
      for (final row in parse.rows)
        () {
          final u = byLabel[row.unitLabel];
          if (u == null) return ImportCheck(row, null, 'No unit ${row.unitLabel} in this building');
          final active = activeLeaseFor(u.id);
          if (active != null) return ImportCheck(row, u, '${u.label} already has a rental (${active.tenantName})');
          return ImportCheck(row, u, null);
        }(),
    ];
  }

  /// Creates a lease (and opening balance) for every row that checked out.
  /// Returns how many leases were created. Stops at the first failure so the
  /// user can see where it stopped; rows already saved stay saved.
  Future<int> applyImport(List<ImportCheck> checks) async {
    _require(can('leases-import'));
    // Refused before the first row is saved, not halfway down the list.
    if (checks.any((c) => c.ok && c.row.openingBalance > 0)) _require(can('invoices-issue'));
    var done = 0;
    for (final c in checks.where((c) => c.ok)) {
      final row = c.row;
      final lease = Lease(
        id: repo.newId(),
        unitId: c.unit!.id,
        tenantName: row.tenantName,
        tenantPhone: row.phone,
        rent: row.rent,
        dueDay: row.dueDay,
        start: row.start,
        end: row.end,
        deposit: row.deposit,
        tenantWithholds: row.tenantWithholds,
      );
      final problem = leaseProblem(lease);
      if (problem != null) throw ArgumentError('Line ${row.line}: $problem');
      await repo.saveLease(lease, summary: 'imported a rental for ${c.unit!.label} with ${row.tenantName}');
      if (row.openingBalance > 0) {
        final inv =
            openingBalanceInvoice(lease: lease, unit: c.unit!, amount: row.openingBalance, owedOn: openingBalanceDay);
        await repo.issueInvoices([inv],
            summary: 'imported an opening balance of ${Money.format(row.openingBalance)} for ${c.unit!.label}');
      }
      done++;
    }
    return done;
  }

  Future<Invite> createInvite(Set<MemberRole> roles, {String note = ''}) {
    _require(canManage);
    if (roles.isEmpty) throw ArgumentError('A member needs at least one role.');
    return repo.createInvite(roles, note: note);
  }

  Future<void> changeRoles(Member member, Set<MemberRole> roles) {
    _require(canManage);
    if (roles.isEmpty) throw ArgumentError('A member needs at least one role.');
    if (member.uid == repo.currentUid) throw StateError('You cannot change your own role');
    return repo.changeRoles(member, roles);
  }

  Future<void> removeMember(Member member) {
    _require(canManage);
    if (member.uid == repo.currentUid) throw StateError('You cannot remove yourself');
    if (member.roles.contains(MemberRole.owner) && ownerCount <= 1) {
      throw StateError('A building needs at least one owner');
    }
    return repo.removeMember(member);
  }

  // ── Admin settings ──────────────────────────────────────────────────────

  Future<void> updateBuildingDetails({
    required String name,
    required String city,
    required bool vatRegistered,
    required Santim approvalThreshold,
    String? tin,
    String? vatNumber,
    DateTime? goLiveDate,
  }) {
    _require(canManage);
    final b = building!;
    if (name.trim().isEmpty) throw ArgumentError('The building needs a name.');
    if (approvalThreshold < 0) throw ArgumentError('The approval limit cannot be negative.');
    final tinText = tin?.trim(), vatNoText = vatNumber?.trim();
    if (tinText != null && tinText.isNotEmpty && !_isTaxNumber(tinText)) {
      throw ArgumentError('A TIN is 10 digits.');
    }
    if (vatNoText != null && vatNoText.isNotEmpty && !_isTaxNumber(vatNoText)) {
      throw ArgumentError('A VAT registration number is 10 digits.');
    }
    // Moving the go-live date would move every opening balance with it, so it
    // can only be set while the books are still open.
    final goLive = goLiveDate == null ? null : dateOnly(goLiveDate);
    if (goLive != null && goLive != b.goLiveDate && b.closedThrough != null) {
      throw ArgumentError('The start date cannot change once a month is closed.');
    }
    if (goLive != null && goLive != b.goLiveDate && (seal?.sealed ?? false)) {
      throw ArgumentError('The opening position is sealed. The start date it was '
          'sealed on cannot change.');
    }
    final changed = <String>[
      if (name.trim() != b.name) 'name',
      if (city.trim() != b.city) 'city',
      if (tinText != null && tinText != b.tin) 'TIN',
      if (vatNoText != null && vatNoText != b.vatNumber) 'VAT number',
      if (goLive != null && goLive != b.goLiveDate)
        'start date ${goLive.year}-${goLive.month.toString().padLeft(2, '0')}-${goLive.day.toString().padLeft(2, '0')}',
      if (vatRegistered != b.vatRegistered) vatRegistered ? 'VAT registration on' : 'VAT registration off',
      if (approvalThreshold != b.approvalThreshold) 'approval limit ${Money.format(approvalThreshold)}',
    ];
    if (changed.isEmpty) return Future.value();
    return repo.updateSettings(
      name: name.trim(),
      city: city.trim(),
      tin: tinText,
      vatNumber: vatNoText,
      goLiveDate: goLive,
      vatRegistered: vatRegistered,
      approvalThreshold: approvalThreshold,
      summary: 'changed building settings: ${changed.join(', ')}',
    );
  }

  /// Required-approvers count (1–3), payroll payday and the default lease
  /// due-day, and which of [kCapabilities] finance and building-manager
  /// members hold. Owner-only, same gate as every other setting. Composes a
  /// whole new [BuildingPolicy] from the current one plus whatever is given
  /// here, so a caller changing one field never has to restate the rest.
  Future<void> updatePolicy({
    int? requiredApprovers,
    int? payday,
    bool clearPayday = false,
    int? defaultDueDay,
    Set<String>? financeCapabilities,
    Set<String>? managerCapabilities,
    Set<String>? financeBlocked,
    Set<String>? managerBlocked,
    required String summary,
  }) {
    _require(canManage);
    if (requiredApprovers != null && (requiredApprovers < 1 || requiredApprovers > 3)) {
      throw ArgumentError('Required approvers must be 1, 2 or 3.');
    }
    if (payday != null && (payday < 1 || payday > 31)) {
      throw ArgumentError('Payday must be a day of the month, 1 to 31.');
    }
    if (defaultDueDay != null && (defaultDueDay < 1 || defaultDueDay > 31)) {
      throw ArgumentError('The default due day must be a day of the month, 1 to 31.');
    }
    if ((financeCapabilities ?? const {}).any((c) => !kCapabilities.contains(c))
        || (managerCapabilities ?? const {}).any((c) => !kCapabilities.contains(c))
        || {...?financeBlocked, ...?managerBlocked}.any((c) => !kBlockable.contains(c))) {
      throw ArgumentError('Unknown capability.');
    }
    return repo.updatePolicy(
      policy.copyWith(
        requiredApprovers: requiredApprovers,
        payday: payday,
        clearPayday: clearPayday,
        defaultDueDay: defaultDueDay,
        financeCapabilities: financeCapabilities,
        managerCapabilities: managerCapabilities,
        financeBlocked: financeBlocked,
        managerBlocked: managerBlocked,
      ),
      summary: summary,
    );
  }

  /// Whether any hat the current person wears holds [capability] — the
  /// matrix for finance, always true for an owner. Every
  /// write path below checks this instead of the old blanket `role.canWrite`,
  /// so Admin's
  /// matrix is what actually decides, not a hard-coded role check.
  bool can(String capability) => myRoles.any((r) => policy.grants(r, capability));

  /// Whether the page with this navigation label is open to them.
  bool canOpen(String label) {
    final control = pageControlFor(label);
    return control == null || can(control);
  }

  /// What a tenant already owed is stored as an invoice, and the rules ask
  /// for that permission as well.
  bool get canAddOpeningBalance => can('leases-edit') && can('invoices-issue');

  /// Salaries and pay runs, wherever they would be shown.
  bool get canSeePayroll => can('page-payroll');
  bool get canSeeAudit => can('page-members');

  /// A backup with a part missing would look complete, so it needs both of
  /// the private pages as well as the permission itself.
  bool get canBackUp => can('backup') && canSeePayroll && canSeeAudit;

  /// Ethiopian TINs and VAT registration numbers are both 10 digits.
  static bool _isTaxNumber(String v) => RegExp(r'^\d{10}$').hasMatch(v);

  // ── Accounts, transfers and bank checks ─────────────────────────────────

  Account? accountById(String id) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// The account's name for a summary line: "Current · [Bank]".
  String accountName(String id) {
    final a = accountById(id);
    return a == null ? id : [a.type.label, if (a.bankName.trim().isNotEmpty) a.bankName.trim()].join(' · ');
  }

  /// Opening balances are the figures as they stood on the go-live date, so
  /// only movements after it count towards a balance.
  DateTime? get _since => building?.goLiveDate;

  Santim balanceFor(String accountId, {DateTime? asOf}) {
    final a = accountById(accountId);
    if (a == null) return 0;
    return accountBalance(
      account: a,
      payments: payments,
      expenses: expenses,
      transfers: transfers,
      since: _since,
      asOf: asOf,
    );
  }

  /// What every account holds together — the "in both" figure on the cards.
  Santim get totalInAccounts =>
      accounts.fold<int>(0, (sum, a) => sum + balanceFor(a.id));

  List<AccountMovement> movementsFor(String accountId) {
    final a = accountById(accountId);
    if (a == null) return const [];
    return accountMovements(
      account: a,
      payments: payments,
      expenses: expenses,
      transfers: transfers,
      reconciliations: checks,
      accountName: accountName,
      describePayment: (p) {
        final u = unit(p.unitId);
        final tenant = activeLeaseFor(p.unitId)?.tenantName;
        final who = [if (u != null) u.label, if (tenant != null) tenant].join(' ');
        return '${p.isReversal ? 'Reversed payment' : 'Rent'}${who.isEmpty ? '' : ' · $who'}';
      },
      since: _since,
    );
  }

  /// The most recent bank check on an account, or null.
  Reconciliation? lastCheckFor(String accountId) {
    Reconciliation? latest;
    for (final c in checks.where((c) => c.accountId == accountId)) {
      if (latest == null || c.checkedOn.isAfter(latest.checkedOn)) latest = c;
    }
    return latest;
  }

  Santim monthInFor(String accountId) {
    final a = accountById(accountId);
    if (a == null) return 0;
    return monthIn(
      account: a,
      payments: payments,
      transfers: transfers,
      year: today.year,
      month: today.month,
    );
  }

  Santim monthOutFor(String accountId) {
    final a = accountById(accountId);
    if (a == null) return 0;
    return monthOut(
      account: a,
      expenses: expenses,
      payments: payments,
      transfers: transfers,
      year: today.year,
      month: today.month,
    );
  }

  void _requireAccount(String id) {
    if (accountById(id) == null) {
      throw ArgumentError('Choose which account this money moved through.');
    }
  }

  /// Creates or edits an account. Configuration, gated by the 'settings'
  /// capability — an owner always has it, finance only if the matrix
  /// grants it.
  Future<void> saveAccount(Account account, {required bool isNew}) {
    _require(can('accounts-edit'));
    final problem = account.problem;
    if (problem != null) throw ArgumentError(problem);
    if (isNew && building?.goLiveDate == null) {
      throw ArgumentError('Set the building\'s start date first — an opening balance needs a day to be true on.');
    }
    if (isNew && accountById(account.id) != null) {
      throw ArgumentError('There is already an account with that name.');
    }
    // The balance on the start date is part of the sealed opening position.
    final before = accountById(account.id)?.openingBalance ?? 0;
    if ((seal?.sealed ?? false) && account.openingBalance != before) {
      throw ArgumentError('The opening position is sealed. Record a correction as '
          'a transfer or an entry, not by changing what the account held on the '
          'start date.');
    }
    return repo.saveAccount(
      account,
      summary: isNew
          ? 'added ${account.type.label.toLowerCase()} account ${account.subtitle}, '
              'opening balance ${Money.format(account.openingBalance)}'
          : 'changed account ${account.subtitle}'
              '${account.earmarks.isEmpty ? '' : ', ${account.earmarks.length} set aside'}',
    );
  }

  /// Moves money between two of the building's own accounts.
  Future<void> recordTransfer({
    required String fromAccountId,
    required String toAccountId,
    required Santim amount,
    required String reason,
    required DateTime movedOn,
  }) {
    _require(can('transfers-enter'));
    _requireOpen(movedOn, 'a transfer');
    _requireAccount(fromAccountId);
    _requireAccount(toAccountId);
    final threshold = building?.approvalThreshold ?? 0;
    final needsApproval = amount >= threshold;
    if (needsApproval && approvalsRequired(amount, threshold, requiredApprovers: policy.requiredApprovers) > ownerCount) {
      throw ArgumentError('Moving ${Money.format(amount)} needs '
          '${approvalsRequired(amount, threshold, requiredApprovers: policy.requiredApprovers)} owners and the building has $ownerCount. '
          'Invite another owner from Members & Audit.');
    }
    var t = Transfer(
      id: repo.newId(),
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      amount: amount,
      reason: reason.trim(),
      movedOn: movedOn,
      recordedBy: repo.currentUid,
      recordedByName: repo.currentName,
      status: needsApproval ? TransferStatus.pending : TransferStatus.approved,
      recordedAt: today,
    );
    if (needsApproval && canApprove) {
      t = t.approvedBy(
        uid: repo.currentUid,
        name: repo.currentName,
        at: today,
        threshold: threshold,
        requiredApprovers: policy.requiredApprovers,
      );
    }
    final problem = t.problem;
    if (problem != null) throw ArgumentError(problem);
    return repo
        .recordTransfer(
          t,
          summary: 'moved ${Money.format(amount)} from ${accountName(fromAccountId)} '
              'to ${accountName(toAccountId)} — "${t.reason}"'
              '${t.status == TransferStatus.pending ? ', waiting for more owners' : ''}',
        )
        .then((_) async {
      if (t.status == TransferStatus.pending) {
        await _tell(PushKind.transferApproval, t.id);
      }
    });
  }

  /// Records what the bank statement said, and the gap against the ledger.
  /// Never moves money.
  Future<void> recordReconciliation({
    required String accountId,
    required Santim bankSays,
    required DateTime checkedOn,
    String note = '',
  }) {
    _require(can('bank-check'));
    _requireAccount(accountId);
    final ledgerSaid = balanceFor(accountId, asOf: checkedOn);
    final check = Reconciliation(
      id: repo.newId(),
      accountId: accountId,
      bankSays: bankSays,
      ledgerSaid: ledgerSaid,
      checkedOn: checkedOn,
      note: note.trim(),
      checkedBy: repo.currentUid,
      checkedByName: repo.currentName,
      checkedAt: today,
    );
    return repo.recordReconciliation(
      check,
      summary: 'checked ${accountName(accountId)} against the bank: statement '
          '${Money.format(bankSays)}, ledger ${Money.format(ledgerSaid)}, '
          '${check.matches ? 'no gap' : 'gap ${Money.signed(check.gap)}'}'
          '${check.note.isEmpty ? '' : ' — "${check.note}"'}',
    );
  }

  // ── Staff and payroll ───────────────────────────────────────────────────

  /// Who is on the payroll today.
  List<Staff> get activeStaff => staff.where((p) => p.isActiveOn(today)).toList();

  /// Adds or edits somebody on the payroll. Gated by the 'payroll'
  /// capability.
  Future<void> saveStaff(Staff person, {required bool isNew}) {
    _require(can('staff-edit'));
    final problem = person.problem;
    if (problem != null) throw ArgumentError(problem);
    return repo.saveStaff(
      person,
      summary: isNew
          ? 'added ${person.name} to the payroll as ${person.role}, '
              '${Money.format(person.monthlyGross)} a month'
          : 'changed ${person.name}: ${person.role}, '
              '${Money.format(person.monthlyGross)} a month'
              '${person.endedOn == null ? '' : ', left'}',
    );
  }

  PayRun? payRunFor(int year, int month) {
    final id = PayRun.idFor(year, month);
    for (final r in payRuns) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// What the month's payroll would come to, at today's salaries and rates.
  /// Nothing is stored until it is sealed.
  List<PayLine> draftPayRun(int year, int month) =>
      payLinesFor(staff: staff, year: year, month: month, rules: rules);

  /// Why this month cannot be run, or null when it can.
  String? payRunProblemFor(int year, int month) => payRunProblem(
        lines: draftPayRun(year, month),
        alreadyRun: payRunFor(year, month) != null,
        // Payday defaults to the month's last day; Admin may set a fixed
        // day of the month instead, so that day counts as over there.
        monthIsOver: policy.payday != null
            ? !DateTime(year, month, policy.payday!).isAfter(dateOnly(today))
            : !DateTime(year, month + 1, 0).isAfter(dateOnly(today)),
      );

  /// Freezes the month's payroll. Gated by the 'payroll' capability, and
  /// only once — the document id is the month.
  Future<void> sealPayRun(int year, int month) {
    _require(can('payruns-run'));
    final problem = payRunProblemFor(year, month);
    if (problem != null) throw ArgumentError(problem);
    final lines = draftPayRun(year, month);
    final run = PayRun(
      id: PayRun.idFor(year, month),
      year: year,
      month: month,
      lines: lines,
      sealedBy: repo.currentUid,
      sealedByName: repo.currentName,
      sealedAt: today,
    );
    return repo.sealPayRun(
      run,
      summary: 'sealed the ${monthName3(month)} $year pay run: ${lines.length} staff, '
          '${Money.format(run.gross)} gross, ${Money.format(run.incomeTax)} income tax, '
          '${Money.format(run.pensionTotal)} pension, ${Money.format(run.takeHome)} paid out',
    );
  }

  /// Which of the three payments a "paid over" record is about.
  Future<void> recordPayOver(
    PayRun run,
    PayOverKind kind, {
    required String receiptNo,
  }) {
    _require(can('payruns-run'));
    final receipt = receiptNo.trim();
    if (receipt.isEmpty) {
      throw ArgumentError('Enter the receipt number — it is what proves this was paid.');
    }
    final over = PayOver(at: today, receiptNo: receipt);
    final next = PayRun(
      id: run.id,
      year: run.year,
      month: run.month,
      lines: run.lines,
      sealedBy: run.sealedBy,
      sealedByName: run.sealedByName,
      sealedAt: run.sealedAt,
      salariesPaid: kind == PayOverKind.salaries ? over : run.salariesPaid,
      taxPaid: kind == PayOverKind.tax ? over : run.taxPaid,
      pensionPaid: kind == PayOverKind.pension ? over : run.pensionPaid,
    );
    return repo.recordPayOver(
      next,
      kind,
      summary: '${kind.label} for ${monthName3(run.month)} ${run.year} paid, '
          'receipt $receipt',
    );
  }

  // ── Shareholders ────────────────────────────────────────────────────────

  /// Transfers still waiting on owners, most recent first.
  List<Transfer> get pendingTransfers =>
      transfers.where((t) => t.status == TransferStatus.pending).toList();

  int approvalsStillNeededForTransfer(Transfer t) {
    if (t.status != TransferStatus.pending) return 0;
    final need = approvalsRequired(t.amount, building?.approvalThreshold ?? 0,
        requiredApprovers: policy.requiredApprovers);
    final short = need - t.approvals.length;
    return short < 0 ? 0 : short;
  }

  bool hasApprovedTransfer(Transfer t) => t.approvals.containsKey(repo.currentUid);

  /// One owner's decision on a pending transfer. Same shape as
  /// [decideExpense]: two owners to move it, one to stop it.
  Future<void> decideTransfer(Transfer t, {required bool approve}) {
    _require(canApprove);
    _requireOpen(t.movedOn, 'a decision on this transfer');
    if (t.status != TransferStatus.pending) {
      throw StateError('This transfer has already been decided.');
    }
    final name = repo.currentName;
    final where = '${Money.format(t.amount)} from ${accountName(t.fromAccountId)} '
        'to ${accountName(t.toAccountId)}';
    if (!approve) {
      return repo.decideTransfer(
        t.rejectedBy(uid: repo.currentUid, name: name, at: today),
        summary: 'rejected moving $where — "${t.reason}"',
      );
    }
    if (hasApprovedTransfer(t)) {
      throw StateError('You have already approved this. It needs a different owner.');
    }
    final threshold = building?.approvalThreshold ?? 0;
    final requiredApprovers = policy.requiredApprovers;
    final next = t.approvedBy(
        uid: repo.currentUid, name: name, at: today, threshold: threshold, requiredApprovers: requiredApprovers);
    final need = approvalsRequired(t.amount, threshold, requiredApprovers: requiredApprovers);
    return repo.decideTransfer(
      next,
      summary: next.status == TransferStatus.approved
          ? 'approved moving $where — "${t.reason}"'
          : 'approved moving $where — ${next.approvals.length} of $need owners, '
              'waiting for another',
    );
  }

  /// Replaces the share list. Owners only, and refused unless the shares make
  /// exactly 100% — see [sharesProblem].
  Future<void> setShares(List<Share> next) {
    _require(canManage);
    final problem = sharesProblem(next, members: members);
    if (problem != null) throw ArgumentError(problem);
    final summary = next.isEmpty
        ? 'cleared the shareholder list'
        : 'set shares: ${next.map((s) => '${nameFor(s.uid)} ${formatBps(s.bps)}').join(', ')}';
    return repo.updateShares(next, summary: summary);
  }

  /// A member's name, or their uid when they are no longer a member.
  String nameFor(String uid) =>
      members.where((m) => m.uid == uid).firstOrNull?.name ?? uid;

  /// Each shareholder's part of [net], in the order the shares were entered.
  /// Empty when no shares are set or they don't make 100%.
  List<ShareOf> sharesOf(Santim net) => splitNet(net, building?.shares ?? const []);

  /// What the Overview's "Five Shares" card divides: this month's net cash
  /// before profit tax.
  Santim get netThisMonthBeforeProfitTax => thisMonth.net;

  /// Saves custom rates, or (null) returns to the built-in law.
  Future<void> setTaxRules(TaxRules? next) {
    _require(canManage);
    if (next == null) {
      return repo.updateSettings(resetTaxRules: true, summary: 'reset tax rates to ${TaxRules.ethiopia2025.label}');
    }
    final problem = next.problem;
    if (problem != null) throw ArgumentError(problem);
    return repo.updateSettings(
      taxRules: next.copyWith(label: next.label.trim().isEmpty ? 'Custom rates' : next.label.trim()),
      summary: 'changed tax rates: company ${next.companyRentalRate / 100}%, VAT ${next.vatRate / 100}%, '
          '${next.individualRentalBrackets.length} individual brackets',
    );
  }

  // ── Deadlines ───────────────────────────────────────────────────────────

  /// Open deadlines, soonest first (overdue ones lead).
  List<Deadline> get openDeadlines => deadlines.where((d) => !d.done).toList();

  /// Open deadlines due within [days] (or already past).
  List<Deadline> deadlinesWithin(int days) => openDeadlines.where((d) => d.daysLeft(today) <= days).toList();

  Future<void> saveDeadline({
    Deadline? existing,
    required String title,
    required DateTime dueDate,
    Santim? amount,
    String note = '',
  }) {
    _require(can('deadlines-edit'));
    if (title.trim().isEmpty) throw ArgumentError('Say what is due.');
    final d = existing == null
        ? Deadline(
            id: repo.newId(),
            title: title.trim(),
            dueDate: dueDate,
            amount: amount,
            note: note.trim(),
            createdByName: repo.currentName,
          )
        : existing.copyWith(title: title.trim(), dueDate: dueDate, amount: amount, clearAmount: amount == null, note: note.trim());
    return repo.saveDeadline(
      d,
      summary: '${existing == null ? 'added' : 'updated'} the deadline "${d.title}" '
          '(${monthName3(d.dueDate.month)} ${d.dueDate.day}, ${d.dueDate.year})',
    );
  }

  Future<void> markDeadlineDone(Deadline d, {bool done = true}) {
    _require(can('deadlines-edit'));
    if (d.isPropertyTax) {
      if (done) throw ArgumentError('Property tax is marked paid with its receipt number.');
      return repo.saveDeadline(d.copyWith(done: false, receiptNo: ''), summary: 'reopened: "${d.title}"');
    }
    return repo.saveDeadline(
      d.copyWith(done: done, doneAt: done ? today : null),
      summary: '${done ? 'marked done' : 'reopened'}: "${d.title}"',
    );
  }

  // ── Property tax ────────────────────────────────────────────────────────

  /// The property tax still to be paid, earliest year first — or null when
  /// nobody has entered one. The app never supplies the date or the amount.
  Deadline? get propertyTaxDue => openDeadlines.where((d) => d.isPropertyTax).firstOrNull;

  /// The last one paid, with its receipt.
  Deadline? get propertyTaxPaid => deadlines.where((d) => d.isPropertyTax && d.done).lastOrNull;

  /// Sets what the building pays and when, for the year still owed.
  Future<void> savePropertyTax({required Santim amount, required DateTime dueDate}) {
    _require(can('deadlines-edit'));
    if (amount <= 0) throw ArgumentError('Enter how much property tax is due.');
    final due = propertyTaxDue;
    final day = dateOnly(dueDate);
    final d = due?.copyWith(amount: amount, dueDate: day) ??
        Deadline(
          id: _freePropertyTaxId(EthiopianDate.fromGregorian(day).year),
          title: 'Property tax',
          dueDate: day,
          amount: amount,
          createdByName: repo.currentName,
          kind: DeadlineKind.propertyTax,
        );
    return repo.saveDeadline(
      d,
      summary: 'set the yearly property tax to ${Money.format(amount)}, '
          'due ${monthName3(day.month)} ${day.day}, ${day.year}',
    );
  }

  /// Records that [d] was paid to the government, and puts next year's in
  /// its place: the same amount, on the same Ethiopian date.
  Future<void> markPropertyTaxPaid(Deadline d, {required String receiptNo}) async {
    _require(can('deadlines-edit'));
    final receipt = receiptNo.trim();
    if (receipt.isEmpty) throw ArgumentError('Enter the receipt number from the government office.');
    if (d.done) throw ArgumentError('That year is already marked paid.');
    // Next year's goes in first, under an id worked out from this one: if
    // the second write fails, trying again repeats it rather than adding a
    // second. One already there may have been edited, so it is left alone.
    final nextId = _propertyTaxId((_propertyTaxYear(d.id) ?? EthiopianDate.fromGregorian(d.dueDate).year) + 1);
    if (!deadlines.any((x) => x.id == nextId)) {
      final next = sameEthiopianDayNextYear(d.dueDate);
      await repo.saveDeadline(
        Deadline(
          id: nextId,
          title: d.title,
          dueDate: next,
          amount: d.amount,
          note: d.note,
          createdByName: repo.currentName,
          kind: DeadlineKind.propertyTax,
        ),
        summary: 'added next year\'s property tax, due ${monthName3(next.month)} ${next.day}, ${next.year}',
      );
    }
    await repo.saveDeadline(
      d.copyWith(done: true, doneAt: today, receiptNo: receipt),
      summary: 'paid the property tax${d.amount == null ? '' : ' of ${Money.format(d.amount!)}'} (receipt $receipt)',
    );
  }

  static String _propertyTaxId(int year) => 'property-tax-$year';
  static int? _propertyTaxYear(String id) => int.tryParse(id.split('-').last);

  /// [year], or the first after it with no property tax of its own — a paid
  /// year must never be written over.
  String _freePropertyTaxId(int year) {
    var y = year;
    while (deadlines.any((d) => d.id == _propertyTaxId(y))) {
      y++;
    }
    return _propertyTaxId(y);
  }

  Future<void> deleteDeadline(Deadline d) {
    _require(can('deadlines-edit'));
    return repo.deleteDeadline(d);
  }

  // ── Closing months ──────────────────────────────────────────────────────

  DateTime? get closedThrough => building?.closedThrough;

  bool isClosed(DateTime day) => building?.isClosed(day) ?? false;

  /// Closes every month up to and including [year]/[month]. Only months
  /// that have ended can be closed.
  Future<void> closeMonth(int year, int month) {
    _require(canManage);
    final lastDay = DateTime(year, month + 1, 0);
    if (!lastDay.isBefore(DateTime(today.year, today.month, today.day))) {
      throw ArgumentError('${monthName3(month)} $year has not ended yet');
    }
    final pending = expenses.where((e) => e.status == ExpenseStatus.pending && !e.spentOn.isAfter(lastDay)).length;
    if (pending > 0) {
      throw ArgumentError('Decide the $pending pending expense${pending == 1 ? '' : 's'} in or before ${monthName3(month)} first');
    }
    return repo.setClosedThrough(lastDay, summary: 'closed the books through ${monthName3(month)} $year');
  }

  /// Reopens the latest closed month (one at a time, so it is deliberate).
  Future<void> reopenLastMonth() {
    _require(canManage);
    final c = closedThrough;
    if (c == null) return Future.value();
    // Earlier months stay closed; only the latest one opens.
    final previous = DateTime(c.year, c.month, 0);
    return repo.setClosedThrough(previous, summary: 'reopened ${monthName3(c.month)} ${c.year}');
  }

  void _requireOpen(DateTime day, String what) {
    final c = closedThrough;
    if (c != null && isClosed(day)) {
      throw ArgumentError('The books are closed through ${monthName3(c.month)} ${c.day}, ${c.year} — '
          'an owner must reopen that month before $what dated ${monthName3(day.month)} ${day.day} can be recorded.');
    }
  }

  void _require(bool allowed) {
    if (!allowed) {
      throw StateError('Your role (${me?.roleLabel ?? 'no role loaded'}) cannot do this');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final feed in _private) {
      feed.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

String monthName3(int m) =>
    const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1];

class ImportCheck {
  const ImportCheck(this.row, this.unit, this.problem);
  final ImportRow row;
  final Unit? unit;
  final String? problem;
  bool get ok => problem == null && unit != null;
}

/// A stream that runs only while [open] says so.
class _PrivateFeed {
  _PrivateFeed({required this.open, required this.listen, required this.clear});
  final bool Function() open;
  final StreamSubscription<Object?> Function(void Function(Object) onError) listen;
  final void Function() clear;
  StreamSubscription<Object?>? _sub;

  void sync({required void Function(Object) onError}) {
    if (open()) {
      _sub ??= listen(onError);
    } else if (_sub != null) {
      cancel();
      clear();
    }
  }

  void cancel() {
    _sub?.cancel();
    _sub = null;
  }
}
