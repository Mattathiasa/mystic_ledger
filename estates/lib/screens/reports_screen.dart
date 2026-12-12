import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/reports.dart';
import '../models/expense.dart';
import '../models/money.dart';
import '../models/account.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime? _month; // first day of the month shown

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final today = s.today;
    final m = _month ?? DateTime(today.year, today.month, 1);
    final r = buildMonthReport(
      year: m.year,
      month: m.month,
      invoices: s.invoiceViews,
      payments: s.payments,
      expenses: s.expenses,
    );
    final isCurrent = m.year == today.year && m.month == today.month;
    final cats = r.expensesByCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final unitLabels = {for (final u in s.units) u.id: u.label};

    Future<void> export(String what, String csv) async {
      await Clipboard.setData(ClipboardData(text: csv));
      if (context.mounted) {
        showResult(context, '$what for ${monthName(m.month)} copied — paste into Excel or Google Sheets');
      }
    }

    final eyebrow = 'Monthly statement · from ${EthiopianDate.fromGregorian(m)}'
        '${s.isClosed(DateTime(m.year, m.month + 1, 0)) ? ' · closed — figures are final' : ''}';

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('Reports')),
          titleTextStyle: Grimoire.display(28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            IconButton(
              tooltip: tr('Previous month'),
              onPressed: () => setState(() => _month = DateTime(m.year, m.month - 1, 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('${monthName(m.month)} ${m.year}', style: Grimoire.display(20)),
            ),
            IconButton(
              tooltip: tr('Next month'),
              onPressed: isCurrent ? null : () => setState(() => _month = DateTime(m.year, m.month + 1, 1)),
              icon: const Icon(Icons.chevron_right),
            ),
            const SizedBox(width: 8),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
          sliver: SliverList.list(children: [
            Text(tr(eyebrow).toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 24),
            ResponsiveGrid(columns: 4, minItemWidth: 180, gap: 18, children: [
              FigureSlip(label: 'Rent invoiced', amount: r.rentInvoiced, footnote: '+ VAT ${Money.format(r.vatInvoiced)}', tiltDegrees: -0.5, squircle: true),
              FigureSlip(
                label: 'Cash received',
                amount: r.cashIn,
                footnote: '${r.paymentCount} payments${r.reversalCount > 0 ? ' · ${r.reversalCount} reversed' : ''}',
                color: Grimoire.forest,
                tiltDegrees: 0.5,
                background: Grimoire.slip,
                squircle: true,
              ),
              FigureSlip(label: 'Expenses paid', amount: r.cashOut, footnote: 'Approved only', color: Grimoire.oxblood, tiltDegrees: -0.5, squircle: true),
              FigureSlip(
                label: 'Net cash',
                amount: r.netCash,
                footnote: 'Received − expenses',
                color: r.netCash >= 0 ? Grimoire.forest : Grimoire.oxblood,
                tiltDegrees: 0.5,
                background: Grimoire.slip,
                squircle: true,
              ),
            ]),
            const SizedBox(height: 24),
            ResponsiveGrid(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('Statement'),
                const SizedBox(height: 8),
                Slip(
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _line('Rent invoiced (before VAT)', r.rentInvoiced),
                    _line('VAT charged', r.vatInvoiced),
                    _line('Cash received', r.cashIn, color: Grimoire.forest),
                    _line('Expenses paid', -r.cashOut, color: Grimoire.oxblood),
                    const Divider(height: 24, color: Grimoire.slipHighest),
                    _line('Net cash for the month', r.netCash, bold: true),
                    const SizedBox(height: 10),
                    _line('Still owed on rent due by month end', r.outstanding, color: Grimoire.oxblood),
                    _line('VAT position (charged − input)', r.vat.net),
                  ]),
                ),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('Expenses by Category'),
                const SizedBox(height: 8),
                Slip(
                  color: Grimoire.slip,
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (cats.isEmpty) const T('No approved expenses this month.'),
                    for (final c in cats) _line(c.key.label, c.value),
                  ]),
                ),
              ]),
            ]),
            const SizedBox(height: 24),
            Slip(
              color: Grimoire.goldWash,
              tiltDegrees: -0.3,
              squircle: true,
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                T('Export for the Accountant', style: Grimoire.display(22, color: Grimoire.onGoldWash)),
                const SizedBox(height: 4),
                const Text(
                  'Each button copies a table for this month. Paste it into Excel or Google Sheets; numbers stay numbers.',
                  style: TextStyle(color: Grimoire.onGoldWash),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton(
                    onPressed: () => export('Rent roll', rentRollCsv(s.invoiceViews, m.year, m.month)),
                    child: const T('RENT ROLL'),
                  ),
                  FilledButton(
                    onPressed: () => export('Payments', paymentsCsv(s.payments, unitLabels, m.year, m.month)),
                    child: const T('PAYMENTS'),
                  ),
                  FilledButton(
                    onPressed: () => export('Expenses', expensesCsv(s.expenses, m.year, m.month,
                        accountNames: {for (final a in s.accounts) a.id: a.subtitle.isEmpty ? a.type.label : '${a.type.label} · ${a.subtitle}'})),
                    child: const T('EXPENSES'),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _line(String label, Santim amount, {Color color = Grimoire.ink, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: Grimoire.inkSoft, fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
          Text(amount < 0 ? '−${Money.format(-amount)}' : Money.format(amount),
              style: Grimoire.figure(bold ? 17 : 14, color: color, weight: bold ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );
}
