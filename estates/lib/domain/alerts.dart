import '../models/deadline.dart';
import '../models/firestore_codec.dart';
import '../models/lease.dart';
import '../models/money.dart';
import 'lease_alerts.dart';

/// What the device can remind somebody about on its own, with no server and
/// no connection — the dated things a calendar already knows.
///
/// Deliberately NOT here: anything that depends on what has *not* happened,
/// such as rent being overdue or a spend waiting for a second owner. A phone
/// cannot know that a payment failed to arrive while it was offline, so
/// claiming it would be a lie with a notification sound. Those belong to the
/// server digest and to the list on the Overview.
enum AlertKind {
  /// Rent falls due today for one or more tenants.
  rentDue,

  /// A filing or payment date the accountant gave the building.
  deadline,

  /// A lease is ending, or has reached its last day.
  leaseEnding,

  /// A new month: its rent invoices have not been issued yet.
  issueInvoices,
}

/// One notification, already decided: when it fires, what it says, and the
/// stable id that lets re-arming replace it rather than pile up beside it.
class ScheduledAlert {
  const ScheduledAlert({
    required this.key,
    required this.kind,
    required this.when,
    required this.title,
    required this.body,
  });

  /// A readable, stable key — `deadline:abc`, `rent:2026-12-05`. It survives
  /// app updates, which is what makes re-arming idempotent.
  final String key;

  final AlertKind kind;
  final DateTime when;
  final String title;
  final String body;

  /// What the plugin schedules under. Derived from [key] rather than stored,
  /// so two alerts about the same thing can never take two slots.
  int get id => stableAlertId(key);

  /// Routing for a tap: the shell reads the prefix.
  String get payload => key;
}

/// A deterministic 31-bit id from a key.
///
/// `String.hashCode` would be easier and is what the sibling app uses, but it
/// is not promised to be stable across Dart versions — and an id that shifts
/// under an app update orphans every alert already scheduled, leaving them to
/// fire with no way to cancel them. FNV-1a is fixed forever.
int stableAlertId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  // Positive 31-bit: Android notification ids are signed 32-bit.
  return hash & 0x7fffffff;
}

DateTime _at(DateTime day, int hour) => DateTime(day.year, day.month, day.day, hour);

/// Everything to schedule, from what the building already knows.
///
/// Pure: the same inputs give the same list, which is what makes it testable
/// without the notification plugin. The caller arms whatever comes back and
/// cancels nothing else — ids are stable, so re-arming replaces.
List<ScheduledAlert> alertsFor({
  required DateTime today,
  required List<Lease> leases,
  required Map<String, String> unitLabels,
  required List<Deadline> deadlines,
  required List<LeaseAlert> leaseAlerts,
  /// How many days before its last day a lease is notified about, and the
  /// hour reminders arrive — both set in Admin, because the right numbers
  /// depend on how far ahead this building likes to think.
  required int leaseNotifyDays,

  /// The same for the accountant's dates.
  required int deadlineNotifyDays,
  required int alertHour,
  int horizonDays = 60,
}) {
  final now = dateOnly(today);
  final horizon = now.add(Duration(days: horizonDays));
  final out = <ScheduledAlert>[];

  // ── Rent due days ──────────────────────────────────────────────────────
  //
  // One alert per date rather than per lease: a building where thirty rents
  // fall due on the 1st should buzz once, not thirty times.
  final byDate = <DateTime, List<Lease>>{};
  for (var month = DateTime(now.year, now.month);
      !month.isAfter(horizon);
      month = DateTime(month.year, month.month + 1)) {
    for (final lease in leases) {
      if (lease.rent <= 0) continue;
      final due = lease.dueDateFor(month.year, month.month);
      if (!due.isAfter(now) || due.isAfter(horizon)) continue;
      if (!lease.isActiveOn(due)) continue;
      byDate.putIfAbsent(due, () => []).add(lease);
    }
  }
  for (final entry in byDate.entries) {
    final due = entry.value;
    final total = due.fold<Santim>(0, (t, l) => t + l.rentFor(entry.key.year, entry.key.month));
    out.add(ScheduledAlert(
      key: 'rent:${_dateKey(entry.key)}',
      kind: AlertKind.rentDue,
      when: _at(entry.key, alertHour),
      title: due.length == 1 ? 'Rent due today' : '${due.length} rents due today',
      body: due.length == 1
          ? '${unitLabels[due.first.unitId] ?? due.first.unitId} · '
              '${due.first.tenantName} · ${Money.format(total)}'
          : '${Money.format(total)} across ${due.length} units',
    ));
  }

  // ── The accountant's dates ─────────────────────────────────────────────
  //
  // Some days out — three, unless the owner says otherwise — and again on
  // the day. Nothing is invented: if no deadline
  // was entered, nothing is scheduled, which is the same promise the Tax
  // Center makes.
  for (final d in deadlines) {
    if (d.done) continue;
    final due = dateOnly(d.dueDate);
    if (due.isAfter(horizon)) continue;
    final warning = due.subtract(Duration(days: deadlineNotifyDays));
    if (warning.isAfter(now)) {
      out.add(ScheduledAlert(
        key: 'deadline:${d.id}:soon',
        kind: AlertKind.deadline,
        when: _at(warning, alertHour),
        title: 'Deadline coming up',
        body: '${d.title}${d.amount == null ? '' : ' · ${Money.format(d.amount!)}'}'
            ' · due ${_monthName(due.month)} ${due.day}',
      ));
    }
    if (due.isAfter(now)) {
      out.add(ScheduledAlert(
        key: 'deadline:${d.id}:day',
        kind: AlertKind.deadline,
        when: _at(due, alertHour),
        title: 'Due today',
        body: d.amount == null ? d.title : '${d.title} · ${Money.format(d.amount!)}',
      ));
    }
  }

  // ── Leases ending ──────────────────────────────────────────────────────
  //
  // One notice ahead and then the last day itself, however many windows the
  // list on screen has: nobody wants interrupting four times about one lease.
  for (final alert in leaseAlerts) {
    final end = alert.lease.end;
    // A lease with no end date never expires and raises no alert; this is
    // belt-and-braces, since leaseAlerts() only returns leases that have one.
    if (end == null) continue;
    final last = dateOnly(end);
    if (last.isAfter(horizon)) continue;
    final label = alert.unitLabel;
    final ahead = last.subtract(Duration(days: leaseNotifyDays));
    if (ahead.isAfter(now)) {
      out.add(ScheduledAlert(
        key: 'lease:${alert.lease.id}:ahead',
        kind: AlertKind.leaseEnding,
        when: _at(ahead, alertHour),
        title: 'Rent ending soon',
        body: '$label · ${alert.lease.tenantName}',
      ));
    }
    if (last.isAfter(now)) {
      out.add(ScheduledAlert(
        key: 'lease:${alert.lease.id}:last',
        kind: AlertKind.leaseEnding,
        when: _at(last, alertHour),
        title: 'Rent ends today',
        body: '$label · ${alert.lease.tenantName}',
      ));
    }
  }

  // ── The month's invoices ───────────────────────────────────────────────
  //
  // The app already asks whoever opens it in a new month; this is the nudge
  // to open it. Only the next month is scheduled — whether the one after
  // that still needs issuing is not knowable today. A building with nothing
  // let has nothing to invoice, and is not nagged about it.
  final nextMonth = DateTime(now.year, now.month + 1);
  final anyLet = leases.any((l) => l.rent > 0 && l.isActiveOn(nextMonth));
  if (anyLet && !nextMonth.isAfter(horizon)) {
    out.add(ScheduledAlert(
      key: 'invoices:${nextMonth.year}-${nextMonth.month}',
      kind: AlertKind.issueInvoices,
      when: _at(nextMonth, alertHour),
      title: 'A new month',
      body: 'Issue the rent invoices for ${_monthName(nextMonth.month)}',
    ));
  }

  out.sort((a, b) => a.when.compareTo(b.when));
  return out;
}

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _monthName(int m) => const [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ][m - 1];
