import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/lease_alerts.dart';
import '../l10n/l10n.dart';
import '../models/money.dart';
import '../screens/shell.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import 'grimoire_widgets.dart';
import 'message_sheet.dart';

/// "Three leases end within 90 days" — the same banner on the Overview,
/// Floors & Units and the mobile Today screen, so nobody has to remember to
/// check a separate page.
///
/// Shows nothing when no lease is near its end: an empty banner trains people
/// to ignore the space.
class LeaseAlertBanner extends StatelessWidget {
  const LeaseAlertBanner({super.key, this.max = 3, this.compact = false});

  /// How many leases to list before summarising the rest.
  final int max;

  /// Tighter spacing for the phone.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final alerts = s.expiringLeases;
    if (alerts.isEmpty) return const SizedBox.shrink();

    final expired = alerts.where((a) => a.expired).length;
    final urgent = expired > 0;

    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 12 : 16),
      child: Slip(
        color: urgent ? Grimoire.oxbloodWash : Grimoire.goldWash,
        padding: EdgeInsets.all(compact ? 16 : 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(
              urgent ? Icons.error_outline : Icons.schedule_outlined,
              size: 18,
              color: urgent ? Grimoire.oxblood : Grimoire.onGoldWash,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _headline(s, alerts.length, expired),
                style: Grimoire.label(size: 10, color: urgent ? Grimoire.oxblood : Grimoire.onGoldWash),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          for (final a in alerts.take(max)) ...[
            _AlertRow(alert: a, compact: compact),
            const SizedBox(height: 6),
          ],
          if (alerts.length > max)
            Text(
              '+${alerts.length - max} ${tr('more')}',
              style: Grimoire.label(size: 9, color: urgent ? Grimoire.oxblood : Grimoire.onGoldWash),
            ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            if (s.can('messages'))
              TextButton(
                onPressed: () => showLeaseAlertShare(context),
                child: const T('TELL THE STAKEHOLDERS'),
              ),
            if (s.canOpen('Floors & Units'))
              TextButton(
                onPressed: () => EstatesShell.goTo(context, 'Floors & Units'),
                child: const T('OPEN UNITS'),
              ),
          ]),
        ]),
      ),
    );
  }

  String _headline(EstatesState s, int count, int expired) {
    if (expired == count) {
      return '$count ${count == 1 ? tr('rent has expired') : tr('rents have expired')}';
    }
    final days = s.rules.leaseAlertDays;
    final within = '$count ${count == 1 ? tr('rent ends within') : tr('rents end within')} $days ${tr('days')}';
    return expired == 0 ? within : '$within · $expired ${tr('already expired')}';
  }
}

/// `LeaseAlert.whenText` is the English sentence the shared message uses.
/// On screen the same thing has to be translatable, and "in 30 days" cannot
/// be a translation key, so it is built from pieces that are.
String _when(LeaseAlert a) {
  if (a.daysLeft > 1) return '${tr('in')} ${a.daysLeft} ${tr('days')}';
  if (a.daysLeft == 1) return tr('tomorrow');
  if (a.daysLeft == 0) return tr('today');
  final ago = -a.daysLeft;
  return '${tr('expired')} $ago ${ago == 1 ? tr('day ago') : tr('days ago')}';
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.alert, required this.compact});

  final LeaseAlert alert;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final tone = a.expired ? Grimoire.oxblood : Grimoire.ink;
    final label = SizedBox(
      width: 58,
      child: Text(a.unitLabel, style: Grimoire.label(size: 11, color: Grimoire.gold)),
    );
    final tenant = Text(
      a.lease.tenantName,
      overflow: TextOverflow.ellipsis,
      style: Grimoire.figure(compact ? 12 : 13, color: tone),
    );
    final when = Text(_when(a), style: Grimoire.figure(compact ? 12 : 13, color: tone));

    return LayoutBuilder(builder: (context, c) {
      // A phone puts "expired 30 days ago" on its own line under the name;
      // anywhere with room keeps the single row.
      if (c.maxWidth < 360) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [label, Expanded(child: tenant)]),
          Padding(padding: const EdgeInsets.only(left: 58, top: 2), child: when),
        ]);
      }
      return Row(children: [
        label,
        Expanded(child: tenant),
        const SizedBox(width: 8),
        Flexible(child: when),
        if (!compact) ...[
          const SizedBox(width: 12),
          Text('${Money.format(a.lease.rent)}${a.lease.isDaily ? ' ${tr('a day')}' : ''}', style: Grimoire.figure(13, color: Grimoire.inkSoft)),
        ],
      ]);
    });
  }
}

/// Opens the share sheet with a stakeholder digest of the expiring leases.
Future<void> showLeaseAlertShare(BuildContext context) async {
  final s = context.read<EstatesState>();
  final alerts = s.expiringLeases;
  await showMessageSheet(
    context,
    title: 'Rents ending',
    // No single recipient: stakeholders get it by copy, SMS or WhatsApp.
    phone: '',
    compose: (lang) => leaseAlertsMessage(
      buildingName: s.building?.name ?? '',
      alerts: alerts,
      language: lang,
    ),
  );
}
