import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/ethiopian_calendar.dart';
import '../domain/tax_rules.dart';
import '../models/building.dart';
import '../models/money.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import 'deadlines.dart';

class TaxScreen extends StatelessWidget {
  const TaxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final b = s.building;
    if (b == null) return const Center(child: CircularProgressIndicator());
    final fy = s.fiscalYearStart;
    final est = s.rentalTaxSoFar;
    final vat = s.vatMonths(3);

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
      children: [
        PageHeader(
          eyebrow: 'Fiscal year from ${EthiopianDate.fromGregorian(fy)} (${shortDate(fy)} ${fy.year}) · ETB',
          title: 'The Tax Chamber',
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Grimoire.oxbloodWash, borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ESTIMATE', style: Grimoire.label(color: Grimoire.oxblood)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'These figures follow ${s.rules.label} as the app understands them. '
                'Your accountant confirms rates, deductible expenses and deadlines before anything is filed.',
                style: const TextStyle(color: Color(0xFF410002)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Slip(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(
              spacing: 16,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Rental Income Tax', style: Grimoire.display(22)),
                SegmentedButton<OwnershipType>(
                  segments: const [
                    ButtonSegment(value: OwnershipType.company, label: Text('A COMPANY OWNS IT')),
                    ButtonSegment(value: OwnershipType.individuals, label: Text('INDIVIDUAL CO-OWNERS')),
                  ],
                  emptySelectionAllowed: true,
                  selected: {if (b.ownership != OwnershipType.unset) b.ownership},
                  onSelectionChanged: s.role.canManage
                      ? (sel) {
                          if (sel.isEmpty) return;
                          _changeOwnership(context, s, b, sel.first);
                        }
                      : null,
                ),
              ],
            ),
            if (!s.role.canManage)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('ONLY AN OWNER CAN CHANGE THIS', style: Grimoire.label(size: 9)),
              ),
            const SizedBox(height: 18),
            ResponsiveGrid(columns: 3, minItemWidth: 200, gap: 14, children: [
              _figureBox('Rent invoiced this fiscal year', s.fiscalYearRent, Grimoire.forest),
              _figureBox('Approved expenses (ex VAT)*', -s.fiscalYearExpenses, Grimoire.oxblood),
              _figureBox('Taxable rental income', est?.taxable ?? _atLeastZero(s.fiscalYearRent - s.fiscalYearExpenses), Grimoire.ink),
            ]),
            const SizedBox(height: 20),
            if (b.ownership == OwnershipType.unset)
              const Observation('Choose who owns the building above. The tax differs a lot: a company pays a flat rate, '
                  'individual co-owners are each taxed on their own share with progressive brackets.')
            else if (est == null)
              const Observation('Co-owner shares must add up to 100% before an estimate can be shown.')
            else if (est.ownership == OwnershipType.company)
              Wrap(spacing: 24, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
                GoldFigure(amount: est.total, caption: 'ESTIMATED TAX SO FAR · FLAT ${s.rules.companyRentalRate ~/ 100}%'),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: const Observation('A company pays one flat rate on its taxable rental income. '
                      'Dividends to shareholders are taxed separately.'),
                ),
              ])
            else
              _CoOwnerTable(estimate: est, rules: s.rules, canEdit: s.role.canManage, building: b),
            const SizedBox(height: 12),
            const Text(
              '* Which expenses count, and whether a flat allowance applies when no books are kept, is your accountant\'s call.',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        Slip(
          color: Grimoire.slip,
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('VAT by Month', style: Grimoire.display(22)),
            Text(
              b.vatRegistered
                  ? '${s.rules.vatRate ~/ 100}% · COMMERCIAL UNITS ONLY · HOMES EXEMPT · BY INVOICE MONTH'
                  : 'THE OWNER IS NOT VAT-REGISTERED — NO VAT IS CHARGED',
              style: Grimoire.label(),
            ),
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: Grimoire.label(),
                dataTextStyle: Grimoire.figure(14, weight: FontWeight.w600),
                columns: const [
                  DataColumn(label: Text('MONTH')),
                  DataColumn(label: Text('COMMERCIAL RENT'), numeric: true),
                  DataColumn(label: Text('VAT CHARGED'), numeric: true),
                  DataColumn(label: Text('VAT ON EXPENSES'), numeric: true),
                  DataColumn(label: Text('NET DUE'), numeric: true),
                ],
                rows: [
                  for (final v in vat)
                    DataRow(cells: [
                      DataCell(Text('${monthName(v.month)} ${v.year}')),
                      DataCell(Text(Money.format(v.taxableRent))),
                      DataCell(Text(Money.format(v.outputVat))),
                      DataCell(Text(v.inputVat == 0 ? '—' : '−${Money.format(v.inputVat)}')),
                      DataCell(Text(Money.format(v.net), style: const TextStyle(fontWeight: FontWeight.w800))),
                    ]),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('Deadlines', style: Grimoire.display(20)),
            const SizedBox(height: 8),
            if (s.openDeadlines.isEmpty)
              Text('NONE ENTERED · ADD THE ACCOUNTANT\'S DATES IN ADMIN', style: Grimoire.label(size: 9, color: Grimoire.oxblood))
            else
              for (final d in s.openDeadlines.take(5)) ...[
                DeadlineRow(deadline: d, compact: true),
                const SizedBox(height: 6),
              ],
          ]),
        ),
      ],
    );
  }

  static Santim _atLeastZero(Santim v) => v < 0 ? 0 : v;

  Widget _figureBox(String label, Santim amount, Color color) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Grimoire.parchment, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: Grimoire.label()),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(amount < 0 ? '−${Money.format(-amount)}' : Money.format(amount), style: Grimoire.figure(22, color: color)),
          ),
        ]),
      );

  Future<void> _changeOwnership(BuildContext context, EstatesState s, Building b, OwnershipType t) async {
    var owners = b.coOwners;
    if (t == OwnershipType.individuals && !b.coOwnerSharesValid) {
      final edited = await showCoOwnerEditor(context, b.coOwners);
      if (edited == null) return;
      owners = edited;
    }
    try {
      await s.setOwnership(t, t == OwnershipType.company ? const [] : owners);
    } catch (e) {
      if (context.mounted) showResult(context, '$e');
    }
  }
}

class _CoOwnerTable extends StatelessWidget {
  const _CoOwnerTable({required this.estimate, required this.rules, required this.canEdit, required this.building});
  final RentalTaxEstimate estimate;
  final TaxRules rules;
  final bool canEdit;
  final Building building;

  @override
  Widget build(BuildContext context) {
    return ResponsiveGrid(minItemWidth: 300, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final o in estimate.perOwner) ...[
          LedgerRow(
            child: Row(children: [
              Expanded(child: Text(o.name, style: const TextStyle(fontWeight: FontWeight.w700))),
              SizedBox(width: 56, child: Text('${(o.shareBps / 100).toStringAsFixed(o.shareBps % 100 == 0 ? 0 : 2)}%', style: Grimoire.figure(13, weight: FontWeight.w500))),
              SizedBox(width: 110, child: Text(Money.format(o.taxableShare), textAlign: TextAlign.right, style: Grimoire.figure(13, weight: FontWeight.w500))),
              SizedBox(width: 110, child: Text(Money.format(o.tax), textAlign: TextAlign.right, style: Grimoire.figure(14))),
            ]),
          ),
          const SizedBox(height: 6),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(children: [
            Expanded(child: Text('TOTAL ESTIMATED TAX SO FAR', style: Grimoire.label())),
            Text(Money.format(estimate.total), style: Grimoire.figure(18)),
          ]),
        ),
        if (canEdit)
          TextButton(
            onPressed: () async {
              final s = context.read<EstatesState>();
              final edited = await showCoOwnerEditor(context, building.coOwners);
              if (edited != null) await s.setOwnership(OwnershipType.individuals, edited);
            },
            child: const Text('EDIT CO-OWNERS & SHARES'),
          ),
      ]),
      Slip(
        color: Grimoire.slip,
        tiltDegrees: 0.6,
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('ANNUAL BRACKETS, PER PERSON', style: Grimoire.label(color: Grimoire.gold)),
          const SizedBox(height: 8),
          for (var i = 0; i < rules.individualRentalBrackets.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text(_bracketLabel(i), style: Grimoire.figure(13, weight: FontWeight.w500))),
                Text('${rules.individualRentalBrackets[i].rate ~/ 100}%', style: Grimoire.figure(13)),
              ]),
            ),
        ]),
      ),
    ]);
  }

  String _bracketLabel(int i) {
    final b = rules.individualRentalBrackets;
    final lower = i == 0 ? 0 : b[i - 1].upTo! + 100; // +1 birr
    final upper = b[i].upTo;
    if (upper == null) return 'Over ${Money.format(b[i - 1].upTo!)}';
    return '${Money.format(lower)} – ${Money.format(upper)}';
  }
}

/// Edits co-owner names and shares; returns null when cancelled.
Future<List<CoOwner>?> showCoOwnerEditor(BuildContext context, List<CoOwner> current) {
  return showDialog<List<CoOwner>>(
    context: context,
    builder: (_) => _CoOwnerEditor(initial: current),
  );
}

class _CoOwnerEditor extends StatefulWidget {
  const _CoOwnerEditor({required this.initial});
  final List<CoOwner> initial;

  @override
  State<_CoOwnerEditor> createState() => _CoOwnerEditorState();
}

class _CoOwnerEditorState extends State<_CoOwnerEditor> {
  late final List<(TextEditingController, TextEditingController)> _rows = [
    for (final o in widget.initial)
      (TextEditingController(text: o.name), TextEditingController(text: (o.shareBps / 100).toString())),
    if (widget.initial.isEmpty) (TextEditingController(), TextEditingController()),
  ];

  @override
  void dispose() {
    for (final (a, b) in _rows) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  int _bps(String text) => ((double.tryParse(text.trim()) ?? 0) * 100).round();

  @override
  Widget build(BuildContext context) {
    final total = _rows.fold<int>(0, (t, r) => t + _bps(r.$2.text));
    final valid = total == 10000 && _rows.every((r) => r.$1.text.trim().isNotEmpty);
    return AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: Text('Co-owners', style: Grimoire.display(24)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in _rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(flex: 3, child: TextField(controller: r.$1, decoration: const InputDecoration(labelText: 'NAME'), onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: r.$2,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'SHARE %'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
            ),
          Row(children: [
            TextButton(
              onPressed: () => setState(() => _rows.add((TextEditingController(), TextEditingController()))),
              child: const Text('+ ADD CO-OWNER'),
            ),
            const Spacer(),
            Text('${(total / 100).toStringAsFixed(2)}%',
                style: Grimoire.figure(14, color: total == 10000 ? Grimoire.forest : Grimoire.oxblood)),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, [
                    for (final r in _rows) CoOwner(name: r.$1.text.trim(), shareBps: _bps(r.$2.text)),
                  ])
              : null,
          child: const Text('SAVE'),
        ),
      ],
    );
  }
}
