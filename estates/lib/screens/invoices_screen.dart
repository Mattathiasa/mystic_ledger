import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/ledger_math.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  InvoiceStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final all = s.invoiceViews;
    final shown = _filter == null ? all : all.where((v) => v.status == _filter).toList();
    final today = s.today;
    final toIssue = s.invoicesToIssue(today.year, today.month);
    int count(InvoiceStatus st) => all.where((v) => v.status == st).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
      children: [
        PageHeader(
          eyebrow: '${monthName(today.month)} ${today.year} · ${all.where((v) => v.invoice.isFor(today.year, today.month)).length} invoices this month',
          title: 'Rent & Invoices',
          actions: [
            if (s.role.canWrite && toIssue.isNotEmpty)
              OutlinedButton(
                onPressed: () => _issue(context, s, toIssue.length),
                child: Text('ISSUE ${toIssue.length} FOR ${monthName(today.month).toUpperCase()}'),
              ),
            if (s.role.canWrite)
              FilledButton(onPressed: () => showRecordPaymentSheet(context), child: const Text('+ RECORD PAYMENT')),
          ],
        ),
        const SizedBox(height: 20),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip('All · ${all.length}', _filter == null, () => setState(() => _filter = null)),
          for (final st in const [InvoiceStatus.paid, InvoiceStatus.due, InvoiceStatus.partial, InvoiceStatus.overdue])
            _chip('${st.name} · ${count(st)}', _filter == st, () => setState(() => _filter = st)),
        ]),
        const SizedBox(height: 16),
        Slip(
          padding: const EdgeInsets.all(8),
          child: shown.isEmpty
              ? const Padding(padding: EdgeInsets.all(24), child: Text('No invoices here.'))
              : Column(children: [
                  for (final v in shown) ...[
                    _InvoiceRow(view: v, canPay: s.role.canWrite),
                    const SizedBox(height: 6),
                  ],
                ]),
        ),
      ],
    );
  }

  Widget _chip(String text, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(text.toUpperCase()),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
      );

  Future<void> _issue(BuildContext context, EstatesState s, int n) async {
    final today = s.today;
    final label = '${monthName(today.month)} ${today.year}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Issue $n invoices for $label?'),
        content: const Text('One rent invoice per active lease. Invoices cannot be deleted later, only voided.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('ISSUE')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final issued = await s.issueInvoices(today.year, today.month, label);
      if (context.mounted) showResult(context, 'Issued $issued invoices for $label');
    } catch (e) {
      if (context.mounted) showResult(context, 'Could not issue invoices: $e');
    }
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.view, required this.canPay});
  final InvoiceView view;
  final bool canPay;

  @override
  Widget build(BuildContext context) {
    final inv = view.invoice;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final amounts = [
      _cell('RENT', Money.format(inv.rent)),
      _cell('VAT', inv.vat == 0 ? '—' : Money.format(inv.vat)),
      _cell('PAID', Money.format(view.paid), color: Grimoire.forest),
      _cell('BALANCE', Money.format(view.balance), bold: true),
    ];
    return LedgerRow(
      onTap: canPay && view.balance > 0 ? () => showRecordPaymentSheet(context, preselect: view) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(width: 56, child: Text(inv.unitLabel, style: Grimoire.label(size: 13, color: Grimoire.gold))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(inv.tenantName, style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                Text('${inv.number} · due ${shortDate(inv.dueDate)}', style: Grimoire.label(size: 10, weight: FontWeight.w500)),
              ]),
            ),
            if (wide) ...amounts,
            const SizedBox(width: 12),
            Stamp.forStatus(
              view.status,
              text: view.status == InvoiceStatus.overdue ? '${view.daysLate}d late' : null,
            ),
          ]),
          if (!wide) ...[
            const SizedBox(height: 8),
            Row(children: [const SizedBox(width: 56), ...amounts.map((w) => Expanded(child: w))]),
          ],
        ],
      ),
    );
  }

  Widget _cell(String label, String value, {Color color = Grimoire.ink, bool bold = false}) => SizedBox(
        width: 96,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(label, style: Grimoire.label(size: 9)),
          Text(value, style: Grimoire.figure(13, color: color, weight: bold ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );
}

// ── Record a payment ──────────────────────────────────────────────────────

Future<void> showRecordPaymentSheet(BuildContext context, {InvoiceView? preselect}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Grimoire.parchment,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ChangeNotifierProvider.value(
      value: context.read<EstatesState>(),
      child: _RecordPaymentSheet(preselect: preselect),
    ),
  );
}

class _RecordPaymentSheet extends StatefulWidget {
  const _RecordPaymentSheet({this.preselect});
  final InvoiceView? preselect;

  @override
  State<_RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<_RecordPaymentSheet> {
  String? _invoiceId;
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  PaymentMethod _method = PaymentMethod.bank;
  DateTime _receivedOn = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.preselect;
    if (p != null) {
      _invoiceId = p.invoice.id;
      _amount.text = Money.format(p.balance);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final owing = s.owing;
    InvoiceView? selected;
    for (final v in owing) {
      if (v.invoice.id == _invoiceId) selected = v;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('NEW ENTRY', style: Grimoire.label(color: Grimoire.gold)),
            Text('Record a Payment', style: Grimoire.display(28)),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: selected?.invoice.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'UNIT / INVOICE'),
              items: [
                for (final v in owing)
                  DropdownMenuItem(
                    value: v.invoice.id,
                    child: Text(
                      '${v.invoice.unitLabel} · ${v.invoice.tenantName} · ${monthName(v.invoice.month).substring(0, 3)} · owes ${Money.format(v.balance)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() {
                _invoiceId = id;
                final v = owing.firstWhere((x) => x.invoice.id == id);
                _amount.text = Money.format(v.balance);
              }),
            ),
            if (selected != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Grimoire.slip, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Expanded(child: Text('Rent ${Money.format(selected.invoice.rent)}  ·  VAT ${Money.format(selected.invoice.vat)}', style: Grimoire.figure(13, weight: FontWeight.w500))),
                  Text('owes ${Money.format(selected.balance)}', style: Grimoire.figure(13, color: Grimoire.oxblood)),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: Grimoire.figure(28),
              decoration: const InputDecoration(labelText: 'AMOUNT RECEIVED (ETB)', fillColor: Grimoire.goldWash),
            ),
            const SizedBox(height: 14),
            Text('METHOD', style: Grimoire.label()),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in PaymentMethod.values)
                ChoiceChip(
                  label: Text(m.label),
                  selected: _method == m,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _method = m),
                ),
            ]),
            const SizedBox(height: 14),
            TextField(
              controller: _reference,
              decoration: const InputDecoration(labelText: 'BANK / TELEBIRR REFERENCE', hintText: 'e.g. FT26334XXXX'),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _receivedOn,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (d != null) setState(() => _receivedOn = d);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text('Received ${shortDate(_receivedOn)} ${_receivedOn.year}'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving || selected == null ? null : () => _save(s, selected!),
              child: Text(_saving ? 'SEALING…' : 'SEAL THE ENTRY'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sealed entries cannot be edited. Mistakes are fixed with a reversal, so stakeholders see every change.',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(EstatesState s, InvoiceView v) async {
    final amount = Money.parse(_amount.text);
    if (amount == null) {
      setState(() => _error = 'Enter the amount received.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await s.recordPayment(
        invoice: v,
        amount: amount,
        method: _method,
        reference: _reference.text,
        receivedOn: _receivedOn,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Payment of ${Money.format(amount)} sealed for ${v.invoice.unitLabel}')),
      );
    } catch (e) {
      setState(() {
        _saving = false;
        _error = e is ArgumentError ? '${e.message}' : '$e';
      });
    }
  }
}
