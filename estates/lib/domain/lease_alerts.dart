import '../models/firestore_codec.dart';
import '../models/lease.dart';
import '../models/money.dart';
import '../models/unit.dart';
import 'messages.dart';

/// How close a lease is to its end.
///
/// The design shows four states: 90, 60 and 30 days out, then expired. Only
/// the first is configurable (`TaxRules.leaseAlertDays`); 60 and 30 appear
/// when they fall inside it, so a building that sets 45 days gets 45 → 30 →
/// expired rather than a window it never reaches.
List<int> alertWindows(int firstAlertDays) {
  final out = <int>{firstAlertDays, ...[60, 30].where((d) => d < firstAlertDays)}.toList()
    ..sort((a, b) => b.compareTo(a));
  return out;
}

/// A lease worth saying something about: ending soon, or already ended.
class LeaseAlert {
  const LeaseAlert({
    required this.lease,
    required this.unit,
    required this.daysLeft,
    required this.window,
  });

  final Lease lease;

  /// Null only if the unit was deleted from under the lease, which the rules
  /// do not allow — kept nullable so a broken read cannot crash a screen.
  final Unit? unit;

  /// Whole days from today to the last day. Negative once it has passed.
  final int daysLeft;

  /// The tightest window this lease has entered, or 0 once expired.
  final int window;

  bool get expired => daysLeft < 0;

  /// Expires today — still running, but only just.
  bool get lastDay => daysLeft == 0;

  String get unitLabel => unit?.label ?? lease.unitId;

  /// "30 days", "today", "expired 4 days ago".
  String get whenText {
    if (daysLeft > 1) return 'in $daysLeft days';
    if (daysLeft == 1) return 'tomorrow';
    if (daysLeft == 0) return 'today';
    final ago = -daysLeft;
    return 'expired $ago day${ago == 1 ? '' : 's'} ago';
  }
}

/// Leases ending within the first alert window, or already ended, most
/// urgent first.
///
/// A lease whose unit already has another lease running today is left out:
/// that one has been dealt with, and repeating it would bury the ones that
/// still need a decision.
List<LeaseAlert> leaseAlerts({
  required List<Lease> leases,
  required Map<String, Unit> unitsById,
  required DateTime today,
  required int firstAlertDays,
}) {
  final windows = alertWindows(firstAlertDays);
  final first = windows.isEmpty ? firstAlertDays : windows.first;
  final day = dateOnly(today);
  final out = <LeaseAlert>[];

  for (final lease in leases) {
    final end = lease.end;
    if (end == null) continue;
    final daysLeft = dateOnly(end).difference(day).inDays;
    if (daysLeft > first) continue;
    // A stay of a few days is meant to end. Once it has, there is no renewal
    // to decide, and it would sit in this list for ever.
    if (lease.isDaily && daysLeft < 0) continue;
    // Already replaced on that unit? Then there is nothing to decide.
    final superseded = leases.any((l) => l.id != lease.id && l.unitId == lease.unitId && l.isActiveOn(day));
    if (superseded) continue;
    final window = daysLeft < 0 ? 0 : windows.lastWhere((w) => daysLeft <= w, orElse: () => first);
    out.add(LeaseAlert(
      lease: lease,
      unit: unitsById[lease.unitId],
      daysLeft: daysLeft,
      window: window,
    ));
  }

  out.sort((a, b) {
    if (a.daysLeft != b.daysLeft) return a.daysLeft.compareTo(b.daysLeft);
    return a.unitLabel.compareTo(b.unitLabel);
  });
  return out;
}

/// One line for stakeholders, to paste into SMS or WhatsApp.
///
/// Lease dates and tenant names are data and stay as they are; only the
/// wrapping sentences are translated.
String leaseAlertsMessage({
  required String buildingName,
  required List<LeaseAlert> alerts,
  MessageLanguage language = MessageLanguage.english,
}) {
  final amharic = language == MessageLanguage.amharic;
  if (alerts.isEmpty) {
    return amharic
        ? '$buildingName: በቅርቡ የሚያበቃ ኪራይ የለም።'
        : '$buildingName: no rents are ending soon.';
  }
  final lines = [
    for (final a in alerts)
      amharic
          ? '• ${a.unitLabel} — ${a.lease.tenantName} — ${_whenAm(a)} — ${Money.format(a.lease.rent)} ብር/${a.lease.isDaily ? 'ቀን' : 'ወር'}'
          : '• ${a.unitLabel} — ${a.lease.tenantName} — ${a.whenText} — ${Money.format(a.lease.rent)}/${a.lease.isDaily ? 'day' : 'month'}',
  ];
  final expired = alerts.where((a) => a.expired).length;
  final header = amharic
      ? '$buildingName — የኪራይ ማብቂያ (${alerts.length})'
      : '$buildingName — rents ending (${alerts.length})';
  final tail = expired == 0
      ? (amharic ? 'እባክዎ ለማደስ ይወስኑ።' : 'Please decide on renewals.')
      : (amharic
          ? '$expired ኪራይ አልቋል — አፋጣኝ ውሳኔ ይፈልጋል።'
          : '$expired already expired — needs a decision now.');
  return '$header\n${lines.join('\n')}\n$tail';
}

String _whenAm(LeaseAlert a) {
  if (a.daysLeft > 1) return 'በ${a.daysLeft} ቀናት';
  if (a.daysLeft == 1) return 'ነገ';
  if (a.daysLeft == 0) return 'ዛሬ';
  return 'ከ${-a.daysLeft} ቀናት በፊት አልቋል';
}
