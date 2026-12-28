import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../widgets/ethiopian_date_field.dart';
import '../domain/ledger_math.dart';
import '../domain/sms_payment.dart';
import 'reminders.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import '../widgets/account_picker.dart';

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

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('Rent & Invoices'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            AdaptiveActions(actions: [
              if (s.can('invoices-issue') && toIssue.isNotEmpty)
                AdaptiveAction(
                  label: 'Issue ${toIssue.length} for ${monthName(today.month)}',
                  wide: OutlinedButton(
                    onPressed: () => _issue(context, s, toIssue.length),
                    child: Text('ISSUE ${toIssue.length} FOR ${monthName(today.month).toUpperCase()}'),
                  ),
                  onSelected: () => _issue(context, s, toIssue.length),
                ),
              if (s.can('invoices-issue') && s.can('messages') && s.owing.isNotEmpty)
                AdaptiveAction(
                  label: tr('Reminders'),
                  wide: OutlinedButton(onPressed: () => showRemindersList(context), child: const T('REMINDERS')),
                  onSelected: () => showRemindersList(context),
                ),
              if (s.can('payments-record'))
                AdaptiveAction(
                  label: tr('Record a payment'),
                  wide: FilledButton(onPressed: () => showRecordPaymentSheet(context), child: const T('+ RECORD PAYMENT')),
                  onSelected: () => showRecordPaymentSheet(context),
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(
              tr('${monthName(today.month)} ${today.year} · ${all.where((v) => !v.invoice.voided && v.invoice.isFor(today.year, today.month)).length} invoices this month').toUpperCase(),
              style: Grimoire.label(size: 11),
            ),
            const SizedBox(height: 20),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip('All · ${all.length}', _filter == null, () => setState(() => _filter = null)),
              for (final st in const [InvoiceStatus.paid, InvoiceStatus.due, InvoiceStatus.partial, InvoiceStatus.overdue])
                _chip('${st.name} · ${count(st)}', _filter == st, () => setState(() => _filter = st)),
              // Most buildings never void one, so the chip waits until there is.
              if (count(InvoiceStatus.voided) > 0)
                _chip('${tr('VOID')} · ${count(InvoiceStatus.voided)}', _filter == InvoiceStatus.voided,
                    () => setState(() => _filter = InvoiceStatus.voided)),
            ]),
            const SizedBox(height: 16),
            Slip(
              padding: const EdgeInsets.all(8),
              squircle: true,
              child: shown.isEmpty
                  ? const Padding(padding: EdgeInsets.all(24), child: T('No invoices here.'))
                  : Column(children: [
                      for (final (i, v) in shown.indexed) ...[
                        StaggeredEntrance(index: i, child: _InvoiceRow(
                            view: v,
                            canPay: s.can('payments-record'),
                            // A paid invoice is voided from its unit, where the
                            // payment to reverse first is on the same page.
                            onVoid: v.paid == 0 && s.canVoid(v.invoice) ? () => showVoidInvoice(context, v) : null,
                          )),
                        const SizedBox(height: 6),
                      ],
                    ]),
            ),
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
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Issue $n invoices for $label?'),
        content: const T('One invoice per active rental; daily rent is charged for its days. Invoices cannot be deleted later, only voided.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('ISSUE')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final issued = await s.issueInvoices(today.year, today.month, label);
      if (context.mounted) showSuccess(context, 'Issued $issued invoices for $label');
    } catch (e) {
      if (context.mounted) showResult(context, 'Could not issue invoices: $e');
    }
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.view, required this.canPay, this.onVoid});
  final InvoiceView view;
  final bool canPay;
  final VoidCallback? onVoid;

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
    final tappable = canPay && view.balance > 0;
    return LedgerRow(
      color: Colors.transparent,
      onTap: tappable ? () => showRecordPaymentSheet(context, preselect: view) : null,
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
            if (onVoid != null)
              IconButton(
                tooltip: tr('Void this invoice'),
                icon: const Icon(Icons.block, size: 18),
                onPressed: onVoid,
              ),
            if (tappable) ...[
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
            ],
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

// ── Void an invoice ───────────────────────────────────────────────────────

/// Asks why, then voids [view]'s invoice. One with money on it says what has
/// to be reversed first instead.
Future<void> showVoidInvoice(BuildContext context, InvoiceView view) async {
  final s = context.read<EstatesState>();
  final inv = view.invoice;
  if (view.paid != 0) {
    await showGrimoireDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: T('Reverse the payment first', style: Grimoire.display(22)),
        content: Text('${Money.format(view.paid)} ${tr('has been paid on this invoice. Reverse that payment under '
            'Payment History on the unit, then void the invoice.')}'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const T('OK'))],
      ),
    );
    return;
  }
  final reason = TextEditingController();
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text('${tr('Void')} ${inv.number}?', style: Grimoire.display(22)),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${inv.tenantName} · ${invoiceLabel(inv)} · ${Money.format(inv.total)} ETB',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const T('The tenant no longer owes it. It stays in the ledger marked void, and this cannot be undone.'),
            const SizedBox(height: 8),
            T(
              inv.isDaily
                  ? 'If the stay got shorter or longer, change its last day and the right days can be invoiced. The same days cannot be invoiced again.'
                  : inv.isOpening
                      ? 'An opening balance cannot be entered again for this rental.'
                      : 'This month cannot be invoiced again for this rental.',
              style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              decoration: InputDecoration(labelText: tr('REASON (REQUIRED)')),
              onChanged: (_) => setLocal(() {}),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(
            onPressed: reason.text.trim().isEmpty ? null : () => Navigator.pop(c, true),
            child: const T('VOID INVOICE'),
          ),
        ],
      ),
    ),
  );
  final text = reason.text;
  reason.dispose();
  if (ok != true || !context.mounted) return;
  try {
    await s.voidInvoice(inv, reason: text);
    if (context.mounted) showSuccess(context, 'Invoice voided');
  } catch (e) {
    if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : 'Could not void it: $e');
  }
}

// ── Record a payment ──────────────────────────────────────────────────────

/// [preselect] picks the unit; the amount is spread over that unit's unpaid
/// invoices, oldest first.
Future<void> showRecordPaymentSheet(BuildContext context, {InvoiceView? preselect}) {
  return showGrimoireSheet<void>(
    context: context,
    builder: (_) => ChangeNotifierProvider.value(
      value: context.read<EstatesState>(),
      child: RecordPaymentSheet(unitId: preselect?.invoice.unitId),
    ),
  );
}

class RecordPaymentSheet extends StatefulWidget {
  const RecordPaymentSheet({super.key, this.unitId});
  final String? unitId;

  @override
  State<RecordPaymentSheet> createState() => RecordPaymentSheetState();
}

class RecordPaymentSheetState extends State<RecordPaymentSheet> {
  String? _unitId;
  final amount = TextEditingController();
  final reference = TextEditingController();
  PaymentMethod method = PaymentMethod.bank;
  DateTime receivedOn = DateTime.now();
  String? _accountId;
  final withheld = TextEditingController();
  final receipt = TextEditingController();
  bool _withholds = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _unitId = widget.unitId;
    if (_unitId != null) {
      final s = context.read<EstatesState>();
      amount.text = Money.format(_owed(s, _unitId!));
    }
  }

  @override
  void dispose() {
    amount.dispose();
    reference.dispose();
    withheld.dispose();
    receipt.dispose();
    super.dispose();
  }

  static Santim _owed(EstatesState s, String unitId) =>
      s.owingFor(unitId).fold<int>(0, (t, v) => t + v.balance);

  /// Used by the bank-SMS prefill: choose a unit and fill the fields.
  void prefill({String? unitId, Santim? amountValue, PaymentMethod? via, String? ref, DateTime? on}) {
    setState(() {
      if (unitId != null) _unitId = unitId;
      if (amountValue != null) amount.text = Money.format(amountValue);
      if (via != null) method = via;
      if (ref != null) reference.text = ref;
      if (on != null) receivedOn = on;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final owingUnits = <String, List<InvoiceView>>{};
    for (final v in s.owing) {
      (owingUnits[v.invoice.unitId] ??= []).add(v);
    }
    final unitIds = owingUnits.keys.toList()
      ..sort((a, b) => owingUnits[a]!.first.invoice.unitLabel.compareTo(owingUnits[b]!.first.invoice.unitLabel));
    final selected = _unitId != null && owingUnits.containsKey(_unitId) ? _unitId : null;
    final parsed = Money.parse(amount.text);

    Map<String, Santim>? preview;
    String? previewError;
    if (selected != null && parsed != null) {
      try {
        preview = allocateOldestFirst(owingUnits[selected]!, parsed);
      } on ArgumentError catch (e) {
        previewError = '${e.message}';
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            T('NEW ENTRY', style: Grimoire.label(color: Grimoire.gold)),
            T('Record a Payment', style: Grimoire.display(28)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _fromSms(s, owingUnits),
                icon: const Icon(Icons.sms_outlined, size: 18),
                label: const T('FILL FROM A BANK SMS'),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey(selected),
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('UNIT / TENANT')),
              items: [
                for (final id in unitIds)
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      '${owingUnits[id]!.first.invoice.unitLabel} · ${owingUnits[id]!.first.invoice.tenantName} · owes ${Money.format(_owed(s, id))}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() {
                _unitId = id;
                if (id != null) amount.text = Money.format(_owed(s, id));
              }),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: Grimoire.figure(28),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('AMOUNT RECEIVED (ETB)'), fillColor: Grimoire.goldWash),
            ),
            if (selected != null && (preview != null || previewError != null)) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Grimoire.slip, borderRadius: BorderRadius.circular(12)),
                child: previewError != null
                    ? Text(previewError, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600))
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        T('APPLIED OLDEST FIRST', style: Grimoire.label(size: 9)),
                        const SizedBox(height: 4),
                        for (final v in owingUnits[selected]!)
                          if (preview![v.invoice.id] != null)
                            Row(children: [
                              Expanded(
                                child: Text(invoiceLabel(v.invoice),
                                    style: const TextStyle(fontSize: 13)),
                              ),
                              Text(
                                '${Money.format(preview[v.invoice.id]!)}'
                                '${preview[v.invoice.id]! < v.balance ? '  (of ${Money.format(v.balance)})' : ''}',
                                style: Grimoire.figure(13, weight: FontWeight.w600),
                              ),
                            ]),
                      ]),
              ),
            ],
            const SizedBox(height: 14),
            T('METHOD', style: Grimoire.label()),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in PaymentMethod.values)
                ChoiceChip(
                  label: Text(tr(m.label)),
                  selected: method == m,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => method = m),
                ),
            ]),
            const SizedBox(height: 14),
            // Where the money landed. Required: a balance nobody can tie to
            // an account cannot be checked against a statement.
            AccountPicker(
              accounts: s.accounts,
              value: _accountId ?? s.accounts.firstOrNull?.id,
              label: 'INTO WHICH ACCOUNT',
              onChanged: (v) => setState(() => _accountId = v),
            ),
            if (selected != null && s.suggestedWithholding(selected) > 0) ...[
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _withholds,
                onChanged: (v) => setState(() {
                  _withholds = v;
                  // Offer the figure rather than make them work it out, but
                  // leave it editable: the tenant's receipt is what counts.
                  if (v && withheld.text.trim().isEmpty) {
                    withheld.text = Money.format(s.suggestedWithholding(selected));
                  }
                }),
                title: Text(
                  '${tr('Tenant withheld')} ${s.rules.withholdingRate / 100}% ${tr('for tax')}',
                ),
              ),
              if (_withholds) ...[
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: withheld,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(labelText: tr('WITHHELD (ETB)')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: receipt,
                      decoration: InputDecoration(labelText: tr('WITHHOLDING RECEIPT NO.')),
                    ),
                  ),
                ]),
                _SettlementLine(
                  cash: Money.parse(amount.text) ?? 0,
                  withheld: Money.parse(withheld.text) ?? 0,
                  owed: s.owingFor(selected).fold<int>(0, (t, v) => t + v.balance),
                ),
              ],
            ],
            const SizedBox(height: 14),
            TextField(
              controller: reference,
              decoration: InputDecoration(labelText: tr('BANK / TELEBIRR REFERENCE'), hintText: tr('e.g. FT26334XXXX')),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () async {
                final closed = s.closedThrough;
                final first = closed == null ? DateTime(2020) : DateTime(closed.year, closed.month, closed.day + 1);
                final d = await pickDate(context, initial: receivedOn.isBefore(first) ? first : receivedOn);
                if (d != null) setState(() => receivedOn = d);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text('Received ${shortDate(receivedOn)} ${receivedOn.year}'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving || selected == null || preview == null ? null : () => _save(s, selected),
              child: Text(tr(_saving ? 'SEALING…' : 'SEAL THE ENTRY')),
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

  /// Paste a CBE / Telebirr / Awash alert; fill amount, method, reference
  /// and — when the payer's name clearly matches — the tenant.
  Future<void> _fromSms(EstatesState s, Map<String, List<InvoiceView>> owingUnits) async {
    final text = TextEditingController();
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: T('Paste the Bank SMS', style: Grimoire.display(22)),
        content: TextField(
          controller: text,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          decoration: InputDecoration(hintText: tr('Your Account … has been credited by … with ETB …')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('READ IT')),
        ],
      ),
    );
    final body = text.text;
    text.dispose();
    if (ok != true || body.trim().isEmpty || !mounted) return;
    final tenants = {for (final e in owingUnits.entries) e.key: e.value.first.invoice.tenantName};
    final p = readPaymentSms(body, tenants);
    prefill(unitId: p.unitId, amountValue: p.amount, via: p.method, ref: p.reference);
    final notes = <String>[
      if (p.bank == null) 'Bank not recognised — check every field.',
      if (!p.incoming) 'This SMS looks like money going OUT, not a rent payment.',
      if (p.amount == null) 'No amount found.',
      if (p.unitId == null)
        p.payer == null ? 'No payer name found — choose the unit.' : 'Could not match "${p.payer}" to a tenant — choose the unit.',
    ];
    setState(() => _error = notes.isEmpty ? null : notes.join(' '));
  }

  Future<void> _save(EstatesState s, String unitId) async {
    final value = Money.parse(amount.text);
    if (value == null) {
      setState(() => _error = 'Enter the amount received.');
      return;
    }
    final account = _accountId ?? s.accounts.firstOrNull?.id;
    if (account == null) {
      setState(() => _error = 'There are no accounts yet. An owner adds them in Admin.');
      return;
    }
    final wht = !_withholds ? 0 : (Money.parse(withheld.text) ?? 0);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await s.recordPayment(
        unitId: unitId,
        amount: value,
        method: method,
        reference: reference.text,
        receivedOn: receivedOn,
        accountId: account,
        withheldSantim: wht,
        withholdingReceiptNo: _withholds ? receipt.text : '',
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('Payment of ${Money.format(value)} sealed')));
    } catch (e) {
      setState(() {
        _saving = false;
        _error = e is ArgumentError ? '${e.message}' : '$e';
      });
    }
  }
}

/// "134,400 cash + 3,600 withheld = invoice settled ✓" — the design's running
/// check, so nobody has to add it up in their head before sealing.
class _SettlementLine extends StatelessWidget {
  const _SettlementLine({required this.cash, required this.withheld, required this.owed});

  final Santim cash;
  final Santim withheld;
  final Santim owed;

  @override
  Widget build(BuildContext context) {
    final settled = cash + withheld;
    if (settled <= 0) return const SizedBox.shrink();
    final full = settled >= owed;
    final over = settled > owed;
    final tone = over ? Grimoire.oxblood : (full ? Grimoire.forest : Grimoire.inkSoft);
    final tail = over
        ? '${tr('more than the')} ${Money.format(owed)} ${tr('owed')}'
        : (full ? tr('invoice settled') : '${tr('of')} ${Money.format(owed)} ${tr('owed')}');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        '${Money.format(cash)} ${tr('cash')} + ${Money.format(withheld)} ${tr('withheld')}'
        ' = ${Money.format(settled)} · $tail${full && !over ? ' ✓' : ''}',
        style: Grimoire.figure(13, color: tone),
      ),
    );
  }
}
