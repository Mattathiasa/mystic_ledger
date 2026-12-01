import 'dart:async';

import '../domain/invoice_generator.dart';
import '../domain/tax_rules.dart';
import '../domain/unit_plan.dart';
import '../models/account.dart';
import '../models/audit_entry.dart';
import '../models/building.dart';
import '../models/deadline.dart';
import '../models/expense.dart';
import '../models/invite.dart';
import '../models/invoice.dart';
import '../models/lease.dart';
import '../models/member.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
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

  /// Demo only: who the app is acting as. Change it to see the screens as a
  /// stakeholder or finance member.
  @override
  String currentUid = 'yonas';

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
  Future<void> decideExpense(Expense expense, {required bool approve}) async {
    final decided = expense.decided(approve: approve, uid: currentUid, name: currentName, at: DateTime.now());
    _expenses.put([for (final e in _expenses.items) e.id == expense.id ? decided : e]);
    _log(
      AuditKind.approval,
      '${approve ? 'approved' : 'rejected'} "${expense.title}" −${Money.format(expense.amount)}',
      'expenses/${expense.id}',
    );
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
  Future<void> recordReconciliation(Reconciliation check, {required String summary}) async {
    _checks.put([check, ..._checks.items]);
    _log(AuditKind.reconciliation, summary, 'reconciliations/${check.id}');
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
  Future<Invite> createInvite(MemberRole role, {String note = ''}) async {
    final now = DateTime.now();
    final invite = Invite(
      code: Invite.newCode(),
      buildingId: 'demo',
      buildingName: _building.items.first.name,
      role: role,
      note: note.trim(),
      createdBy: currentUid,
      createdByName: currentName,
      createdAt: now,
      expiresAt: now.add(Invite.validity),
    );
    _log(AuditKind.member, 'created a ${role.label} invite (sample — cannot be used)', 'invites/${invite.code}');
    return invite;
  }

  @override
  Future<void> changeRole(Member member, MemberRole role) async {
    _members.put([
      for (final m in _members.items)
        m.uid == member.uid ? Member(uid: m.uid, name: m.name, email: m.email, role: role, note: m.note) : m,
    ]);
    _log(AuditKind.member, 'changed ${member.name} from ${member.role.label} to ${role.label}', 'members/${member.uid}');
  }

  @override
  Future<void> removeMember(Member member) async {
    _members.put([for (final m in _members.items) if (m.uid != member.uid) m]);
    _log(AuditKind.member, 'removed ${member.name} (${member.role.label})', 'members/${member.uid}');
  }

  // ── Sample building ─────────────────────────────────────────────────────

  void _seed(DateTime today) {
    final building = Building(
      id: 'demo',
      name: '[Building name]',
      city: 'Addis Ababa',
      floorCount: 10,
      ownership: OwnershipType.unset,
      coOwners: const [],
      vatRegistered: true,
      approvalThreshold: Money.birr(30000),
      createdBy: 'yonas',
    );
    _building.put([building]);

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

    _members.put(const [
      Member(uid: 'yonas', name: 'Yonas A.', email: 'yonas@example.com', role: MemberRole.owner, note: '50% share'),
      Member(uid: 'meron', name: 'Meron T.', email: 'meron@example.com', role: MemberRole.finance, note: 'Front office'),
      Member(uid: 'biruk', name: 'Biruk H.', email: 'biruk@example.com', role: MemberRole.finance, note: 'External accountant'),
      Member(uid: 'tigist', name: 'Tigist A.', email: 'tigist@example.com', role: MemberRole.stakeholder, note: '30% share'),
      Member(uid: 'kebede', name: 'Kebede A.', email: 'kebede@example.com', role: MemberRole.stakeholder, note: '20% share'),
    ]);

    // Floors 1–3 commercial (4 units), 4–10 residential (6 units).
    const commercialTenants = {
      1: ['Café Buna', 'Abeba Pharmacy', 'Mobile Shop', 'Bank ATM'],
      2: ['Nile Insurance', 'Habesha Tech', 'Tsehay Law', 'Addis Clinic'],
      3: ['Lemma Architects', 'Selam Trading PLC', null, 'Zemen Consult'],
    };
    const commercialRent = [70000, 83000, 90000, 100000];
    const residents = [
      'Mekdes Girma', 'Dawit Alemu', 'Hanna Tesfaye', 'Bethel Kebede', 'Samuel Worku', 'Liya Mesfin',
      'Abel Tadesse', 'Ruth Bekele', 'Yared Sisay', 'Saron Desta', 'Kidus Fikre', 'Eden Hailu',
    ];
    // Vacant residential units, as on the design canvas.
    const vacant = {'5-05', '8-03', '8-06', '10-06'};

    final units = <Unit>[];
    final leases = <Lease>[];
    final start = DateTime(today.year - 1, today.month, 1);
    for (var floor = 1; floor <= 10; floor++) {
      final commercial = floor <= 3;
      final count = commercial ? 4 : 6;
      for (var i = 0; i < count; i++) {
        final type = commercial ? UnitType.office : UnitType.apartment;
        final label = unitLabel(floor, i + 1, type);
        final unit = Unit(
          id: label,
          floor: floor,
          label: label,
          type: type,
          description: type.describe,
        );
        units.add(unit);
        final tenant = commercial ? commercialTenants[floor]![i] : residents[(floor * 3 + i) % residents.length];
        if (tenant == null || vacant.contains(label)) continue;
        final rent = commercial ? commercialRent[i] : 22000 + ((floor + i) % 3) * 2000;
        leases.add(Lease(
          id: 'L${unit.id}',
          unitId: unit.id,
          tenantName: tenant,
          tenantPhone: '+251 9•• ••• •${10 + floor + i}',
          monthlyRent: Money.birr(rent),
          dueDay: (floor + i) % 3 == 0 ? 10 : (commercial ? 1 : 5),
          start: start,
          deposit: Money.birr(rent * 2),
        ));
      }
    }
    _units.put(units);
    _leases.put(leases);

    final unitsById = {for (final u in units) u.id: u};
    final prev = DateTime(today.year, today.month - 1, 1);
    final invoices = <Invoice>[
      ...invoicesForMonth(
        year: prev.year,
        month: prev.month,
        building: building,
        leases: leases,
        unitsById: unitsById,
        existingInvoiceIds: const {},
        issuedAt: prev,
      ),
      ...invoicesForMonth(
        year: today.year,
        month: today.month,
        building: building,
        leases: leases,
        unitsById: unitsById,
        existingInvoiceIds: const {},
        issuedAt: DateTime(today.year, today.month, 1),
      ),
    ];
    _invoices.put(invoices);

    // Last month: all paid except two (now overdue). This month: three in
    // four paid, one partial.
    final payments = <Payment>[];
    var n = 0;
    for (final inv in invoices) {
      n++;
      final isPrev = inv.month == prev.month && inv.year == prev.year;
      Santim amount;
      if (isPrev) {
        if (inv.unitLabel == '3-02' || inv.unitLabel == '8-04') continue;
        amount = inv.total;
      } else {
        if (n % 4 == 0 || inv.unitLabel == '3-02' || inv.unitLabel == '8-04') continue;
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
        recordedBy: 'meron',
        recordedByName: 'Meron T.',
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
          createdBy: 'meron',
          createdByName: 'Meron T.',
          createdAt: on(day),
          decidedBy: status == ExpenseStatus.pending ? null : 'yonas',
          decidedByName: status == ExpenseStatus.pending ? null : 'Yonas A.',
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

    _log(AuditKind.member, 'invited Biruk H. as Finance', 'members/biruk', at: prev, uid: 'yonas');
    _log(AuditKind.invoice, 'issued ${invoices.length} rent invoices', 'invoices',
        at: DateTime(today.year, today.month, 1), uid: 'meron');
    for (final p in payments.take(5).toList().reversed) {
      _log(AuditKind.payment, 'recorded payment ${Money.signed(p.amount)} from unit ${unitsById[p.unitId]?.label}',
          'payments/${p.id}', at: p.receivedOn, uid: 'meron');
    }
    _log(AuditKind.approval, 'approved "Elevator quarterly service" −42,000', 'expenses/e4', at: on(26), uid: 'yonas');
  }
}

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
