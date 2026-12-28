import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../widgets/ethiopian_date_field.dart';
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
  final ok = await showGrimoireDialog<bool>(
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
                final d = await pickDate(c, initial: due);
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

/// What the building pays in property tax, and when. Used for the first year
/// and to correct the one still owed.
Future<void> showPropertyTaxForm(BuildContext context) async {
  final s = context.read<EstatesState>();
  final existing = s.propertyTaxDue;
  final amount = TextEditingController(text: existing?.amount == null ? '' : Money.format(existing!.amount!));
  DateTime? due = existing?.dueDate;
  String? error;
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: T('Yearly Property Tax', style: Grimoire.display(22)),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const T('Copy the amount and the date from the government\'s notice, or ask your accountant. '
                'It comes back every year on the same Ethiopian date.'),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('AMOUNT A YEAR (ETB)')),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                final d = await pickDate(c, initial: due ?? s.today);
                if (d != null) setLocal(() => due = d);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text(due == null
                  ? tr('Choose the due date')
                  : '${tr('Due')} ${shortDate(due!)} ${due!.year} · ${EthiopianDate.fromGregorian(due!)}'),
            ),
            if (error != null)
              Text(error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(
            onPressed: () {
              if ((Money.parse(amount.text) ?? 0) <= 0 || due == null) {
                setLocal(() => error = tr('Enter the amount and choose the date.'));
                return;
              }
              Navigator.pop(c, true);
            },
            child: const T('SAVE'),
          ),
        ],
      ),
    ),
  );
  final value = Money.parse(amount.text);
  amount.dispose();
  if (ok != true || value == null || due == null) return;
  try {
    await s.savePropertyTax(amount: value, dueDate: due!);
  } catch (e) {
    if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
  }
}

/// Asks for the receipt, then marks the year paid.
Future<void> showPropertyTaxPaid(BuildContext context, Deadline d) async {
  final s = context.read<EstatesState>();
  final receipt = TextEditingController();
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: T('Property tax', style: Grimoire.display(18)),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const T('What is the receipt or reference number?'),
          const SizedBox(height: 10),
          TextField(
            controller: receipt,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('RECEIPT NUMBER')),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('RECORD IT')),
      ],
    ),
  );
  final text = receipt.text;
  receipt.dispose();
  if (ok != true) return;
  try {
    await s.markPropertyTaxPaid(d, receiptNo: text);
    if (context.mounted) showSuccess(context, 'Paid. Next year\'s is already in the deadlines.');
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
    final urgent = !d.done && left <= s.rules.deadlineNotifyDays;
    return LedgerRow(
      color: d.done ? Grimoire.slipHighest : (left < 0 ? Grimoire.oxbloodWash : Grimoire.parchment),
      onTap: s.can('deadlines-edit') && !compact
          ? () => d.isPropertyTax && !d.done ? showPropertyTaxForm(context) : showDeadlineForm(context, existing: d)
          : null,
      child: Row(children: [
        if (s.can('deadlines-edit') && !compact)
          Checkbox(
            value: d.done,
            activeColor: Grimoire.forest,
            onChanged: (v) => d.isPropertyTax && v == true
                ? showPropertyTaxPaid(context, d)
                : s.markDeadlineDone(d, done: v ?? false),
          ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.isPropertyTax ? tr(d.title) : d.title,
                style: TextStyle(fontWeight: FontWeight.w700, decoration: d.done ? TextDecoration.lineThrough : null)),
            Text(
              '${shortDate(d.dueDate)} ${d.dueDate.year} · ${EthiopianDate.fromGregorian(d.dueDate)}'
              '${d.note.isEmpty ? '' : ' · ${d.note}'}'
              '${d.receiptNo.isEmpty ? '' : ' · ${tr('receipt')} ${d.receiptNo}'}',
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
        if (s.can('deadlines-edit') && !compact)
          IconButton(
            tooltip: tr('Remove'),
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => s.deleteDeadline(d),
          ),
      ]),
    );
  }
}
