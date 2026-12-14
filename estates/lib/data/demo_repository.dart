import 'dart:async';

import '../domain/accounts.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/invoice_generator.dart';
import '../domain/payroll.dart';
import '../domain/tax_rules.dart';
import '../domain/unit_plan.dart';
import '../models/account.dart';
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
import '../models/money.dart';
import '../models/pay_run.dart';
import '../models/opening_seal.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
import '../models/staff.dart';
import '../models/transfer.dart';
import '../models/unit.dart';
import 'estates_repository.dart';

/// In-memory building with SAMPLE data, mirroring the design canvas.
///
/// Lets the app run (and every screen be checked) before Firebase is set up.
/// Nothing is saved: restarting the app resets the sample building.
class DemoEstatesRepository implements EstatesRepository {
  DemoEstatesRepository({DateTime? today}) {
    _seed(today ?? DateTime.now());
  }

  @override
  bool get isDemo => true;

  @override
  String get buildingId => 'demo';

  /// Demo only: who the app is acting as. Change it to see the screens as a
  /// stakeholder or finance member — `Members & Audit` does exactly that when
  /// a row is tapped, which is the only way anyone finds it.
  @override
  String currentUid = 'tizita';

  @override
  String get currentName =>
      _members.items.firstWhere((m) => m.uid == currentUid, orElse: () => _members.items.first).name;

  final _building = _Table<Building>([]);
  final _members = _Table<Member>([]);
  final _units = _Table<Unit>([]);
  final _leases = _Table<Lease>([]);
  final _invoices = _Table<Invoice>([]);
  final _payments = _Table<Payment>([]);
  final _expenses = _Table<Expense>([]);
  final _audit = _Table<AuditEntry>([]);
  final _deadlines = _Table<Deadline>([]);
  final _accounts = _Table<Account>([]);
  final _transfers = _Table<Transfer>([]);
  final _checks = _Table<Reconciliation>([]);
  final _staff = _Table<Staff>([]);
  final _payRuns = _Table<PayRun>([]);
  final _seal = _Table<OpeningSeal>([]);
  final _policy = _Table<BuildingPolicy>([]);
  int _seq = 0;

  @override
  String newId() => 'demo${++_seq}';

  @override
  Stream<String> get syncErrors => const Stream<String>.empty();

  void _log(AuditKind kind, String summary, String ref, {DateTime? at, String? uid}) {
    final actor = _members.items.firstWhere((m) => m.uid == (uid ?? currentUid));
    _audit.put([
      AuditEntry(
        id: newId(),
        at: at ?? DateTime.now(),
        actorUid: actor.uid,
        actorName: actor.name,
        kind: kind,
        summary: summary,
        ref: ref,
      ),
      ..._audit.items,
    ]);
  }

  // ── Reads ───────────────────────────────────────────────────────────────

  @override
  Stream<Building?> watchBuilding() =>
      _building.watch().map((l) => l.isEmpty ? null : l.first);
  @override
  Stream<List<Member>> watchMembers() => _members.watch();
  @override
  Stream<List<Unit>> watchUnits() => _units.watch();
  @override
  Stream<List<Lease>> watchLeases() => _leases.watch();
  @override
  Stream<List<Invoice>> watchInvoices() => _invoices.watch();
  @override
  Stream<List<Payment>> watchPayments() => _payments.watch();
  @override
  Stream<List<Expense>> watchExpenses() => _expenses.watch();
  @override
  Stream<List<AuditEntry>> watchAudit() => _audit.watch();
  @override
  Stream<List<Deadline>> watchDeadlines() => _deadlines.watch();
  @override
  Stream<List<Account>> watchAccounts() => _accounts.watch();
  @override
  Stream<List<Transfer>> watchTransfers() => _transfers.watch();
  @override
  Stream<List<Reconciliation>> watchReconciliations() => _checks.watch();
  @override
  Stream<List<Staff>> watchStaff() => _staff.watch();
  @override
  Stream<OpeningSeal?> watchSeal() => _seal.watch().map((l) => l.isEmpty ? null : l.first);
  @override
  Stream<BuildingPolicy?> watchPolicy() => _policy.watch().map((l) => l.isEmpty ? null : l.first);
  @override
  Stream<List<PayRun>> watchPayRuns() => _payRuns.watch();

  // ── Writes ──────────────────────────────────────────────────────────────

  @override
  Future<void> issueInvoices(List<Invoice> invoices, {required String summary}) async {
    if (invoices.isEmpty) return;
    final existing = {for (final i in _invoices.items) i.id};
    _invoices.put([..._invoices.items, ...invoices.where((i) => !existing.contains(i.id))]);
    _log(AuditKind.invoice, summary, 'invoices');
  }

  @override
  Future<void> recordPayment(Payment payment, {required String summary}) async {
    _payments.put([payment, ..._payments.items]);
    _log(payment.isReversal ? AuditKind.reversal : AuditKind.payment, summary, 'payments/${payment.id}');
  }

  @override
  Future<void> reversePayment(Payment original, {required String reason}) {
    final now = DateTime.now();
    return recordPayment(
      Payment(
        id: newId(),
        unitId: original.unitId,
        accountId: original.accountId,
        allocations: original.allocations.map((k, v) => MapEntry(k, -v)),
        amount: -original.amount,
        method: original.method,
        reference: original.reference,
        receivedOn: now,
        recordedBy: currentUid,
        recordedByName: currentName,
        recordedAt: now,
        reversesPaymentId: original.id,
        note: reason,
      ),
      summary: 'reversed payment ${Money.signed(original.amount)} — "$reason". Original entry kept.',
    );
  }

  @override
  Future<void> addExpense(Expense expense) async {
    _expenses.put([expense, ..._expenses.items]);
    _log(
      AuditKind.expense,
      'added expense "${expense.title}" −${Money.format(expense.amount)}'
      '${expense.status == ExpenseStatus.pending ? ', sent for approval' : ''}',
      'expenses/${expense.id}',
    );
  }

  @override
  Future<void> decideExpense(Expense decided, {required String summary}) async {
    _expenses.put([for (final e in _expenses.items) e.id == decided.id ? decided : e]);
    _log(AuditKind.approval, summary, 'expenses/${decided.id}');
  }

  @override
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
  }) async {
    _building.put([
      _building.items.first.copyWith(
        name: name,
        city: city,
        tin: tin,
        vatNumber: vatNumber,
        goLiveDate: goLiveDate,
        vatRegistered: vatRegistered,
        approvalThreshold: approvalThreshold,
        taxRules: taxRules,
        defaultTaxRules: resetTaxRules,
      ),
    ]);
    _log(AuditKind.setting, summary, 'buildings/demo');
  }

  @override
  Future<void> updatePolicy(BuildingPolicy policy, {required String summary}) async {
    _policy.put([policy]);
    _log(AuditKind.setting, summary, 'policy/approvals');
  }

  @override
  Future<void> saveDeadline(Deadline deadline, {required String summary}) async {
    final exists = _deadlines.items.any((d) => d.id == deadline.id);
    _deadlines.put(exists ? [for (final d in _deadlines.items) d.id == deadline.id ? deadline : d] : [..._deadlines.items, deadline]);
    _log(AuditKind.setting, summary, 'deadlines/${deadline.id}');
  }

  @override
  Future<void> deleteDeadline(Deadline deadline) async {
    _deadlines.put([for (final d in _deadlines.items) if (d.id != deadline.id) d]);
    _log(AuditKind.setting, 'removed the deadline "${deadline.title}"', 'deadlines/${deadline.id}');
  }

  @override
  Future<void> sealOpening(OpeningSeal seal, {required String summary}) async {
    _seal.put([seal]);
    _log(AuditKind.seal, summary, 'seal/opening');
  }

  @override
  Future<void> setClosedThrough(DateTime? lastDay, {required String summary}) async {
    final b = _building.items.first;
    _building.put([lastDay == null ? b.copyWith(reopenAll: true) : b.copyWith(closedThrough: lastDay)]);
    _log(AuditKind.setting, summary, 'buildings/demo');
  }

  @override
  Future<void> updateOwnership(OwnershipType type, List<CoOwner> coOwners) async {
    _building.put([_building.items.first.copyWith(ownership: type, coOwners: coOwners)]);
    _log(AuditKind.setting, 'set ownership to ${type.name}', 'buildings/demo');
  }

  @override
  Future<void> updateShares(List<Share> shares, {required String summary}) async {
    _building.put([_building.items.first.copyWith(shares: shares)]);
    _log(AuditKind.setting, summary, 'buildings/demo');
  }

  @override
  Future<void> saveAccount(Account account, {required String summary}) async {
    final exists = _accounts.items.any((a) => a.id == account.id);
    _accounts.put(exists
        ? [for (final a in _accounts.items) a.id == account.id ? account : a]
        : [..._accounts.items, account]);
    _log(AuditKind.setting, summary, 'accounts/${account.id}');
  }

  @override
  Future<void> recordTransfer(Transfer transfer, {required String summary}) async {
    _transfers.put([transfer, ..._transfers.items]);
    _log(AuditKind.transfer, summary, 'transfers/${transfer.id}');
  }

  @override
  Future<void> decideTransfer(Transfer decided, {required String summary}) async {
    _transfers.put([for (final t in _transfers.items) t.id == decided.id ? decided : t]);
    _log(AuditKind.approval, summary, 'transfers/${decided.id}');
  }

  @override
  Future<void> recordReconciliation(Reconciliation check, {required String summary}) async {
    _checks.put([check, ..._checks.items]);
    _log(AuditKind.reconciliation, summary, 'reconciliations/${check.id}');
  }

  @override
  Future<void> saveStaff(Staff person, {required String summary}) async {
    final exists = _staff.items.any((p) => p.id == person.id);
    _staff.put(exists
        ? [for (final p in _staff.items) p.id == person.id ? person : p]
        : [..._staff.items, person]);
    _log(AuditKind.setting, summary, 'staff/${person.id}');
  }

  @override
  Future<void> sealPayRun(PayRun run, {required String summary}) async {
    _payRuns.put([run, ..._payRuns.items]);
    _log(AuditKind.payroll, summary, 'payruns/${run.id}');
  }

  @override
  Future<void> recordPayOver(PayRun run, PayOverKind kind, {required String summary}) async {
    _payRuns.put([for (final r in _payRuns.items) r.id == run.id ? run : r]);
    _log(AuditKind.payroll, summary, 'payruns/${run.id}');
  }

  @override
  Future<void> saveUnit(Unit unit, {required String summary}) async {
    final exists = _units.items.any((u) => u.id == unit.id);
    _units.put(exists ? [for (final u in _units.items) u.id == unit.id ? unit : u] : [..._units.items, unit]);
    _log(AuditKind.setting, summary, 'units/${unit.id}');
  }

  @override
  Future<void> saveUnits(List<Unit> units, {required String summary}) async {
    if (units.isEmpty) return;
    final incoming = {for (final u in units) u.id: u};
    _units.put([
      for (final u in _units.items) incoming.remove(u.id) ?? u,
      ...incoming.values,
    ]);
    _log(AuditKind.setting, summary, 'units');
  }

  @override
  Future<void> saveLease(Lease lease, {required String summary}) async {
    final exists = _leases.items.any((l) => l.id == lease.id);
    _leases.put(exists ? [for (final l in _leases.items) l.id == lease.id ? lease : l] : [..._leases.items, lease]);
    _log(AuditKind.lease, summary, 'leases/${lease.id}');
  }

  @override
  Future<Invite> createInvite(Set<MemberRole> roles, {String note = ''}) async {
    final now = DateTime.now();
    final invite = Invite(
      code: Invite.newCode(),
      buildingId: 'demo',
      buildingName: _building.items.first.name,
      roles: roles,
      note: note.trim(),
      createdBy: currentUid,
      createdByName: currentName,
      createdAt: now,
      expiresAt: now.add(Invite.validity),
    );
    _log(AuditKind.member, 'created a ${invite.roleLabel} invite (sample — cannot be used)', 'invites/${invite.code}');
    return invite;
  }

  @override
  Future<void> changeRoles(Member member, Set<MemberRole> roles) async {
    _members.put([
      for (final m in _members.items)
        m.uid == member.uid ? Member(uid: m.uid, name: m.name, email: m.email, roles: roles, note: m.note) : m,
    ]);
    _log(AuditKind.member, 'changed ${member.name} from ${member.roleLabel} to ${rolesLabel(roles)}',
        'members/${member.uid}');
  }

  @override
  Future<void> removeMember(Member member) async {
    _members.put([for (final m in _members.items) if (m.uid != member.uid) m]);
    _log(AuditKind.member, 'removed ${member.name} (${member.roleLabel})', 'members/${member.uid}');
  }

  // ── Sample building ─────────────────────────────────────────────────────

  void _seed(DateTime today) {
    final building = Building(
      id: 'demo',
      // TAMSS, after the five people the building belongs to: Tizita, Almaz,
      // Mekides, Samuel and Sintayehu. Sample data all the same — nothing
      // here is saved, and a real building enters its own name in Admin.
      name: 'TAMSS',
      city: 'Addis Ababa',
      floorCount: 10,
      // A company, not individual co-owners — settled Dec 2026. coOwners
      // stays empty: company ownership splits profit by shares, below, and
      // never reads coOwners at all.
      ownership: OwnershipType.company,
      coOwners: const [],
      vatRegistered: true,
      approvalThreshold: Money.birr(30000),
      // A fifth each. The Overview counts the holders for its heading, so
      // this is what makes it read "The Five Shares" rather than guessing.
      shares: const [
        Share(uid: 'tizita', bps: 2000),
        Share(uid: 'mekides', bps: 2000),
        Share(uid: 'samuel', bps: 2000),
        Share(uid: 'sintayehu', bps: 2000),
        Share(uid: 'almaz', bps: 2000),
      ],
      createdBy: 'tizita',
    );
    _building.put([building]);

    // Two owners, last day of the month, due on the 1st — exactly what the
    // demo already does today, now as explicit policy rather than hard-coded
    // defaults.
    _policy.put(const [BuildingPolicy(requiredApprovers: 2, defaultDueDay: 1)]);

    // Generic placeholders: the real bank names, numbers and balances are
    // entered in Admin. Ids are readable so seeded entries can point at them.
    _accounts.put(const [
      Account(
        id: 'current',
        type: AccountType.current,
        bankName: '[Bank]',
        last4: '0000',
        purpose: 'Rent comes in here · bills go out from here',
      ),
      Account(
        id: 'savings',
        type: AccountType.savings,
        bankName: '[Bank]',
        last4: '0000',
        purpose: 'Tax reserve and major repairs',
      ),
      Account(id: 'cashbox', type: AccountType.cash, purpose: 'Small day-to-day costs'),
    ]);

    // Four owners, so the sample building can demonstrate two-owner approval
    // and the seal — one owner alone can do neither. Tizita is first because
    // the demo acts as whoever is first unless told otherwise.
    //
    // All five the building is named after own it, Almaz included; she also
    // lives in the ninth-floor tent house, which makes her a tenant of her
    // own building and is exactly how these buildings work.
    //
    // Two finance members, because the books are kept in-house by Netsanet
    // and the accounting is outsourced. The second one is a placeholder: a
    // real firm is invited through Members & Audit like anybody else.
    _members.put(const [
      Member(uid: 'tizita', name: 'Tizita', email: 'tizita@example.com', roles: {MemberRole.owner}, note: 'Opened the ledger'),
      Member(uid: 'mekides', name: 'Mekides', email: 'mekides@example.com', roles: {MemberRole.owner}),
      Member(uid: 'samuel', name: 'Samuel', email: 'samuel@example.com', roles: {MemberRole.owner}),
      Member(uid: 'sintayehu', name: 'Sintayehu', email: 'sintayehu@example.com', roles: {MemberRole.owner}),
      Member(uid: 'almaz', name: 'Almaz', email: 'almaz@example.com', roles: {MemberRole.owner}, note: 'Resident · 9-PH'),
      Member(uid: 'netsanet', name: 'Netsanet', email: 'netsanet@example.com', roles: {MemberRole.finance}, note: 'Front office'),
      Member(uid: 'accountant', name: '[Outsourced accountant]', email: 'accountant@example.com', roles: {MemberRole.finance}, note: 'External · books and filings'),
      // One read-only member, so the role the whole app is arranged around can
      // actually be looked at: tap this row in Members & Audit and every
      // button that writes anything disappears. A placeholder name, like the
      // accountant — a real stakeholder is invited, not seeded. Holds no
      // share, which is correct: sharesProblem() requires a shareholder to be
      // an owner, so the five twentieths are untouched.
      Member(uid: 'stakeholder', name: '[Stakeholder]', email: 'stakeholder@example.com', roles: {MemberRole.stakeholder}, note: 'Read-only · sees the numbers, changes nothing'),
    ]);

    // The building the design was drawn for, expanded from the SAME preset the
    // setup wizard and Admin apply — so the sample building can never drift
    // from the real one: B of parking, 3 ground-floor offices, an office on 1,
    // 4 apartments each on 2–8, the penthouse on 9, the roof terrace on 10.
    // The ninth floor is Almaz's tent house. Only the description is changed:
    // the id stays `9-PH` and the type stays `penthouse`, so the seed still
    // expands the preset exactly and every other building is untouched.
    final units = [
      for (final u in unitsFromPlans(mixedUseBGPlus10()))
        if (u.id == '9-PH') u.copyWith(description: 'Tent house') else u,
    ];

    // SAMPLE tenants. The real ones are entered in Admin or pasted from a
    // spreadsheet; nothing here is anybody's actual tenant.
    const officeTenants = ['Nile Insurance', 'Habesha Tech', 'Abeba Pharmacy', 'Selam Trading PLC'];
    const residents = [
      'Lemlem Girma', 'Dawit Alemu', 'Hanna Tesfaye', 'Bethel Kebede', 'Yohannes Worku', 'Liya Mesfin',
      'Abel Tadesse', 'Ruth Bekele', 'Yared Sisay', 'Saron Desta', 'Kidus Fikre', 'Eden Hailu',
      'Hiwot Girma', 'Nahom Assefa', 'Tsion Bekele', 'Dagim Haile', 'Rahel Tadesse', 'Yonas Kebede',
      'Meron Alemu', 'Fitsum Desta', 'Selam Worku', 'Biruk Mesfin', 'Hana Sisay', 'Lidya Fikre',
      'Tewodros Hailu', 'Genet Assefa', 'Kalkidan Bekele', 'Natnael Girma',
    ];

    // Whoever a particular door belongs to, where the demo has somebody in
    // mind rather than taking the next name off the list.
    const namedResidents = {'9-PH': 'Almaz'};

    // Empty doors, so the floor map and the occupancy bar have something to
    // say. Every id here exists in the preset. The roof terrace is one of
    // them on purpose: floor 10 is let out for events when there are any,
    // and an empty top floor is what the occupancy bar is for.
    const vacant = {'G-03', '5-03', '8-02', '10-T'};

    // Six of the building's seven bays are let; one is free. Parking is sold
    // per bay, so a building rarely has them all taken.
    const parkingLet = 6;

    // A few leases run out soon, so the expiry banner has something to show.
    // Keyed by unit id → days from today the lease ends.
    final endsIn = <String, int>{
      'G-01': 25, // inside the 30-day window
      'G-02': 50, // inside 60
      '1-01': 85, // inside 90
      '2-01': -10, // already expired, with nothing to replace it
    };

    final leases = <Lease>[];
    final start = DateTime(today.year - 1, today.month, 1);
    var officeN = 0, residentN = 0;

    for (final unit in units) {
      if (vacant.contains(unit.id)) continue;
      if (unit.type == UnitType.parking && int.parse(unit.id.substring(1)) > parkingLet) continue;

      final String tenant;
      final int rent;
      switch (unit.type) {
        case UnitType.office:
          tenant = officeTenants[officeN % officeTenants.length];
          rent = 70000 + (officeN % 4) * 10000;
          officeN++;
        case UnitType.penthouse:
          tenant = namedResidents[unit.id] ?? residents[residentN++ % residents.length];
          rent = 65000;
        case UnitType.terrace:
          tenant = 'Rooftop Events';
          rent = 40000;
        case UnitType.parking:
          // A bay goes to somebody already in the building.
          tenant = residents[residentN++ % residents.length];
          rent = 3000;
        case UnitType.apartment:
        case UnitType.storage:
          tenant = residents[residentN++ % residents.length];
          rent = 22000 + ((unit.floor + residentN) % 3) * 2000;
      }

      final days = endsIn[unit.id];
      leases.add(Lease(
        id: 'L${unit.id}',
        unitId: unit.id,
        tenantName: tenant,
        tenantPhone: '+251 9•• ••• •${10 + leases.length % 80}',
        monthlyRent: Money.birr(rent),
        dueDay: unit.use == UnitUse.commercial ? 1 : 5,
        start: start,
        end: days == null ? null : today.add(Duration(days: days)),
        deposit: Money.birr(rent * 2),
        // Company tenants withhold tax at source; people do not.
        tenantWithholds: unit.type == UnitType.office || unit.type == UnitType.terrace,
      ));
    }
    _units.put(units);
    _leases.put(leases);

    final unitsById = {for (final u in units) u.id: u};
    final prev = DateTime(today.year, today.month - 1, 1);
    final fyStart = ethiopianFiscalYearStart(today);
    // Fills the trend chart's other four bars, but never invents a month
    // before the fiscal year began — nothing else in the demo represents a
    // prior one (no seal, no closing, no "last year" reckoning for it).
    final backfillCount =
        ((prev.year - fyStart.year) * 12 + prev.month - fyStart.month).clamp(0, 4);
    final months = [
      for (var i = backfillCount; i >= 1; i--) DateTime(prev.year, prev.month - i),
      prev,
      DateTime(today.year, today.month),
    ];
    final invoices = <Invoice>[
      for (final m in months)
        ...invoicesForMonth(
          year: m.year,
          month: m.month,
          building: building,
          leases: leases,
          unitsById: unitsById,
          existingInvoiceIds: const {},
          issuedAt: m,
        ),
    ];
    _invoices.put(invoices);

    // Every past month (however many the fiscal year allows, plus last
    // month): all paid except two (now overdue, longer ago for the earlier
    // months) — the same two tenants every month, which is a more
    // believable story than a different reason each time. This month:
    // three in four paid, one partial. 1-01 is excluded outright, every
    // month — it is the only office or terrace lease left with an active
    // tenant (G-03 and 10-T are vacant; G-01 and G-02 are the other two
    // expiring leases), so it has to be the one that stays owing: without
    // it, nothing in the seed demonstrates a tenant actually withholding
    // tax on a payment.
    final payments = <Payment>[];
    var n = 0;
    for (final inv in invoices) {
      n++;
      final isPast = !(inv.month == today.month && inv.year == today.year);
      Santim amount;
      if (isPast) {
        if (inv.unitLabel == '3-02' || inv.unitLabel == '8-04' || inv.unitLabel == '1-01') continue;
        amount = inv.total;
      } else {
        if (n % 4 == 0 || inv.unitLabel == '3-02' || inv.unitLabel == '8-04' || inv.unitLabel == '1-01') continue;
        amount = n % 9 == 0 ? inv.total ~/ 2 : inv.total;
      }
      final day = inv.dueDate.isAfter(today) ? today : inv.dueDate;
      payments.add(Payment(
        id: 'seed$n',
        unitId: inv.unitId,
        accountId: n % 3 == 0 ? 'cashbox' : 'current',
        allocations: {inv.id: amount},
        amount: amount,
        method: n % 3 == 0 ? PaymentMethod.telebirr : PaymentMethod.bank,
        reference: 'FT${inv.year % 100}${(300 + n).toString()}',
        receivedOn: day,
        recordedBy: 'netsanet',
        recordedByName: 'Netsanet',
        recordedAt: day,
      ));
    }
    payments.sort((a, b) => b.receivedOn.compareTo(a.receivedOn));
    _payments.put(payments);

    DateTime on(int d) => DateTime(today.year, today.month, d > today.day ? today.day : d);
    Expense exp(String id, String title, ExpenseCategory c, int birr, int day,
            {ExpenseStatus status = ExpenseStatus.approved, int? floor, String from = 'current', int vat = 0}) =>
        Expense(
          id: id,
          title: title,
          category: c,
          amount: Money.birr(birr),
          inputVat: Money.birr(vat),
          floor: floor,
          accountId: from,
          spentOn: on(day),
          status: status,
          createdBy: 'netsanet',
          createdByName: 'Netsanet',
          createdAt: on(day),
          decidedBy: status == ExpenseStatus.pending ? null : 'tizita',
          decidedByName: status == ExpenseStatus.pending ? null : 'Tizita',
          decidedAt: status == ExpenseStatus.pending ? null : on(day),
        );
    _expenses.put([
      exp('e1', 'Water pump replacement', ExpenseCategory.repairs, 46000, 29, status: ExpenseStatus.pending, vat: 6000),
      exp('e2', 'Lobby repainting', ExpenseCategory.repairs, 35000, 29, status: ExpenseStatus.pending),
      exp('e3', 'Generator diesel · 200 L', ExpenseCategory.fuel, 18500, 28, from: 'cashbox'),
      exp('e4', 'Elevator quarterly service', ExpenseCategory.elevator, 42000, 26, vat: 5478),
      exp('e5', 'Electricity bill', ExpenseCategory.utilities, 51200, 20),
      exp('e6', 'Generator diesel · 200 L', ExpenseCategory.fuel, 18500, 14, from: 'cashbox'),
      exp('e7', 'Water bill', ExpenseCategory.utilities, 13700, 12, from: 'cashbox'),
      exp('e8', 'Floor 8 corridor lights', ExpenseCategory.repairs, 28500, 9, floor: 8, from: 'cashbox', vat: 3717),
      exp('e9', 'Cleaning supplies', ExpenseCategory.cleaning, 20000, 6),
      exp('e10', 'Salaries · 6 staff', ExpenseCategory.salaries, 120000, 5),
    ]);

    // A handful of expenses for every earlier month too (last month included
    // — it had none before this, which made its trend bar implausibly tall
    // next to every other month's). Same categories as this month's, amounts
    // varying a little month to month so the trend isn't flat repeats.
    Expense histExp(String id, String title, ExpenseCategory c, int birr, DateTime month, int day, {String from = 'current'}) =>
        Expense(
          id: id,
          title: title,
          category: c,
          amount: Money.birr(birr),
          accountId: from,
          spentOn: DateTime(month.year, month.month, day),
          status: ExpenseStatus.approved,
          createdBy: 'netsanet',
          createdByName: 'Netsanet',
          createdAt: DateTime(month.year, month.month, day),
          decidedBy: 'tizita',
          decidedByName: 'Tizita',
          decidedAt: DateTime(month.year, month.month, day),
        );
    final pastMonths = months.where((m) => !(m.year == today.year && m.month == today.month)).toList();
    final history = <Expense>[
      for (var i = 0; i < pastMonths.length; i++) ...[
        histExp('h${i}a', 'Electricity bill', ExpenseCategory.utilities, 48000 + i * 1500, pastMonths[i], 20),
        histExp('h${i}b', 'Generator diesel · 200 L', ExpenseCategory.fuel, 17000 + i * 800, pastMonths[i], 14, from: 'cashbox'),
        histExp('h${i}c', 'Cleaning supplies', ExpenseCategory.cleaning, 19000 + i * 400, pastMonths[i], 6),
        if (i.isEven) histExp('h${i}d', 'Minor repairs', ExpenseCategory.repairs, 15000 + i * 1000, pastMonths[i], 11),
      ],
    ];
    _expenses.put([..._expenses.items, ...history]);

    // Somebody checked the current account against the bank a couple of days
    // ago and it agreed, so the Overview can say so. The figure is whatever
    // the ledger itself showed — a sample check that disagreed would put a
    // gap on screen that nothing explains.
    final checkedOn = dateOnly(today).subtract(const Duration(days: 2));
    final ledgerSaid = accountBalance(
      account: _accounts.items.first,
      payments: _payments.items,
      expenses: _expenses.items,
      transfers: _transfers.items,
      asOf: checkedOn,
    );
    _checks.put([
      Reconciliation(
        id: 'check1',
        accountId: 'current',
        bankSays: ledgerSaid,
        ledgerSaid: ledgerSaid,
        checkedOn: checkedOn,
        note: 'Statement from the bank',
        checkedBy: 'netsanet',
        checkedByName: 'Netsanet',
        checkedAt: checkedOn,
      ),
    ]);

    // SAMPLE staff. The roles are the ones a building really has; the names
    // and salaries are invented, like the tenants above — real staff are
    // entered in Admin.
    final hired = DateTime(today.year - 2, 7, 1);
    final staff = <Staff>[
      Staff(id: 's1', name: 'Fasil T.', role: 'Building manager', monthlyGross: Money.birr(24000), startedOn: hired),
      Staff(id: 's2', name: 'Getachew B.', role: 'Guard · day', monthlyGross: Money.birr(5800), startedOn: hired),
      Staff(id: 's3', name: 'Mulugeta A.', role: 'Guard · night', monthlyGross: Money.birr(5800), startedOn: hired),
      Staff(id: 's4', name: 'Endale K.', role: 'Guard · parking', monthlyGross: Money.birr(5800), startedOn: hired),
      Staff(id: 's5', name: 'Zewditu H.', role: 'Cleaner', monthlyGross: Money.birr(4200), startedOn: hired),
      // The second cleaner left; a replacement hasn't been hired yet. After
      // `prev` on purpose — the already-sealed pay run for `prev` still
      // correctly includes her.
      Staff(id: 's6', name: 'Birtukan D.', role: 'Cleaner', monthlyGross: Money.birr(4200), startedOn: hired, endedOn: on(10)),
    ];
    _staff.put(staff);

    // Last month is sealed and the staff have been paid, but the tax and the
    // pension have not been handed over yet — which is what the "Paid over?"
    // card is for.
    final sealedLines =
        payLinesFor(staff: staff, year: prev.year, month: prev.month, rules: building.effectiveTaxRules);
    final payday = DateTime(prev.year, prev.month, daysInMonth(prev.year, prev.month));
    _payRuns.put([
      PayRun(
        id: PayRun.idFor(prev.year, prev.month),
        year: prev.year,
        month: prev.month,
        lines: sealedLines,
        sealedBy: 'tizita',
        sealedByName: 'Tizita',
        sealedAt: payday,
        salariesPaid: PayOver(at: payday, receiptNo: 'PAY-${prev.year}${prev.month.toString().padLeft(2, '0')}'),
      ),
    ]);

    _log(AuditKind.member, 'invited Netsanet as Finance', 'members/netsanet', at: prev, uid: 'tizita');
    // Finance issues the invoices and records what comes in; the owners
    // approve and seal. The audit scroll should read that way.
    _log(AuditKind.invoice, 'issued ${invoices.length} rent invoices', 'invoices',
        at: DateTime(today.year, today.month, 1), uid: 'netsanet');
    for (final p in payments.take(5).toList().reversed) {
      _log(AuditKind.payment, 'recorded payment ${Money.signed(p.amount)} from unit ${unitsById[p.unitId]?.label}',
          'payments/${p.id}', at: p.receivedOn, uid: 'netsanet');
    }
    _log(AuditKind.approval, 'approved "Elevator quarterly service" −42,000', 'expenses/e4', at: on(26), uid: 'tizita');
    _log(AuditKind.payroll, 'sealed the ${_shortMonth(prev.month)} ${prev.year} pay run: '
        '${sealedLines.length} staff', 'payruns/${PayRun.idFor(prev.year, prev.month)}',
        at: payday, uid: 'tizita');
  }
}

/// "Nov" — the demo writes month names into its sample audit entries, and the
/// screens' own `monthName()` lives in the widget layer, which data must not
/// reach into.
String _shortMonth(int m) => const [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ][m - 1];

/// A list that remembers its latest value and replays it to new listeners.
class _Table<T> {
  _Table(this._items);

  List<T> _items;
  final StreamController<List<T>> _changes = StreamController<List<T>>.broadcast();

  List<T> get items => _items;

  Stream<List<T>> watch() async* {
    yield List<T>.unmodifiable(_items);
    yield* _changes.stream;
  }

  void put(List<T> next) {
    _items = next;
    _changes.add(List<T>.unmodifiable(next));
  }
}
