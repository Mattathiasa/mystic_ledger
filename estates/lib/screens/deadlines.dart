import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ethiopian_calendar.dart';
import '../models/deadline.dart';
import '../models/money.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';

/// Add or edit a deadline.
Future<void> showDeadlineForm(BuildContext context, {Deadline? existing}) async {
  final s = context.read<EstatesState>();
  final title = TextEditingController(text: existing?.title ?? '');
  final amount = TextEditingController(text: existing?.amount == null ? '' : Money.format(existing!.amount!));
  final note = TextEditingController(text: existing?.note ?? '');
  var due = existing?.dueDate ?? DateTime(s.today.year, s.today.month + 1, 1);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(existing == null ? 'Add a Deadline' : 'Edit Deadline', style: Grimoire.display(22)),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: title,
              decoration: InputDecoration(labelText: tr('WHAT IS DUE'), hintText: tr('e.g. VAT return for Hidar')),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                  context: c,
                  initialDate: due,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(s.today.year + 3),
                );
                if (d != null) setLocal(() => due = d);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text('Due ${shortDate(due)} ${due.year} · ${EthiopianDate.fromGregorian(due)}'),
            ),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('AMOUNT (OPTIONAL, ETB)')),
            ),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: InputDecoration(labelText: tr('NOTE (E.G. WHERE TO PAY)'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SAVE')),
        ],
      ),
    ),
  );
  final t = title.text, a = amount.text, n = note.text;
  title.dispose();
  amount.dispose();
  note.dispose();
  if (ok != true) return;
  try {
    await s.saveDeadline(existing: existing, title: t, dueDate: due, amount: Money.parse(a), note: n);
  } catch (e) {
    if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
  }
}

String deadlineWhen(Deadline d, DateTime today) {
  if (d.done) return 'DONE';
  final left = d.daysLeft(today);
  if (left < 0) return '${-left} DAYS LATE';
  if (left == 0) return 'DUE TODAY';
  if (left == 1) return 'DUE TOMORROW';
  return 'IN $left DAYS';
}

/// One deadline as a ledger row, with done / edit / delete as allowed.
class DeadlineRow extends StatelessWidget {
  const DeadlineRow({super.key, required this.deadline, this.compact = false});
  final Deadline deadline;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = context.read<EstatesState>();
    final d = deadline;
    final left = d.daysLeft(s.today);
    final urgent = !d.done && left <= 7;
    return LedgerRow(
      color: d.done ? Grimoire.slipHighest : (left < 0 ? Grimoire.oxbloodWash : Grimoire.parchment),
      onTap: s.role.canWrite && !compact ? () => showDeadlineForm(context, existing: d) : null,
      child: Row(children: [
        if (s.role.canWrite && !compact)
          Checkbox(
            value: d.done,
            activeColor: Grimoire.forest,
            onChanged: (v) => s.markDeadlineDone(d, done: v ?? false),
          ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.title,
                style: TextStyle(fontWeight: FontWeight.w700, decoration: d.done ? TextDecoration.lineThrough : null)),
            Text(
              '${shortDate(d.dueDate)} ${d.dueDate.year} · ${EthiopianDate.fromGregorian(d.dueDate)}'
              '${d.note.isEmpty ? '' : ' · ${d.note}'}',
              style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft),
            ),
          ]),
        ),
        if (d.amount != null) ...[
          Text(Money.format(d.amount!), style: Grimoire.figure(14)),
          const SizedBox(width: 10),
        ],
        Text(deadlineWhen(d, s.today),
            style: Grimoire.label(size: 10, color: urgent ? Grimoire.oxblood : Grimoire.inkSoft)),
        if (s.role.canManage && !compact)
          IconButton(
            tooltip: tr('Remove'),
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => s.deleteDeadline(d),
          ),
      ]),
    );
  }
}
