import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/tax_rules.dart';
import '../models/account.dart';
import '../models/approval.dart';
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
import 'estates_repository.dart';

/// Firestore layout (all under one building):
///
///   buildings/{buildingId}
///     members/{uid}      roles: [owner] | [finance] (enum order, ≥1)
///     units/{unitId}
///     leases/{leaseId}
///     invoices/{leaseId_yyyymm}
///     payments/{id}      write-once; corrections are reversal payments
///     expenses/{id}      pending → approved/rejected by an owner
///     accounts/{id}      bank accounts and cash boxes (owners configure)
///     transfers/{id}     money moved between accounts; write-once
///     reconciliations/{id}  "the bank said X on day D"; write-once
///     staff/{id}         people on the payroll (owners configure)
///     payruns/{yyyymm}   one month's payroll; write-once once sealed
///     audit/{id}         write-once
///
/// Each money write goes in ONE batch with its audit entry. The security
/// rules check `existsAfter(audit/...)`, so a client that skips the audit
/// entry is refused — the audit scroll can't be bypassed.
class FirestoreEstatesRepository implements EstatesRepository {
  FirestoreEstatesRepository({
    required this.buildingId,
    required this.currentUid,
    required this.currentName,
    FirebaseFirestore? db,
  }) : _db = db ?? FirebaseFirestore.instance;

  @override
  final String buildingId;
  final FirebaseFirestore _db;

  /// The building this user last opened, from `userBuildings/{uid}`, or null.
  static Future<String?> buildingFor(String uid, {FirebaseFirestore? db}) async {
    final snap = await (db ?? FirebaseFirestore.instance).collection('userBuildings').doc(uid).get();
    final id = snap.data()?['buildingId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  @override
  final String currentUid;
  @override
  final String currentName;
  @override
  bool get isDemo => false;

  DocumentReference<Map<String, dynamic>> get _building =>
      _db.collection('buildings').doc(buildingId);
  CollectionReference<Map<String, dynamic>> _col(String name) => _building.collection(name);

  Stream<List<T>> _list<T>(
    Query<Map<String, dynamic>> q,
    T Function(String id, Map<String, Object?> data) fromMap,
  ) =>
      q.snapshots().map((s) => [for (final d in s.docs) fromMap(d.id, d.data())]);

  // ── Offline-friendly writes ─────────────────────────────────────────────

  final StreamController<String> _syncErrors = StreamController<String>.broadcast();

  @override
  Stream<String> get syncErrors => _syncErrors.stream;

  /// Commits [batch] without hanging when offline.
  ///
  /// Firestore applies the batch to the local cache at once (screens update
  /// immediately) but `commit()` only completes when the server confirms,
  /// which never happens offline. So: wait up to a few seconds for the
  /// server; after that, report success — the write is safely queued and
  /// syncs when the connection returns. If the server later refuses it
  /// (e.g. the month was closed meanwhile), the reason comes out on
  /// [syncErrors] and the cache rolls the entry back.
  Future<void> _commit(WriteBatch batch) {
    final result = Completer<void>();
    batch.commit().then(
      (_) {
        if (!result.isCompleted) result.complete();
      },
      onError: (Object e, StackTrace st) {
        if (!result.isCompleted) {
          result.completeError(e, st);
        } else {
          _syncErrors.add('An entry saved while offline was refused by the server: '
              '${e is FirebaseException ? (e.message ?? e.code) : e}');
        }
      },
    );
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (!result.isCompleted) result.complete();
    });
    return result.future;
  }

  Map<String, Object?> _audit(AuditKind kind, String summary, String ref) => {
        'at': FieldValue.serverTimestamp(),
        'actorUid': currentUid,
        'actorName': currentName,
        'kind': kind.name,
        'summary': summary,
        'ref': ref,
      };

  // ── Reads ───────────────────────────────────────────────────────────────

  @override
  Stream<Building?> watchBuilding() => _building
      .snapshots()
      .map((d) => d.exists ? Building.fromMap(d.id, d.data()!) : null);

  @override
  Stream<List<Member>> watchMembers() => _list(_col('members'), Member.fromMap);

  @override
  Stream<List<Unit>> watchUnits() => _list(_col('units'), Unit.fromMap);

  @override
  Stream<List<Lease>> watchLeases() => _list(_col('leases'), Lease.fromMap);

  // TODO(phase 3): limit to the current and previous fiscal year once the
  // building has more than a year of history.
  @override
  Stream<List<Invoice>> watchInvoices() => _list(_col('invoices'), Invoice.fromMap);

  @override
  Stream<List<Payment>> watchPayments() =>
      _list(_col('payments').orderBy('receivedOn', descending: true), Payment.fromMap);

  @override
  Stream<List<Expense>> watchExpenses() =>
      _list(_col('expenses').orderBy('spentOn', descending: true), Expense.fromMap);

  @override
  Stream<List<AuditEntry>> watchAudit() => _list(
        _col('audit').orderBy('at', descending: true).limit(200),
        AuditEntry.fromMap,
      );

  @override
  Stream<List<Account>> watchAccounts() => _list(_col('accounts'), Account.fromMap);

  @override
  Stream<List<Transfer>> watchTransfers() =>
      _list(_col('transfers').orderBy('movedOn', descending: true), Transfer.fromMap);

  @override
  Stream<List<Reconciliation>> watchReconciliations() =>
      _list(_col('reconciliations').orderBy('checkedOn', descending: true), Reconciliation.fromMap);

  @override
  Stream<List<Staff>> watchStaff() => _list(_col('staff'), Staff.fromMap);

  @override
  Stream<OpeningSeal?> watchSeal() => _col('seal')
      .doc('opening')
      .snapshots()
      .map((d) => d.exists ? OpeningSeal.fromMap(d.data()!) : null);

  @override
  Stream<BuildingPolicy?> watchPolicy() => _col('policy')
      .doc('approvals')
      .snapshots()
      .map((d) => d.exists ? BuildingPolicy.fromMap(d.data()!) : null);

  @override
  Stream<List<PayRun>> watchPayRuns() =>
      _list(_col('payruns').orderBy('year', descending: true), PayRun.fromMap);

  @override
  Stream<List<Deadline>> watchDeadlines() =>
      _list(_col('deadlines').orderBy('dueDate'), Deadline.fromMap);

  // ── Writes ──────────────────────────────────────────────────────────────

  @override
  String newId() => _col('payments').doc().id;

  @override
  Future<void> issueInvoices(List<Invoice> invoices, {required String summary}) async {
    if (invoices.isEmpty) return;
    final auditId = 'issue_${DateTime.now().millisecondsSinceEpoch}_$currentUid';
    // Firestore batches hold 500 writes; one building's month is far below.
    final batch = _db.batch();
    for (final inv in invoices) {
      batch.set(_col('invoices').doc(inv.id), {
        ...inv.toMap(),
        'issuedAt': FieldValue.serverTimestamp(),
        'issueAuditId': auditId,
      });
    }
    batch.set(
      _col('audit').doc(auditId),
      _audit(AuditKind.invoice, summary, 'invoices'),
    );
    await _commit(batch);
  }

  @override
  Future<void> voidInvoice(Invoice invoice, {required String summary}) async {
    // The rules look for the audit entry under exactly this id.
    final batch = _db.batch()
      ..update(_col('invoices').doc(invoice.id), {'voided': true})
      ..set(_col('audit').doc('void_${invoice.id}'), _audit(AuditKind.invoice, summary, 'invoices/${invoice.id}'));
    await _commit(batch);
  }

  @override
  Future<void> recordPayment(Payment payment, {required String summary}) async {
    final batch = _db.batch();
    batch.set(_col('payments').doc(payment.id), {
      ...payment.toMap(),
      'recordedBy': currentUid,
      'recordedByName': currentName,
      'recordedAt': FieldValue.serverTimestamp(),
    });
    batch.set(
      _col('audit').doc('payment_${payment.id}'),
      _audit(
        payment.isReversal ? AuditKind.reversal : AuditKind.payment,
        summary,
        'payments/${payment.id}',
      ),
    );
    await _commit(batch);
  }

  @override
  Future<void> reversePayment(Payment original, {required String reason}) {
    final reversal = Payment(
      id: newId(),
      unitId: original.unitId,
      // A reversal pays the money back out of the account it came into.
      accountId: original.accountId,
      allocations: original.allocations.map((k, v) => MapEntry(k, -v)),
      amount: -original.amount,
      method: original.method,
      reference: original.reference,
      receivedOn: DateTime.now(),
      recordedBy: currentUid,
      recordedByName: currentName,
      recordedAt: DateTime.now(),
      reversesPaymentId: original.id,
      note: reason,
    );
    return recordPayment(
      reversal,
      summary: 'reversed payment ${Money.signed(original.amount)} — "$reason". Original entry kept.',
    );
  }

  @override
  Future<void> addExpense(Expense expense) async {
    final batch = _db.batch();
    batch.set(_col('expenses').doc(expense.id), {
      ...expense.toMap(),
      'createdBy': currentUid,
      'createdByName': currentName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final pending = expense.status == ExpenseStatus.pending;
    batch.set(
      _col('audit').doc('expense_${expense.id}'),
      _audit(
        AuditKind.expense,
        'added expense "${expense.title}" −${Money.format(expense.amount)}'
        '${pending ? ', sent for approval' : ''}',
        'expenses/${expense.id}',
      ),
    );
    await _commit(batch);
  }

  @override
  Future<void> decideExpense(Expense decided, {required String summary}) async {
    final batch = _db.batch();
    batch.update(_col('expenses').doc(decided.id), {
      'status': decided.status.name,
      'approvals': writeApprovals(decided.approvals),
      'decidedBy': decided.decidedBy,
      'decidedByName': decided.decidedByName,
      // The rules require this to be the server's clock, not the client's.
      'decidedAt': decided.decidedAt == null ? null : FieldValue.serverTimestamp(),
    });
    batch.set(
      // One line per decision, per owner — see the rule for why.
      _col('audit').doc('decision_${decided.id}_$currentUid'),
      _audit(AuditKind.approval, summary, 'expenses/${decided.id}'),
    );
    await _commit(batch);
  }

  @override
  Future<void> updateShares(List<Share> shares, {required String summary}) async {
    final batch = _db.batch()
      ..update(_building, {'shares': [for (final s in shares) s.toMap()]})
      ..set(_col('audit').doc('shares_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'buildings/$buildingId'));
    await _commit(batch);
  }

  @override
  Future<void> saveAccount(Account account, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('accounts').doc(account.id), account.toMap())
      ..set(_col('audit').doc('account_${account.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'accounts/${account.id}'));
    await _commit(batch);
  }

  @override
  Future<void> recordTransfer(Transfer transfer, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('transfers').doc(transfer.id), {
        ...transfer.toMap(),
        'recordedBy': currentUid,
        'recordedByName': currentName,
        'recordedAt': FieldValue.serverTimestamp(),
      })
      ..set(_col('audit').doc('transfer_${transfer.id}'),
          _audit(AuditKind.transfer, summary, 'transfers/${transfer.id}'));
    await _commit(batch);
  }

  @override
  Future<void> decideTransfer(Transfer decided, {required String summary}) async {
    final batch = _db.batch()
      ..update(_col('transfers').doc(decided.id), {
        'status': decided.status.name,
        'approvals': writeApprovals(decided.approvals),
        'decidedBy': decided.decidedBy,
        'decidedByName': decided.decidedByName,
        'decidedAt': decided.decidedAt == null ? null : FieldValue.serverTimestamp(),
      })
      // One line per decision, per owner — a fixed id would let only the
      // first approver through.
      ..set(_col('audit').doc('transferdecision_${decided.id}_$currentUid'),
          _audit(AuditKind.approval, summary, 'transfers/${decided.id}'));
    await _commit(batch);
  }

  @override
  Future<void> recordReconciliation(Reconciliation check, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('reconciliations').doc(check.id), {
        ...check.toMap(),
        'checkedBy': currentUid,
        'checkedByName': currentName,
        'checkedAt': FieldValue.serverTimestamp(),
      })
      ..set(_col('audit').doc('check_${check.id}'),
          _audit(AuditKind.reconciliation, summary, 'reconciliations/${check.id}'));
    await _commit(batch);
  }

  @override
  Future<void> saveStaff(Staff person, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('staff').doc(person.id), person.toMap())
      ..set(_col('audit').doc('staff_${person.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'staff/${person.id}'));
    await _commit(batch);
  }

  @override
  Future<void> sealPayRun(PayRun run, {required String summary}) async {
    final batch = _db.batch()
      // create(): the id is the month, so this fails rather than overwriting
      // if the month has already been run.
      ..set(_col('payruns').doc(run.id), {
        ...run.toMap(),
        'sealedBy': currentUid,
        'sealedByName': currentName,
        'sealedAt': FieldValue.serverTimestamp(),
      })
      ..set(_col('audit').doc('payrun_${run.id}'),
          _audit(AuditKind.payroll, summary, 'payruns/${run.id}'));
    await _commit(batch);
  }

  @override
  Future<void> recordPayOver(PayRun run, PayOverKind kind, {required String summary}) async {
    final field = switch (kind) {
      PayOverKind.salaries => 'salariesPaid',
      PayOverKind.tax => 'taxPaid',
      PayOverKind.pension => 'pensionPaid',
    };
    final over = switch (kind) {
      PayOverKind.salaries => run.salariesPaid,
      PayOverKind.tax => run.taxPaid,
      PayOverKind.pension => run.pensionPaid,
    };
    final batch = _db.batch()
      // One field only: the rules let an empty record be filled in and never
      // let a filled one change.
      ..update(_col('payruns').doc(run.id), {field: over.toMap()})
      ..set(_col('audit').doc('payover_${run.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.payroll, summary, 'payruns/${run.id}'));
    await _commit(batch);
  }

  @override
  Future<void> saveUnit(Unit unit, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('units').doc(unit.id), unit.toMap())
      ..set(_col('audit').doc('unit_${unit.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'units/${unit.id}'));
    await _commit(batch);
  }

  @override
  Future<void> saveUnits(List<Unit> units, {required String summary}) async {
    if (units.isEmpty) return;
    // A Firestore batch holds 500 writes; the preset is 41 units plus one
    // audit entry, so a whole building fits in one.
    if (units.length > 450) throw ArgumentError('Too many units for one batch: ${units.length}');
    final batch = _db.batch();
    for (final u in units) {
      batch.set(_col('units').doc(u.id), u.toMap());
    }
    batch.set(
      _col('audit').doc('units_${DateTime.now().millisecondsSinceEpoch}'),
      _audit(AuditKind.setting, summary, 'units'),
    );
    await _commit(batch);
  }

  @override
  Future<void> saveLease(Lease lease, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('leases').doc(lease.id), lease.toMap())
      ..set(_col('audit').doc('lease_${lease.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.lease, summary, 'leases/${lease.id}'));
    await _commit(batch);
  }

  @override
  Future<Invite> createInvite(Set<MemberRole> roles, {String note = ''}) async {
    final building = await _building.get();
    final now = DateTime.now();
    final invite = Invite(
      code: Invite.newCode(),
      buildingId: buildingId,
      buildingName: (building.data()?['name'] as String?) ?? '',
      roles: roles,
      note: note.trim(),
      createdBy: currentUid,
      createdByName: currentName,
      createdAt: now,
      expiresAt: now.add(Invite.validity),
    );
    final batch = _db.batch()
      ..set(_db.collection('invites').doc(invite.code), {
        ...invite.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(
        _col('audit').doc('invite_${invite.code}'),
        _audit(AuditKind.member,
            'created a ${invite.roleLabel} invite${note.trim().isEmpty ? '' : ' for ${note.trim()}'}',
            'invites/${invite.code}'),
      );
    await _commit(batch);
    return invite;
  }

  @override
  Future<void> changeRoles(Member member, Set<MemberRole> roles) async {
    final batch = _db.batch()
      ..update(_col('members').doc(member.uid), {
        'roles': [for (final r in rolesInOrder(roles)) r.name],
      })
      ..set(
        _col('audit').doc('role_${member.uid}_${DateTime.now().millisecondsSinceEpoch}'),
        _audit(AuditKind.member, 'changed ${member.name} from ${member.roleLabel} to ${rolesLabel(roles)}',
            'members/${member.uid}'),
      );
    await _commit(batch);
  }

  @override
  Future<void> removeMember(Member member) async {
    final batch = _db.batch()
      ..delete(_col('members').doc(member.uid))
      ..set(
        _col('audit').doc('remove_${member.uid}_${DateTime.now().millisecondsSinceEpoch}'),
        _audit(AuditKind.member, 'removed ${member.name} (${member.roleLabel})', 'members/${member.uid}'),
      );
    await _commit(batch);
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
    final changes = <String, Object?>{
      if (name != null) 'name': name,
      if (city != null) 'city': city,
      if (tin != null) 'tin': tin,
      if (vatNumber != null) 'vatNumber': vatNumber,
      if (goLiveDate != null) 'goLiveDate': Timestamp.fromDate(goLiveDate),
      if (vatRegistered != null) 'vatRegistered': vatRegistered,
      if (approvalThreshold != null) 'approvalThreshold': approvalThreshold,
      if (taxRules != null) 'taxRules': taxRules.toMap(),
      if (resetTaxRules) 'taxRules': null,
    };
    if (changes.isEmpty) return;
    final batch = _db.batch()
      ..update(_building, changes)
      ..set(_col('audit').doc('settings_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'buildings/$buildingId'));
    await _commit(batch);
  }

  @override
  Future<void> updatePolicy(BuildingPolicy policy, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('policy').doc('approvals'), policy.toMap())
      ..set(_col('audit').doc('policy_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'policy/approvals'));
    await _commit(batch);
  }

  @override
  Future<void> saveDeadline(Deadline deadline, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('deadlines').doc(deadline.id), deadline.toMap())
      ..set(_col('audit').doc('deadline_${deadline.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'deadlines/${deadline.id}'));
    await _commit(batch);
  }

  @override
  Future<void> deleteDeadline(Deadline deadline) async {
    final batch = _db.batch()
      ..delete(_col('deadlines').doc(deadline.id))
      ..set(_col('audit').doc('deadline_${deadline.id}_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, 'removed the deadline "${deadline.title}"', 'deadlines/${deadline.id}'));
    await _commit(batch);
  }

  @override
  Future<void> sealOpening(OpeningSeal seal, {required String summary}) async {
    final batch = _db.batch()
      ..set(_col('seal').doc('opening'), {
        'approvals': writeApprovals(seal.approvals),
        // The server stamps the seal, and only the second confirmation may
        // carry one at all.
        'sealedAt': seal.sealed ? FieldValue.serverTimestamp() : null,
      })
      ..set(_col('audit').doc('seal_$currentUid'),
          _audit(AuditKind.seal, summary, 'seal/opening'));
    await _commit(batch);
  }

  @override
  Future<void> setClosedThrough(DateTime? lastDay, {required String summary}) async {
    final batch = _db.batch()
      ..update(_building, {'closedThrough': lastDay})
      ..set(_col('audit').doc('close_${DateTime.now().millisecondsSinceEpoch}'),
          _audit(AuditKind.setting, summary, 'buildings/$buildingId'));
    await _commit(batch);
  }

  @override
  Future<void> updateOwnership(OwnershipType type, List<CoOwner> coOwners) async {
    final batch = _db.batch();
    batch.update(_building, {
      'ownership': type.name,
      'coOwners': coOwners.map((o) => o.toMap()).toList(),
    });
    batch.set(
      _col('audit').doc('setting_${DateTime.now().millisecondsSinceEpoch}'),
      _audit(AuditKind.setting, 'set ownership to ${type.name}', 'buildings/$buildingId'),
    );
    await _commit(batch);
  }
}
