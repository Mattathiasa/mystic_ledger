import 'dart:convert';

import '../models/account.dart';
import '../models/audit_entry.dart';
import '../models/building.dart';
import '../models/deadline.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/lease.dart';
import '../models/member.dart';
import '../models/pay_run.dart';
import '../models/payment.dart';
import '../models/reconciliation.dart';
import '../models/staff.dart';
import '../models/transfer.dart';
import '../models/unit.dart';

/// Everything the building holds, as one JSON document.
///
/// Spark has no Cloud Storage and no export job, so a backup is something a
/// person takes: the whole ledger, in the same shape Firestore holds it, with
/// dates as ISO-8601 strings so it reads in any tool. Money stays in santim —
/// converting it to birr here would be the one place a backup could lie.
///
/// It is a copy, not an archive format: nothing in the app reads it back.
/// That is deliberate — a restore that silently rewrote write-once entries
/// would undo the point of them.
String backupJson({
  required Building building,
  required List<Member> members,
  required List<Unit> units,
  required List<Lease> leases,
  required List<Invoice> invoices,
  required List<Payment> payments,
  required List<Expense> expenses,
  required List<Account> accounts,
  required List<Transfer> transfers,
  required List<Reconciliation> reconciliations,
  required List<Staff> staff,
  required List<PayRun> payRuns,
  required List<Deadline> deadlines,
  required List<AuditEntry> audit,
  required DateTime takenAt,
  required String takenByName,
}) {
  Map<String, Object?> withId(String id, Map<String, Object?> m) => {'id': id, ...m};

  final doc = <String, Object?>{
    'backup': {
      'app': 'Mystic Ledger Estates',
      'format': 1,
      'takenAt': takenAt,
      'takenBy': takenByName,
      'note': 'Amounts are whole santim (1 birr = 100 santim), as the ledger stores them.',
    },
    'building': withId(building.id, building.toMap()),
    'members': [for (final m in members) withId(m.uid, m.toMap())],
    'units': [for (final u in units) withId(u.id, u.toMap())],
    'leases': [for (final l in leases) withId(l.id, l.toMap())],
    'invoices': [for (final i in invoices) withId(i.id, i.toMap())],
    'payments': [for (final p in payments) withId(p.id, p.toMap())],
    'expenses': [for (final e in expenses) withId(e.id, e.toMap())],
    'accounts': [for (final a in accounts) withId(a.id, a.toMap())],
    'transfers': [for (final t in transfers) withId(t.id, t.toMap())],
    'reconciliations': [for (final r in reconciliations) withId(r.id, r.toMap())],
    'staff': [for (final p in staff) withId(p.id, p.toMap())],
    'payruns': [for (final r in payRuns) withId(r.id, r.toMap())],
    'deadlines': [for (final d in deadlines) withId(d.id, d.toMap())],
    'audit': [for (final e in audit) withId(e.id, e.toMap())],
  };

  return const JsonEncoder.withIndent('  ', _isoDates).convert(doc);
}

/// Dates go out as ISO-8601 so the file reads in any tool; anything else
/// unexpected goes out as its own text rather than failing the whole backup.
Object? _isoDates(Object? value) =>
    value is DateTime ? value.toIso8601String() : '$value';

/// How many of each thing a backup holds, for the line that tells the owner
/// what they just copied.
class BackupCounts {
  const BackupCounts(this.rows, this.characters);

  /// Collection → how many documents.
  final Map<String, int> rows;

  /// Size of the JSON, so an owner can tell whether the clipboard took it.
  final int characters;

  int get total => rows.values.fold<int>(0, (t, v) => t + v);

  /// "54 units · 38 leases · 76 invoices …", longest first.
  String get summary {
    final named = rows.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return named.map((e) => '${e.value} ${e.key}').join(' · ');
  }
}

BackupCounts countBackup(String json, Map<String, int> rows) =>
    BackupCounts(rows, json.length);
