import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/dates.dart';
import '../domain/reports.dart';
import '../domain/shares.dart';
import '../domain/tax_center.dart';
import '../domain/tax_rules.dart';
import '../models/building.dart';
import '../models/money.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import 'deadlines.dart';
import 'shell.dart';

/// Every tax the building owes, worked out from entries it has already made.
///
/// Nothing here invents a date. A filing or payment deadline appears only
/// when the accountant has entered it (Admin → Deadlines), and the app never
/// claims a return was filed — it can only know what was handed over, which
/// for payroll it does.
/// Copies the month's tax pack for the accountant. Shared by the wide
/// button and the phone's menu entry.
Future<void> _copyPack(BuildContext context, EstatesState s, DateTime month, List<MonthlyReturn> returns) async {
  await Clipboard.setData(ClipboardData(
    text: taxPackCsv(
      year: month.year,
      month: month.month,
      returns: returns,
      quarters: s.quarters,
      reckoning: s.yearSoFar,
      payrollHidden: !s.canSeePayroll,
    ),
  ));
  if (context.mounted) showResult(context, 'Copied — paste into Excel or Google Sheets for the accountant');
}

class TaxScreen extends StatefulWidget {
  const TaxScreen({super.key});

  @override
  State<TaxScreen> createState() => _TaxScreenState();
}

class _TaxScreenState extends State<TaxScreen> {
  /// Which month the returns table shows. Null until the first build.
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final b = s.building;
    if (b == null) return const Center(child: CircularProgressIndicator());

    final fy = s.fiscalYearStart;
    // The month just gone is the one with returns to file.
    final latest = DateTime(s.today.year, s.today.month - 1);
    final month = _month ?? latest;
    final returns = s.returnsFor(month.year, month.month);
    final filed = returns.where((r) => r.state == FilingState.paid).length;
    final toFile = returns.where((r) => r.state != FilingState.nothing).length;

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('The Tax Chamber'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            AdaptiveActions(actions: [
              if (s.can('export'))
                AdaptiveAction(
                  label: tr('Export for the accountant'),
                  wide: OutlinedButton(
                    onPressed: () => _copyPack(context, s, month, returns),
                    child: const T('EXPORT FOR ACCOUNTANT'),
                  ),
                  onSelected: () => _copyPack(context, s, month, returns),
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            // The whole span, in both calendars: a fiscal year is Hamle 1 to
            // Sene 30, and a start date with no end is half the sentence.
            Text(
              tr('${tr('Fiscal year')} ${fiscalYearName(fy)} · ${fiscalYearSpan(fy)} · ETB').toUpperCase(),
              style: Grimoire.label(size: 11),
            ),
            const SizedBox(height: 18),
            Slip(
              color: Grimoire.oxbloodWash,
              squircle: true,
              padding: const EdgeInsets.all(16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                T('ESTIMATE', style: Grimoire.label(color: Grimoire.oxblood)),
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
            _WhoPays(state: s, building: b),
            const SizedBox(height: 22),
            _EveryMonth(
              returns: returns,
              month: month,
              latest: latest,
              filed: filed,
              toFile: toFile,
              onPick: (m) => setState(() => _month = m),
            ),
            const SizedBox(height: 22),
            if (b.ownership == OwnershipType.company)
              ResponsiveGrid(minItemWidth: 360, children: [
                _PaidEarly(state: s),
                _YearlyReckoning(state: s),
              ])
            else
              _RentalIncomeTax(state: s, building: b),
            const SizedBox(height: 22),
            _PropertyTax(state: s),
            const SizedBox(height: 22),
            _BothWays(state: s, month: month),
            const SizedBox(height: 22),
            _VatByMonth(state: s, building: b),
          ]),
        ),
      ],
    );
  }
}

/// The one tax that is on the building itself: paid to the government once a
/// year, for an amount and on a date somebody entered.
class _PropertyTax extends StatelessWidget {
  const _PropertyTax({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final due = s.propertyTaxDue, paid = s.propertyTaxPaid;
    final can = s.can('deadlines-edit');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('Property Tax', subtitle: 'Paid to the government once a year'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Full width even before anything is entered, like the cards around it.
          const SizedBox(width: double.infinity),
          if (due == null)
            const T('Not set up yet. Enter the amount and the due date once, and it comes back every year.')
          else
            DeadlineRow(deadline: due, compact: true),
          if (paid != null) ...[
            const SizedBox(height: 10),
            Text(
              '${tr('Last paid')} ${paid.doneAt == null ? '' : '${shortDate(paid.doneAt!)} ${paid.doneAt!.year} · '}'
              '${paid.amount == null ? '' : '${Money.format(paid.amount!)} · '}${tr('receipt')} ${paid.receiptNo}',
              style: Grimoire.label(size: 10, color: Grimoire.forest),
            ),
          ],
          if (can) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (due == null)
                FilledButton(onPressed: () => showPropertyTaxForm(context), child: const T('SET UP PROPERTY TAX'))
              else ...[
                FilledButton(onPressed: () => showPropertyTaxPaid(context, due), child: const T('MARK PAID')),
                OutlinedButton(onPressed: () => showPropertyTaxForm(context), child: const T('CHANGE')),
              ],
            ]),
          ],
          if (due != null) ...[
            const SizedBox(height: 10),
            const T(
              'Marking it paid keeps the receipt; it does not move money. Record the payment itself under '
              'Expenses, in the Property tax category.',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
            ),
          ],
        ]),
      ),
    ]);
  }
}

/// The design's strip: what this building is, in tax terms, with everything
/// read off its own settings.
class _WhoPays extends StatelessWidget {
  const _WhoPays({required this.state, required this.building});
  final EstatesState state;
  final Building building;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final staff = s.activeStaff.length;
    final chips = <String>[
      switch (building.ownership) {
        OwnershipType.company => '${tr('PROFIT TAX')} ${formatBps(s.rules.companyRentalRate)}',
        OwnershipType.individuals => tr('EACH OWNER TAXED ON THEIR OWN SHARE'),
        OwnershipType.unset => tr('OWNERSHIP NOT SET'),
      },
      building.vatRegistered
          ? '${tr('VAT REGISTERED')} · ${formatBps(s.rules.vatRate)}'
          : tr('NOT VAT-REGISTERED'),
      '${tr('WITHHOLDING AGENT')} · ${formatBps(s.rules.withholdingRate)}',
      if (staff > 0) '${tr('EMPLOYER')} · $staff ${tr('staff')}',
    ];

    return Slip(
      color: Grimoire.slipLow,
      padding: const EdgeInsets.all(22),
      squircle: true,
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              switch (building.ownership) {
                OwnershipType.company => '${building.name} ${tr('pays as a company')}',
                OwnershipType.individuals => tr('The owners are taxed as individuals'),
                OwnershipType.unset => tr('Nobody has said who owns the building'),
              },
              style: Grimoire.display(22),
            ),
          ),
          for (final c in chips)
            Stamp(c, background: Grimoire.goldWash, foreground: Grimoire.onGoldWash),
          if (s.canOpen('Admin'))
            TextButton(
              onPressed: () => EstatesShell.goTo(context, 'Admin'),
              child: const T('CHANGE IN ADMIN'),
            ),
        ],
      ),
    );
  }
}

/// "Every Month · for November": the four returns, with a month stepper.
class _EveryMonth extends StatelessWidget {
  const _EveryMonth({
    required this.returns,
    required this.month,
    required this.latest,
    required this.filed,
    required this.toFile,
    required this.onPick,
  });

  final List<MonthlyReturn> returns;
  final DateTime month;
  final DateTime latest;
  final int filed;
  final int toFile;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 860;
    return Slip(
      color: Grimoire.slipLow,
      padding: const EdgeInsets.all(24),
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text('${tr('Every Month')} · ${tr('for')} ${monthName(month.month)}',
                    style: Grimoire.display(24), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: tr('Earlier month'),
                icon: const Icon(Icons.chevron_left),
                onPressed: () => onPick(DateTime(month.year, month.month - 1)),
              ),
              IconButton(
                tooltip: tr('Later month'),
                icon: const Icon(Icons.chevron_right),
                onPressed: month.isBefore(latest)
                    ? () => onPick(DateTime(month.year, month.month + 1))
                    : null,
              ),
            ]),
            Text(
              '$toFile ${tr('RETURNS')} · $filed ${tr('HANDED OVER')}',
              style: Grimoire.label(size: 9),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final r in returns) ...[
          _ReturnRow(item: r, wide: wide),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 4),
        const T('The ledger knows what it worked out and what was handed over. '
            'Whether a VAT or withholding return was actually filed is between '
            'you and your accountant — the app does not pretend to know.'),
      ]),
    );
  }
}

class _ReturnRow extends StatelessWidget {
  const _ReturnRow({required this.item, required this.wide});
  final MonthlyReturn item;
  final bool wide;

  (String, Color, Color) get _stamp => switch (item.state) {
        FilingState.nothing => (tr('NOTHING TO FILE'), Grimoire.slipHighest, Grimoire.inkSoft),
        FilingState.ready => (tr('READY TO FILE'), Grimoire.goldWash, Grimoire.onGoldWash),
        FilingState.notPaid => (tr('NOT PAID'), Grimoire.oxbloodWash, Grimoire.oxblood),
        FilingState.paid => (tr('PAID'), Grimoire.forestWash, Grimoire.onForestWash),
      };

  @override
  Widget build(BuildContext context) {
    final d = item.deadline;
    final due = d == null
        ? tr('DATE FROM YOUR ACCOUNTANT')
        : '${shortDate(d.dueDate)}, ${d.dueDate.year}';
    final (label, back, fore) = _stamp;

    final who = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr(item.name), style: Grimoire.figure(14)),
      Text(
        item.receiptNo.isEmpty ? item.how : '${item.how} · ${tr('receipt')} ${item.receiptNo}',
        style: Grimoire.figure(12, color: Grimoire.inkSoft, weight: FontWeight.w500),
      ),
    ]);

    if (!wide) {
      return LedgerRow(
        color: Colors.transparent,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          who,
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(Money.format(item.amount), style: Grimoire.figure(15)),
            Text(due, style: Grimoire.label(size: 9)),
            Stamp(label, background: back, foreground: fore),
          ]),
        ]),
      );
    }

    return LedgerRow(
      color: Colors.transparent,
      child: Row(children: [
        Expanded(child: who),
        SizedBox(
          width: 120,
          child: Text(Money.format(item.amount), textAlign: TextAlign.right, style: Grimoire.figure(14)),
        ),
        SizedBox(
          width: 150,
          child: Text(due, textAlign: TextAlign.right, style: Grimoire.label(size: 9)),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 140,
          child: Align(
            alignment: Alignment.centerRight,
            child: Stamp(label, background: back, foreground: fore),
          ),
        ),
      ]),
    );
  }
}

/// "Profit Tax, Paid Early": the four quarterly advances.
class _PaidEarly extends StatelessWidget {
  const _PaidEarly({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final quarters = s.quarters;
    final advance = quarters.first.amount;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const GroupHeading('Profit Tax, Paid Early'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (advance == 0)
            const T("Each quarter the building pays part of last year's profit tax in "
                "advance. Enter last year's profit tax under Admin → Tax Rates and "
                'the four amounts appear here. The app will not guess it.')
          else
            Text(
              '${tr('Each quarter the building pays')} ${formatBps(s.rules.quarterlyAdvanceRate)} '
              "${tr('of last year\'s profit tax')} (${Money.format(s.rules.lastYearProfitTax)}). "
              '${tr('The rest is settled at the yearly return.')}',
              style: Grimoire.figure(13, color: Grimoire.inkSoft, weight: FontWeight.w500),
            ),
          const SizedBox(height: 12),
          for (final q in quarters) ...[
            _QuarterRow(quarter: q),
            const SizedBox(height: 8),
          ],
        ]),
      ),
    ]);
  }
}

class _QuarterRow extends StatelessWidget {
  const _QuarterRow({required this.quarter});
  final TaxQuarter quarter;

  @override
  Widget build(BuildContext context) {
    final q = quarter;
    final d = q.deadline;
    final state = d?.done == true
        ? (tr('PAID'), Grimoire.forest)
        : q.ended
            ? (tr('ENDED'), Grimoire.oxblood)
            : q.current
                ? (tr('THIS QUARTER'), Grimoire.gold)
                : (tr('LATER'), Grimoire.inkSoft);
    return LedgerRow(
      color: Colors.transparent,
      child: Row(children: [
        SizedBox(width: 34, child: Text(q.label, style: Grimoire.label(size: 12, color: Grimoire.gold))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${q.months} (${shortDate(q.from)} – ${shortDate(q.to)})', style: Grimoire.figure(13)),
            Text(
              d == null
                  ? tr('Date from your accountant')
                  : '${tr('Due')} ${shortDate(d.dueDate)}, ${d.dueDate.year}',
              style: Grimoire.label(size: 9),
            ),
          ]),
        ),
        if (q.amount > 0)
          Text(Money.format(q.amount), style: Grimoire.figure(14)),
        const SizedBox(width: 10),
        SizedBox(
          width: 96,
          child: Text(state.$1, textAlign: TextAlign.right, style: Grimoire.label(size: 9, color: state.$2)),
        ),
      ]),
    );
  }
}

/// "The Yearly Reckoning": where the year's profit tax stands.
class _YearlyReckoning extends StatelessWidget {
  const _YearlyReckoning({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final r = s.yearSoFar;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const GroupHeading('The Yearly Reckoning'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slipLow,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            '${tr('From the fiscal year so far. The building pays whichever is higher:')} '
            '${formatBps(s.rules.companyRentalRate)} ${tr('of profit, or the')} '
            '${formatBps(s.rules.minTurnoverTaxRate)} ${tr('minimum on turnover.')}',
            style: Grimoire.figure(13, color: Grimoire.inkSoft, weight: FontWeight.w500),
          ),
          const SizedBox(height: 12),
          _Line(label: tr('Turnover (rent, all units)'), amount: r.turnover),
          const SizedBox(height: 6),
          _Line(
            label: tr('Allowed expenses incl. payroll'),
            amount: -r.allowedExpenses,
            color: Grimoire.oxblood,
          ),
          const SizedBox(height: 6),
          _Line(label: tr('Taxable profit'), amount: r.taxableProfit),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: _Alternative(
                label: '${formatBps(s.rules.companyRentalRate)} ${tr('OF PROFIT')}',
                amount: r.profitTax,
                applies: !r.minimumApplies,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Alternative(
                label: '${formatBps(s.rules.minTurnoverTaxRate)} ${tr('MINIMUM ON TURNOVER')}',
                amount: r.minimumTax,
                applies: r.minimumApplies,
              ),
            ),
          ]),
          const SizedBox(height: 8),
          _Line(
            label: tr('Less advances for quarters already ended'),
            amount: -r.advancesForEndedQuarters,
            color: Grimoire.forest,
          ),
          const SizedBox(height: 6),
          _Line(
            label: tr('Less tax tenants withheld from rent'),
            amount: -r.tenantsWithheld,
            color: Grimoire.forest,
          ),
          const SizedBox(height: 6),
          _Line(
            label: r.leftToPay < 0
                ? tr('Paid ahead of the yearly return')
                : tr('Left to pay at the yearly return'),
            amount: r.leftToPay < 0 ? -r.leftToPay : r.leftToPay,
            background: r.leftToPay < 0 ? Grimoire.forestWash : Grimoire.oxbloodWash,
            color: r.leftToPay < 0 ? Grimoire.onForestWash : Grimoire.oxblood,
            strong: true,
          ),
          const SizedBox(height: 12),
          if (s.canSeePayroll)
            T('${tr('Sealed pay runs this year came to')} ${Money.format(r.sealedPayrollCost)}. '
              'That is not added above: payroll reaches the expenses through the '
              'salary entries recorded from the accounts, and counting both would '
              'count it twice. Worth checking the two agree.'),
        ]),
      ),
    ]);
  }
}

class _Alternative extends StatelessWidget {
  const _Alternative({required this.label, required this.amount, required this.applies});
  final String label;
  final Santim amount;
  final bool applies;

  @override
  Widget build(BuildContext context) => Slip(
        color: applies ? Grimoire.goldWash : Grimoire.slipHigh,
        tiltDegrees: applies ? -0.6 : 0,
        squircle: true,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            applies ? '$label · ${tr('APPLIES')}' : label,
            style: Grimoire.label(size: 9, color: applies ? Grimoire.onGoldWash : Grimoire.inkSoft),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(amount),
              style: Grimoire.figure(20, color: applies ? Grimoire.ink : Grimoire.inkSoft),
            ),
          ),
        ]),
      );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.amount,
    this.color = Grimoire.ink,
    this.background = Colors.transparent,
    this.strong = false,
  });

  final String label;
  final Santim amount;
  final Color color;
  final Color background;
  final bool strong;

  @override
  Widget build(BuildContext context) => LedgerRow(
        color: background,
        child: Row(children: [
          Expanded(
            child: Text(
              label,
              style: Grimoire.figure(13, color: color, weight: strong ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
          Text(
            amount < 0 ? '−${Money.format(-amount)}' : Money.format(amount),
            style: Grimoire.figure(14, color: color),
          ),
        ]),
      );
}

/// "Withholding, Both Ways": what the building held back from suppliers, and
/// what tenants held back from its rent.
class _BothWays extends StatelessWidget {
  const _BothWays({required this.state, required this.month});
  final EstatesState state;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final suppliers = s.supplierWithholding(month.year, month.month);
    final tenants = s.tenantWithholding(month.year, month.month);
    return Slip(
      color: Grimoire.slip,
      padding: const EdgeInsets.all(24),
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(tr('Withholding, Both Ways'), style: Grimoire.display(24)),
            Text(
              '${formatBps(s.rules.withholdingRate)} · '
              '${tr('GOODS OVER')} ${Money.format(s.rules.withholdingGoodsOver)} · '
              '${tr('SERVICES OVER')} ${Money.format(s.rules.withholdingServicesOver)}',
              style: Grimoire.label(size: 9),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ResponsiveGrid(minItemWidth: 300, children: [
          _WithholdingColumn(
            heading: tr('THE BUILDING HELD BACK · PAY TO THE TAX OFFICE'),
            headingColor: Grimoire.oxblood,
            lines: suppliers,
            empty: tr('Nothing was held back from a supplier this month.'),
          ),
          _WithholdingColumn(
            heading: tr('TENANTS HELD BACK · CREDIT AGAINST PROFIT TAX'),
            headingColor: Grimoire.forest,
            lines: tenants,
            empty: tr('No tenant held tax back from their rent this month.'),
            askAbout: true,
          ),
        ]),
        const SizedBox(height: 10),
        const T('The law counts these thresholds per contract; the ledger can only '
            'see one bill at a time, so a contract split across several small '
            'invoices is not caught here.'),
      ]),
    );
  }
}

class _WithholdingColumn extends StatelessWidget {
  const _WithholdingColumn({
    required this.heading,
    required this.headingColor,
    required this.lines,
    required this.empty,
    this.askAbout = false,
  });

  final String heading;
  final Color headingColor;
  final List<WithholdingLine> lines;
  final String empty;

  /// A missing tenant receipt is something to go and ask for.
  final bool askAbout;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(heading, style: Grimoire.label(size: 9, color: headingColor)),
          const SizedBox(height: 8),
          if (lines.isEmpty)
            T(empty, style: Grimoire.figure(13, color: Grimoire.inkSoft, weight: FontWeight.w500))
          else
            for (final l in lines) ...[
              LedgerRow(
                color: l.missingReceipt ? Grimoire.goldWash : Colors.transparent,
                onTap: l.missingReceipt && askAbout && context.read<EstatesState>().canOpen('Rent & Invoices')
                    ? () => EstatesShell.goTo(context, 'Rent & Invoices')
                    : null,
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${l.what} · ${Money.format(l.base)}', style: Grimoire.figure(13)),
                      if (l.receiptNo.isNotEmpty)
                        Text('${tr('receipt')} ${l.receiptNo}', style: Grimoire.label(size: 9)),
                    ]),
                  ),
                  if (l.withheld > 0)
                    Text(Money.format(l.withheld), style: Grimoire.figure(14))
                  else
                    Text(
                      tr(l.note),
                      style: Grimoire.figure(12, color: Grimoire.inkSoft, weight: FontWeight.w500),
                    ),
                  if (l.missingReceipt && askAbout) ...[
                    const SizedBox(width: 10),
                    T('ASK FOR IT', style: Grimoire.label(size: 9, color: Grimoire.gold)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
                  ],
                ]),
              ),
              const SizedBox(height: 6),
            ],
        ],
      );
}

/// Rental income tax for a building owned by people rather than a company:
/// each co-owner is taxed on their own share, with progressive brackets.
class _RentalIncomeTax extends StatelessWidget {
  const _RentalIncomeTax({required this.state, required this.building});
  final EstatesState state;
  final Building building;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final est = s.rentalTaxSoFar;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('Rental Income Tax'),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ResponsiveGrid(columns: 3, minItemWidth: 200, gap: 14, children: [
            _figureBox('Rent invoiced this fiscal year', s.fiscalYearRent, Grimoire.forest),
            _figureBox('Approved expenses (ex VAT)*', -s.fiscalYearExpenses, Grimoire.oxblood),
            _figureBox(
              'Taxable rental income',
              est?.taxable ?? (s.fiscalYearRent - s.fiscalYearExpenses < 0 ? 0 : s.fiscalYearRent - s.fiscalYearExpenses),
              Grimoire.ink,
            ),
          ]),
          const SizedBox(height: 20),
          if (building.ownership == OwnershipType.unset)
            const Observation('Choose who owns the building in Admin. The tax differs a lot: a company pays '
                'a flat rate, individual co-owners are each taxed on their own share with progressive brackets.')
          else if (est == null)
            const Observation('Co-owner shares must add up to 100% before an estimate can be shown.')
          else
            _CoOwnerTable(estimate: est, rules: s.rules, canEdit: s.canManage, building: building),
          const SizedBox(height: 12),
          const Text(
            '* Which expenses count, and whether a flat allowance applies when no books are kept, is your accountant\'s call.',
            style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
          ),
        ]),
      ),
    ]);
  }
}

/// VAT month by month, which is how it is filed.
class _VatByMonth extends StatelessWidget {
  const _VatByMonth({required this.state, required this.building});
  final EstatesState state;
  final Building building;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final vat = s.vatMonths(3);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        'VAT by Month',
        subtitle: building.vatRegistered
            ? '${formatBps(s.rules.vatRate)} · Commercial units only · Homes exempt · By invoice month'
            : 'The owner is not VAT-registered — no VAT is charged',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingTextStyle: Grimoire.label(),
            dataTextStyle: Grimoire.figure(14, weight: FontWeight.w600),
            columns: const [
              DataColumn(label: T('MONTH')),
              DataColumn(label: T('COMMERCIAL RENT'), numeric: true),
              DataColumn(label: T('VAT CHARGED'), numeric: true),
              DataColumn(label: T('VAT ON EXPENSES'), numeric: true),
              DataColumn(label: T('NET DUE'), numeric: true),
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
        T('Deadlines', style: Grimoire.display(20)),
        const SizedBox(height: 8),
        if (s.openDeadlines.isEmpty)
          T('NONE ENTERED · ADD THE ACCOUNTANT\'S DATES IN ADMIN',
              style: Grimoire.label(size: 9, color: Grimoire.oxblood))
        else
          for (final d in s.openDeadlines.take(5)) ...[
            DeadlineRow(deadline: d, compact: true),
            const SizedBox(height: 6),
          ],
        ]),
      ),
    ]);
  }
}

Widget _figureBox(String label, Santim amount, Color color) => Slip(
      color: Grimoire.parchment,
      squircle: true,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(label).toUpperCase(), style: Grimoire.label()),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            amount < 0 ? '−${Money.format(-amount)}' : Money.format(amount),
            style: Grimoire.figure(22, color: color),
          ),
        ),
      ]),
    );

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
            color: Colors.transparent,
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
            Expanded(child: T('TOTAL ESTIMATED TAX SO FAR', style: Grimoire.label())),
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
            child: const T('EDIT CO-OWNERS & SHARES'),
          ),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const GroupHeading('Annual brackets, per person'),
        const SizedBox(height: 8),
        Slip(
          color: Grimoire.slip,
          tiltDegrees: 0.6,
          squircle: true,
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
      ]),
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
  return showGrimoireDialog<List<CoOwner>>(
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
      title: T('Co-owners', style: Grimoire.display(24)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in _rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(flex: 3, child: TextField(controller: r.$1, decoration: InputDecoration(labelText: tr('NAME')), onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: r.$2,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('SHARE %')),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
            ),
          Row(children: [
            TextButton(
              onPressed: () => setState(() => _rows.add((TextEditingController(), TextEditingController()))),
              child: const T('+ ADD CO-OWNER'),
            ),
            const Spacer(),
            Text('${(total / 100).toStringAsFixed(2)}%',
                style: Grimoire.figure(14, color: total == 10000 ? Grimoire.forest : Grimoire.oxblood)),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const T('Cancel')),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, [
                    for (final r in _rows) CoOwner(name: r.$1.text.trim(), shareBps: _bps(r.$2.text)),
                  ])
              : null,
          child: const T('SAVE'),
        ),
      ],
    );
  }
}
