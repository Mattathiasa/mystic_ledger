import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ledger_math.dart';
import '../domain/messages.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/message_sheet.dart';

/// Reminder for everything one unit owes.
Future<void> showReminderFor(BuildContext context, String unitId) async {
  final s = context.read<EstatesState>();
  final owing = s.owingFor(unitId);
  if (owing.isEmpty) {
    showResult(context, 'This unit owes nothing.');
    return;
  }
  final first = owing.first.invoice;
  final lease = s.leaseById(first.leaseId);
  await showMessageSheet(
    context,
    title: 'Remind ${first.tenantName}',
    phone: lease?.tenantPhone ?? '',
    compose: (lang) => reminderText(
      buildingName: s.building?.name ?? '',
      tenantName: first.tenantName,
      unitLabel: first.unitLabel,
      owing: owing,
      language: lang,
    ),
  );
}

/// Receipt for a payment, to send to the tenant.
Future<void> showReceiptFor(BuildContext context, Payment p) async {
  final s = context.read<EstatesState>();
  final invoices = {for (final i in s.invoices) i.id: i};
  final first = p.allocations.keys.map((id) => invoices[id]).whereType<Invoice>().firstOrNull;
  final lease = first == null ? null : s.leaseById(first.leaseId);
  await showMessageSheet(
    context,
    title: 'Receipt',
    phone: lease?.tenantPhone ?? '',
    bilingual: false,
    compose: (_) => receiptText(
      buildingName: s.building?.name ?? '',
      tenantName: first?.tenantName ?? '',
      unitLabel: first?.unitLabel ?? s.unit(p.unitId)?.label ?? '',
      payment: p,
      coveredLabels: {
        for (final e in invoices.entries)
          e.key: e.value.isOpening ? 'Earlier balance' : '${monthName(e.value.month)} ${e.value.year} rent',
      },
      invoiceNumbers: {for (final e in invoices.entries) e.key: e.value.number},
    ),
  );
}

/// Everyone who owes, overdue first, one tap to remind each.
Future<void> showRemindersList(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Grimoire.parchment,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<EstatesState>(),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (context, scroll) => _RemindersList(scroll: scroll),
        ),
      ),
    );

class _RemindersList extends StatelessWidget {
  const _RemindersList({required this.scroll});
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final byUnit = <String, List<InvoiceView>>{};
    for (final v in s.owing) {
      (byUnit[v.invoice.unitId] ??= []).add(v);
    }
    final units = byUnit.keys.toList()
      ..sort((a, b) {
        final la = byUnit[a]!.map((v) => v.daysLate).reduce((x, y) => x > y ? x : y);
        final lb = byUnit[b]!.map((v) => v.daysLate).reduce((x, y) => x > y ? x : y);
        return lb.compareTo(la);
      });
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      children: [
        T('Reminders', style: Grimoire.display(28)),
        Text('${units.length} UNITS OWE · MOST LATE FIRST', style: Grimoire.label()),
        const SizedBox(height: 14),
        if (units.isEmpty) const Observation('Nobody owes anything. Nothing to send.'),
        for (final id in units) ...[
          Builder(builder: (context) {
            final list = byUnit[id]!;
            final inv = list.first.invoice;
            final total = list.fold<int>(0, (t, v) => t + v.balance);
            final late = list.map((v) => v.daysLate).reduce((x, y) => x > y ? x : y);
            final hasPhone = (s.leaseById(inv.leaseId)?.tenantPhone ?? '').isNotEmpty;
            return LedgerRow(
              color: late > 0 ? Grimoire.oxbloodWash : Grimoire.slipLow,
              onTap: () => showReminderFor(context, id),
              child: Row(children: [
                SizedBox(width: 52, child: Text(inv.unitLabel, style: Grimoire.label(size: 13, color: Grimoire.gold))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(inv.tenantName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${late > 0 ? '$late days late' : 'due ${shortDate(inv.dueDate)}'}${hasPhone ? '' : ' · no phone on file'}',
                      style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft),
                    ),
                  ]),
                ),
                Text(Money.format(total), style: Grimoire.figure(14, color: late > 0 ? Grimoire.oxblood : Grimoire.ink)),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right, color: Grimoire.inkSoft),
              ]),
            );
          }),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}
