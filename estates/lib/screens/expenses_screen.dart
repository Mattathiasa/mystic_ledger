import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/expense.dart';
import '../models/money.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/account_picker.dart';
import '../widgets/responsive.dart';

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final today = s.today;
    final pending = s.expenses.where((e) => e.status == ExpenseStatus.pending).toList();
    final thisMonth = s.expenses
        .where((e) => e.spentOn.year == today.year && e.spentOn.month == today.month && e.counts)
        .toList();
    final byCat = <ExpenseCategory, Santim>{};
    for (final e in thisMonth) {
      byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
    }
    final cats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = thisMonth.fold<int>(0, (t, e) => t + e.amount);
    final biggest = cats.isEmpty ? 1 : cats.first.value;

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('Expenses'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            AdaptiveActions(actions: [
              if (s.can('expenses-enter'))
                AdaptiveAction(
                  label: tr('Add an expense'),
                  wide: FilledButton(onPressed: () => showAddExpenseSheet(context), child: const T('+ ADD EXPENSE')),
                  onSelected: () => showAddExpenseSheet(context),
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(tr('${monthName(today.month)} ${today.year} · where the money went').toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 22),
            if (pending.isNotEmpty) ...[
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                GroupHeading(
                  "Awaiting the Owner's Seal",
                  subtitle: 'Expenses of ${Money.format(s.building?.approvalThreshold ?? 0)} or more need approval',
                ),
                const SizedBox(height: 8),
                Slip(
                  color: Grimoire.goldWash,
                  tiltDegrees: -0.4,
                  raised: true,
                  squircle: true,
                  padding: const EdgeInsets.all(22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final e in pending) ...[
                      _PendingRow(expense: e, canDecide: s.canApprove),
                      const SizedBox(height: 8),
                    ],
                  ]),
                ),
              ]),
              const SizedBox(height: 24),
            ],
            ResponsiveGrid(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('By Category'),
                const SizedBox(height: 8),
                Slip(
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: Money.format(total), style: Grimoire.figure(28, color: Grimoire.oxblood)),
                      TextSpan(text: '  ETB APPROVED', style: Grimoire.label(size: 11)),
                    ])),
                    const SizedBox(height: 16),
                    if (cats.isEmpty) const T('Nothing spent this month yet.'),
                    for (final c in cats)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(tr(c.key.label), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                            Text(Money.format(c.value), style: Grimoire.figure(13)),
                          ]),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: c.value / biggest,
                              minHeight: 8,
                              backgroundColor: Grimoire.slipHighest,
                              color: Grimoire.oxblood,
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('The Expense Scroll', subtitle: 'Newest first'),
                const SizedBox(height: 8),
                Slip(
                  color: Grimoire.slip,
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, e) in s.expenses.where((e) => e.status != ExpenseStatus.pending).toList().indexed) ...[
                      StaggeredEntrance(index: i, child: _ExpenseRow(expense: e)),
                      const SizedBox(height: 8),
                    ],
                  ]),
                ),
              ]),
            ]),
          ]),
        ),
      ],
    );
  }
}

class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.expense, required this.canDecide});
  final Expense expense;
  final bool canDecide;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final stillNeeded = s.approvalsStillNeeded(expense);
    final alreadyMine = s.hasApproved(expense);
    Future<void> decide(bool approve) async {
      try {
        await s.decideExpense(expense, approve: approve);
        if (context.mounted) showResult(context, '${approve ? 'Approved' : 'Rejected'} "${expense.title}"');
      } catch (e) {
        if (context.mounted) showResult(context, '$e');
      }
    }

    return LedgerRow(
      color: Colors.transparent,
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(expense.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${expense.category.label} · by ${expense.createdByName} · ${shortDate(expense.spentOn)}',
                style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
            // Who has already said yes, so the second owner knows what they
            // are joining rather than guessing.
            if (expense.approvals.isNotEmpty)
              Text(
                '${tr('APPROVED BY')} ${expense.approvals.values.map((a) => a.name).join(', ').toUpperCase()}'
                '${stillNeeded > 0 ? ' · ${tr('NEEDS')} $stillNeeded ${tr('MORE')}' : ''}',
                style: Grimoire.label(size: 9, color: Grimoire.gold),
              ),
          ]),
          // The amount and the buttons are separate wrap entries, so a phone
          // drops the buttons onto their own line instead of squeezing them.
          Text(Money.format(expense.amount), style: Grimoire.figure(18)),
          if (canDecide && !alreadyMine)
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Grimoire.forest),
                onPressed: () => decide(true),
                child: Text(tr(stillNeeded > 1 ? 'APPROVE · 1 OF 2' : 'APPROVE')),
              ),
              TextButton(onPressed: () => decide(false), child: const T('REJECT')),
            ])
          else if (canDecide && alreadyMine)
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              T('WAITING FOR ANOTHER OWNER', style: Grimoire.label(color: Grimoire.onGoldWash)),
              TextButton(onPressed: () => decide(false), child: const T('REJECT')),
            ])
          else
            T('WAITING FOR OWNER', style: Grimoire.label(color: Grimoire.onGoldWash)),
        ],
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({required this.expense});
  final Expense expense;

  @override
  Widget build(BuildContext context) {
    final rejected = expense.status == ExpenseStatus.rejected;
    final account = context.read<EstatesState>().accountName(expense.accountId);
    return LedgerRow(
      color: Colors.transparent,
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Grimoire.oxbloodWash, borderRadius: BorderRadius.circular(10)),
          child: Text(expense.category.tag, style: Grimoire.label(size: 12, color: Grimoire.oxblood)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(expense.title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  decoration: rejected ? TextDecoration.lineThrough : null,
                )),
            Text(
              '${shortDate(expense.spentOn).toUpperCase()} · ${expense.createdByName.toUpperCase()}'
              '${expense.decidedByName != null ? ' · ${rejected ? 'REJECTED' : 'APPROVED'} BY ${expense.decidedByName!.toUpperCase()}' : ''}'
              '${expense.inputVat > 0 ? ' · VAT ${Money.format(expense.inputVat)}' : ''}',
              style: Grimoire.label(size: 9, weight: FontWeight.w500),
            ),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('−${Money.format(expense.amount)}', style: Grimoire.figure(14, color: rejected ? Grimoire.inkSoft : Grimoire.oxblood)),
          Text(account.toUpperCase(), style: Grimoire.label(size: 9, weight: FontWeight.w500)),
        ]),
      ]),
    );
  }
}

// ── Add an expense ────────────────────────────────────────────────────────

Future<void> showAddExpenseSheet(BuildContext context) => showGrimoireSheet<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<EstatesState>(),
        child: const _AddExpenseSheet(),
      ),
    );

class _AddExpenseSheet extends StatefulWidget {
  const _AddExpenseSheet();

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _amount = TextEditingController();
  final _title = TextEditingController();
  ExpenseCategory _category = ExpenseCategory.repairs;
  String? _accountId;
  final _withheld = TextEditingController();
  final _receipt = TextEditingController();
  bool _withholds = false;
  bool _vatInvoice = false;
  int? _floor;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _withheld.dispose();
    _receipt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final amount = Money.parse(_amount.text);
    final threshold = s.building?.approvalThreshold ?? 0;
    // Any spend over the threshold now needs two owners, including one an
    // owner enters themselves.
    final needsApproval = amount != null && amount >= threshold;
    final suggested = amount == null ? 0 : s.suggestedSupplierWithholding(amount, _category);
    // A phone gives the fields the whole width: two side by side leave about
    // 150px each, which the floor dropdown and the account picker cannot draw.
    final compact = isCompact(context);
    final side = compact ? 16.0 : 24.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(side, 20, side, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            T('NEW ENTRY', style: Grimoire.label(color: Grimoire.gold)),
            T('Add an Expense', style: Grimoire.display(28)),
            const SizedBox(height: 16),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: Grimoire.figure(28, color: Grimoire.oxblood),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('AMOUNT PAID (ETB, VAT INCLUDED)'), fillColor: Grimoire.oxbloodWash),
            ),
            const SizedBox(height: 12),
            TextField(controller: _title, decoration: InputDecoration(labelText: tr('WHAT FOR'))),
            const SizedBox(height: 14),
            T('CATEGORY', style: Grimoire.label()),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in ExpenseCategory.values)
                ChoiceChip(
                  label: Text(tr(c.label)),
                  selected: _category == c,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ]),
            const SizedBox(height: 14),
            if (compact) ...[
              floorField(s),
              const SizedBox(height: 10),
              accountField(s),
            ] else
              Row(children: [
                Expanded(child: floorField(s)),
                const SizedBox(width: 10),
                Expanded(child: accountField(s)),
              ]),
            // Supplier withholding. Only offered once the bill passes the
            // threshold for what it is — goods and services differ.
            if (suggested > 0) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _withholds,
                onChanged: (v) => setState(() {
                  _withholds = v;
                  if (v && _withheld.text.trim().isEmpty) {
                    _withheld.text = Money.format(suggested);
                  }
                }),
                title: Text('${tr('Withhold')} ${s.rules.withholdingRate / 100}% '
                    '${tr('for the tax office')}'),
                subtitle: Text(
                  '${tr('The supplier is paid')} '
                  '${Money.format((Money.parse(_amount.text) ?? 0) - (Money.parse(_withheld.text) ?? 0))}',
                ),
              ),
              if (_withholds) ...[
                if (compact) ...[
                  withheldField(),
                  const SizedBox(height: 10),
                  receiptField(),
                ] else
                  Row(children: [
                    Expanded(child: withheldField()),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: receiptField()),
                  ]),
              ],
            ],
            const SizedBox(height: 6),
            CheckboxListTile(
              value: _vatInvoice,
              onChanged: (v) => setState(() => _vatInvoice = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const T('VAT invoice received'),
              subtitle: Text(
                amount != null && _vatInvoice
                    ? 'Input VAT ${Money.format(Money.vatInsideGross(amount, s.rules.vatRate))} can offset VAT owed'
                    : 'Tick if the supplier gave a VAT receipt',
              ),
            ),
            if (needsApproval)
              Transform.rotate(
                angle: Grimoire.tilt(0.4),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Grimoire.goldWash, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    '${Money.format(threshold)} or more — an owner must approve this before it counts.',
                    style: const TextStyle(color: Grimoire.onGoldWash, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : () => _save(s),
              child: Text(_saving ? 'SEALING…' : needsApproval ? 'SEND FOR APPROVAL' : 'SEAL THE ENTRY'),
            ),
          ],
        ),
      ),
    );
  }

  Widget floorField(EstatesState s) => DropdownButtonFormField<int?>(
        initialValue: _floor,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('WHERE')),
        items: [
          const DropdownMenuItem<int?>(value: null, child: T('Whole building')),
          for (var f = 1; f <= (s.building?.floorCount ?? 10); f++)
            DropdownMenuItem<int?>(value: f, child: Text('Floor $f')),
        ],
        onChanged: (v) => setState(() => _floor = v),
      );

  Widget accountField(EstatesState s) => AccountPicker(
        accounts: s.accounts,
        value: _accountId ?? s.accounts.firstOrNull?.id,
        label: 'PAID FROM',
        onChanged: (v) => setState(() => _accountId = v),
      );

  Widget withheldField() => TextField(
        controller: _withheld,
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: tr('WITHHELD (ETB)')),
      );

  Widget receiptField() => TextField(
        controller: _receipt,
        decoration: InputDecoration(labelText: tr('WITHHOLDING RECEIPT NO.')),
      );

  Future<void> _save(EstatesState s) async {
    final amount = Money.parse(_amount.text);
    if (amount == null || _title.text.trim().isEmpty) {
      setState(() => _error = amount == null ? 'Enter the amount paid.' : 'Say what it was for.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await s.addExpense(
        title: _title.text,
        category: _category,
        amount: amount,
        hasVatInvoice: _vatInvoice,
        accountId: _accountId ?? s.accounts.firstOrNull?.id ?? '',
        withheldSantim: _withholds ? (Money.parse(_withheld.text) ?? 0) : 0,
        withholdingReceiptNo: _withholds ? _receipt.text : '',
        spentOn: DateTime.now(),
        floor: _floor,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('Expense "${_title.text.trim()}" recorded')));
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }
}
