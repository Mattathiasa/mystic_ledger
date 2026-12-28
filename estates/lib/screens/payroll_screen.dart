import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/shares.dart';
import '../l10n/l10n.dart';
import '../models/firestore_codec.dart';
import '../models/money.dart';
import '../models/pay_run.dart';
import '../models/staff.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/ethiopian_date_field.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';

/// The month's wages: what each person earns, what the ledger deducts for
/// income tax and pension, and what the building really pays.
///
/// Every figure here is worked out from the salaries in Admin and the brackets
/// in `TaxRules` — nobody does it by hand. Sealing a month freezes it, because
/// a pay run has to keep saying what was actually paid.
class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  /// Which month is on screen. Null until the first build, which is when the
  /// state is available to say which month is the latest runnable one.
  DateTime? _month;

  /// The most recent month that may be sealed: this one once its last day has
  /// arrived, otherwise the one before.
  static DateTime _latestRunnable(DateTime today) {
    final lastDay = DateTime(today.year, today.month + 1, 0);
    return lastDay.isAfter(dateOnly(today))
        ? DateTime(today.year, today.month - 1)
        : DateTime(today.year, today.month);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    if (!s.ready) return const Center(child: CircularProgressIndicator());

    final latest = _latestRunnable(s.today);
    final month = _month ?? latest;
    final sealed = s.payRunFor(month.year, month.month);
    final lines = sealed?.lines ?? s.draftPayRun(month.year, month.month);
    final problem = s.payRunProblemFor(month.year, month.month);
    final monthWords = '${monthName(month.month)} ${month.year}';

    final gross = lines.fold<int>(0, (t, l) => t + l.gross);
    final tax = lines.fold<int>(0, (t, l) => t + l.incomeTax);
    final employee = lines.fold<int>(0, (t, l) => t + l.employeePension);
    final employer = lines.fold<int>(0, (t, l) => t + l.employerPension);
    final takeHome = lines.fold<int>(0, (t, l) => t + l.takeHome);

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr("The Keepers' Wages"), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            AdaptiveActions(actions: [
              if (s.can('staff-edit'))
                AdaptiveAction(
                  label: tr('Add staff'),
                  wide: OutlinedButton(
                    onPressed: () => showStaffForm(context, s),
                    child: const T('+ ADD STAFF'),
                  ),
                  onSelected: () => showStaffForm(context, s),
                ),
              if (sealed == null && s.can('payruns-run'))
                AdaptiveAction(
                  label: 'Seal ${monthName(month.month)} pay run',
                  wide: FilledButton(
                    onPressed: problem != null ? null : () => _seal(context, s, month),
                    child: T('${tr('SEAL')} ${monthName(month.month).toUpperCase()} ${tr('PAY RUN')}'),
                  ),
                  onSelected: () {
                    if (problem == null) _seal(context, s, month);
                  },
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(
              tr('${monthWords.toUpperCase()} pay run · '
                      '${lines.length} ${lines.length == 1 ? tr('person') : tr('staff')} · ETB')
                  .toUpperCase(),
              style: Grimoire.label(size: 11),
            ),
            const SizedBox(height: 10),
            _MonthStrip(
              month: month,
              latest: latest,
              sealed: sealed != null,
              onPick: (m) => setState(() => _month = m),
            ),
            const SizedBox(height: 16),
            const Observation(
              "The ledger works out each person's tax and pension, so nobody does it by hand.",
            ),
            const SizedBox(height: 20),
            if (lines.isEmpty)
              _NoStaff(canManage: s.can('staff-edit'), month: monthWords)
            else ...[
              if (sealed == null && problem != null) ...[
                Slip(
                  color: Grimoire.goldWash,
                  squircle: true,
                  child: Row(children: [
                    const Icon(Icons.schedule_outlined, size: 18, color: Grimoire.onGoldWash),
                    const SizedBox(width: 10),
                    Expanded(child: T(problem, style: Grimoire.figure(13, color: Grimoire.onGoldWash, weight: FontWeight.w500))),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              ResponsiveGrid(columns: 4, minItemWidth: 220, children: [
                FigureSlip(
                  label: 'Gross salaries',
                  amount: gross,
                  footnote: 'Before any deduction',
                  tiltDegrees: -0.5,
                  squircle: true,
                ),
                FigureSlip(
                  label: 'Paid to staff',
                  amount: takeHome,
                  footnote: 'Net, after tax and pension',
                  background: Grimoire.goldWash,
                  color: Grimoire.onGoldWash,
                  tiltDegrees: 0.5,
                  squircle: true,
                ),
                FigureSlip(
                  label: 'Employee income tax',
                  amount: tax,
                  footnote: 'To the tax office',
                  background: Grimoire.oxbloodWash,
                  color: Grimoire.oxblood,
                  tiltDegrees: -0.5,
                  squircle: true,
                ),
                FigureSlip(
                  label: 'Pension ${formatBps(s.rules.pensionEmployeeRate)}'
                      ' + ${formatBps(s.rules.pensionEmployerRate)}',
                  amount: employee + employer,
                  footnote: 'Both shares to the agency',
                  background: Grimoire.oxbloodWash,
                  color: Grimoire.oxblood,
                  tiltDegrees: 0.5,
                  squircle: true,
                ),
              ]),
              const SizedBox(height: 22),
              _WhoGetsWhat(lines: lines, state: s, sealed: sealed != null),
              const SizedBox(height: 22),
              ResponsiveGrid(minItemWidth: 340, children: [
                _LeavesTheBank(
                  takeHome: takeHome,
                  tax: tax,
                  employee: employee,
                  employer: employer,
                ),
                if (sealed != null)
                  _PaidOver(run: sealed, state: s)
                else
                  _NotSealedYet(month: monthWords, problem: problem),
              ]),
              const SizedBox(height: 20),
              if (sealed != null)
                Text(
                  '${tr('Sealed by')} ${sealed.sealedByName} · ${shortDate(sealed.sealedAt)}, '
                  '${sealed.sealedAt.year}',
                  style: Grimoire.label(size: 10),
                )
              else
                const T('Confirm the brackets above 7,000 with your accountant before '
                    'the first pay run. The lower bands are settled; the upper ones are '
                    "the app's reading of the law, not advice."),
            ],
          ]),
        ),
      ],
    );
  }

  Future<void> _seal(BuildContext context, EstatesState s, DateTime month) async {
    final lines = s.draftPayRun(month.year, month.month);
    final gross = lines.fold<int>(0, (t, l) => t + l.gross);
    final confirmed = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(
          '${tr('Seal')} ${monthName(month.month)} ${month.year}?',
          style: Grimoire.display(20),
        ),
        content: SizedBox(
          width: 420,
          child: T('${lines.length} ${tr('staff')} · ${Money.format(gross)} ${tr('gross')}. '
              'Once sealed, this month cannot be run again or changed — it is the '
              'record of what was paid. Later salary changes only affect later months.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SEAL IT')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await s.sealPayRun(month.year, month.month);
      if (context.mounted) showSuccess(context, 'Pay run sealed');
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }
}

/// Step back through the months. Forward stops at the latest runnable one:
/// there is nothing to show for a month that has not happened.
class _MonthStrip extends StatelessWidget {
  const _MonthStrip({
    required this.month,
    required this.latest,
    required this.sealed,
    required this.onPick,
  });

  final DateTime month;
  final DateTime latest;
  final bool sealed;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final forward = month.isBefore(latest);
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      IconButton(
        tooltip: tr('Earlier month'),
        icon: const Icon(Icons.chevron_left),
        onPressed: () => onPick(DateTime(month.year, month.month - 1)),
      ),
      Text('${monthName(month.month)} ${month.year}', style: Grimoire.figure(15)),
      IconButton(
        tooltip: tr('Later month'),
        icon: const Icon(Icons.chevron_right),
        onPressed: forward ? () => onPick(DateTime(month.year, month.month + 1)) : null,
      ),
      Stamp(
        sealed ? tr('SEALED') : tr('DRAFT'),
        background: sealed ? Grimoire.forestWash : Grimoire.slipHighest,
        foreground: sealed ? Grimoire.onForestWash : Grimoire.inkSoft,
      ),
    ]);
  }
}

class _NoStaff extends StatelessWidget {
  const _NoStaff({required this.canManage, required this.month});
  final bool canManage;
  final String month;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GroupHeading('Nobody was on the payroll in $month.'),
        const SizedBox(height: 8),
        Slip(
          color: Grimoire.slip,
          padding: const EdgeInsets.all(24),
          squircle: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const T('Add the guards, the cleaners and the manager with their monthly '
                'salary, and the ledger works out the tax and both pension shares '
                'every month.'),
            if (canManage) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => showStaffForm(context, context.read<EstatesState>()),
                child: const T('+ ADD STAFF'),
              ),
            ],
          ]),
        ),
      ]);
}

/// The design's "Who Gets What" table: one row per person, then the total.
class _WhoGetsWhat extends StatelessWidget {
  const _WhoGetsWhat({required this.lines, required this.state, required this.sealed});

  final List<PayLine> lines;
  final EstatesState state;
  final bool sealed;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 860;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        'Who Gets What',
        subtitle: sealed
            ? 'The brackets and rates as they stood when this month was sealed'
            : 'Tax from the employment brackets · pension on basic salary',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slipLow,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (wide) _Headings(state: state),
          for (final (i, l) in lines.indexed) ...[
            StaggeredEntrance(index: i, child: _PayLineRow(line: l, wide: wide, state: state)),
            const SizedBox(height: 6),
          ],
          _TotalRow(lines: lines, wide: wide),
        ]),
      ),
    ]);
  }
}

class _Headings extends StatelessWidget {
  const _Headings({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: Row(children: [
          Expanded(child: Text(tr('STAFF'), style: Grimoire.label(size: 9))),
          for (final h in [
            'GROSS',
            'INCOME TAX',
            'PENSION ${formatBps(state.rules.pensionEmployeeRate)}',
            'TAKE HOME',
            'THE BUILDING PAYS ${formatBps(state.rules.pensionEmployerRate)}',
          ])
            SizedBox(
              width: h.startsWith('THE BUILDING') ? 150 : 110,
              child: Text(tr(h), textAlign: TextAlign.right, style: Grimoire.label(size: 9)),
            ),
        ]),
      );
}

class _PayLineRow extends StatelessWidget {
  const _PayLineRow({required this.line, required this.wide, required this.state});

  final PayLine line;
  final bool wide;
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final who = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(line.name, style: Grimoire.figure(14, weight: FontWeight.w700)),
      Text(line.role, style: Grimoire.figure(12, color: Grimoire.inkSoft, weight: FontWeight.w500)),
    ]);

    if (!wide) {
      return LedgerRow(
        color: Colors.transparent,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          who,
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 4, children: [
            _Pair('GROSS', line.gross),
            _Pair('INCOME TAX', line.incomeTax, color: Grimoire.oxblood),
            _Pair('PENSION ${formatBps(state.rules.pensionEmployeeRate)}', line.employeePension,
                color: Grimoire.oxblood),
            _Pair('TAKE HOME', line.takeHome, color: Grimoire.forest),
            _Pair('THE BUILDING PAYS ${formatBps(state.rules.pensionEmployerRate)}', line.employerPension,
                color: Grimoire.inkSoft),
          ]),
        ]),
      );
    }

    return LedgerRow(
      color: Colors.transparent,
      child: Row(children: [
        Expanded(child: who),
        _Cell(line.gross, weight: FontWeight.w600),
        _Cell(line.incomeTax, color: Grimoire.oxblood),
        _Cell(line.employeePension, color: Grimoire.oxblood),
        _Cell(line.takeHome, color: Grimoire.forest, weight: FontWeight.w700),
        _Cell(line.employerPension, color: Grimoire.inkSoft, width: 150),
      ]),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.lines, required this.wide});
  final List<PayLine> lines;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final gross = lines.fold<int>(0, (t, l) => t + l.gross);
    final tax = lines.fold<int>(0, (t, l) => t + l.incomeTax);
    final employee = lines.fold<int>(0, (t, l) => t + l.employeePension);
    final net = lines.fold<int>(0, (t, l) => t + l.takeHome);
    final employer = lines.fold<int>(0, (t, l) => t + l.employerPension);

    if (!wide) {
      return LedgerRow(
        color: Grimoire.slipHigh,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Total'), style: Grimoire.figure(14, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 16, runSpacing: 4, children: [
            _Pair('GROSS', gross),
            _Pair('INCOME TAX', tax, color: Grimoire.oxblood),
            _Pair('PENSION', employee, color: Grimoire.oxblood),
            _Pair('TAKE HOME', net, color: Grimoire.forest),
            _Pair('THE BUILDING PAYS', employer, color: Grimoire.inkSoft),
          ]),
        ]),
      );
    }

    return LedgerRow(
      color: Grimoire.slipHigh,
      child: Row(children: [
        Expanded(child: Text(tr('Total'), style: Grimoire.figure(14, weight: FontWeight.w700))),
        _Cell(gross, weight: FontWeight.w700),
        _Cell(tax, color: Grimoire.oxblood, weight: FontWeight.w700),
        _Cell(employee, color: Grimoire.oxblood, weight: FontWeight.w700),
        _Cell(net, color: Grimoire.forest, weight: FontWeight.w700),
        _Cell(employer, weight: FontWeight.w700, width: 150),
      ]),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.amount, {this.color = Grimoire.ink, this.weight = FontWeight.w500, this.width = 110});
  final Santim amount;
  final Color color;
  final FontWeight weight;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Text(
          Money.format(amount),
          textAlign: TextAlign.right,
          style: Grimoire.figure(13, color: color, weight: weight),
        ),
      );
}

/// Label above a figure, for the narrow layout where a table does not fit.
class _Pair extends StatelessWidget {
  const _Pair(this.label, this.amount, {this.color = Grimoire.ink});
  final String label;
  final Santim amount;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr(label), style: Grimoire.label(size: 9)),
          Text(Money.format(amount), style: Grimoire.figure(13, color: color)),
        ],
      );
}

/// The three payments a pay run turns into, and what the month really costs.
class _LeavesTheBank extends StatelessWidget {
  const _LeavesTheBank({
    required this.takeHome,
    required this.tax,
    required this.employee,
    required this.employer,
  });

  final Santim takeHome;
  final Santim tax;
  final Santim employee;
  final Santim employer;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const GroupHeading('What Leaves the Bank'),
        const SizedBox(height: 8),
        Slip(
          color: Grimoire.slip,
          padding: const EdgeInsets.all(24),
          squircle: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _MoneyLine(label: tr('Salaries to staff'), amount: takeHome),
            const SizedBox(height: 8),
            _MoneyLine(label: tr('Income tax to the tax office'), amount: tax),
            const SizedBox(height: 8),
            _MoneyLine(
              label: '${tr('Pension to the pension agency')} '
                  '(${Money.format(employee)} + ${Money.format(employer)})',
              amount: employee + employer,
            ),
            const SizedBox(height: 8),
            _MoneyLine(
              label: tr('Real cost to the building'),
              amount: takeHome + tax + employee + employer,
              background: Grimoire.goldWash,
              strong: true,
            ),
            const SizedBox(height: 12),
            const T('A pay run is the calculation, not the payment. Record each of '
                'these as an expense from the account it left.'),
          ]),
        ),
      ]);
}

class _MoneyLine extends StatelessWidget {
  const _MoneyLine({
    required this.label,
    required this.amount,
    this.background = Colors.transparent,
    this.strong = false,
  });

  final String label;
  final Santim amount;
  final Color background;
  final bool strong;

  @override
  Widget build(BuildContext context) => LedgerRow(
        color: background,
        child: Row(children: [
          Expanded(
            child: Text(
              label,
              style: Grimoire.figure(13, weight: strong ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
          Text(Money.format(amount), style: Grimoire.figure(14, weight: FontWeight.w700)),
        ]),
      );
}

/// Design's "Paid Over?" card: ticking a line asks for the receipt number.
class _PaidOver extends StatelessWidget {
  const _PaidOver({required this.run, required this.state});
  final PayRun run;
  final EstatesState state;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const GroupHeading('Paid Over?'),
        const SizedBox(height: 8),
        Slip(
          color: Grimoire.slipLow,
          padding: const EdgeInsets.all(24),
          squircle: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final kind in PayOverKind.values) ...[
              _PaidOverRow(run: run, kind: kind, state: state),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 4),
            const T('Ticking a line asks for the receipt number — that is what proves '
                'it was paid. Your accountant gives the filing dates; add them under '
                'Admin → Deadlines.'),
          ]),
        ),
      ]);
}

class _PaidOverRow extends StatelessWidget {
  const _PaidOverRow({required this.run, required this.kind, required this.state});
  final PayRun run;
  final PayOverKind kind;
  final EstatesState state;

  PayOver get _over => switch (kind) {
        PayOverKind.salaries => run.salariesPaid,
        PayOverKind.tax => run.taxPaid,
        PayOverKind.pension => run.pensionPaid,
      };

  @override
  Widget build(BuildContext context) {
    final over = _over;
    final can = state.can('payruns-run') && !over.done;
    return LedgerRow(
      color: Colors.transparent,
      onTap: can ? () => _ask(context) : null,
      child: Row(children: [
        Icon(
          over.done ? Icons.check_box_outlined : Icons.check_box_outline_blank,
          size: 20,
          color: over.done ? Grimoire.forest : Grimoire.outline,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            T(kind.label, style: Grimoire.figure(13, weight: FontWeight.w500)),
            if (over.done)
              Text(
                '${shortDate(over.at!)} · ${tr('receipt')} ${over.receiptNo}',
                style: Grimoire.label(size: 9),
              ),
          ]),
        ),
        Stamp(
          over.done ? tr('DONE') : tr('NOT YET'),
          background: over.done ? Grimoire.forestWash : Grimoire.oxbloodWash,
          foreground: over.done ? Grimoire.onForestWash : Grimoire.oxblood,
        ),
        if (can) ...[
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
        ],
      ]),
    );
  }

  Future<void> _ask(BuildContext context) async {
    final receipt = TextEditingController();
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(tr(kind.label), style: Grimoire.display(18)),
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
    final text = receipt.text.trim();
    receipt.dispose();
    if (ok != true) return;
    try {
      await state.recordPayOver(run, kind, receiptNo: text);
      if (context.mounted) showResult(context, 'Recorded');
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }
}

class _NotSealedYet extends StatelessWidget {
  const _NotSealedYet({required this.month, required this.problem});
  final String month;
  final String? problem;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const GroupHeading('Paid Over?'),
        const SizedBox(height: 8),
        Slip(
          color: Grimoire.slipLow,
          padding: const EdgeInsets.all(24),
          squircle: true,
          child: T(problem ?? '$month has not been sealed yet. '
              'Seal it on payday and the three payments appear here to tick off '
              'as the money goes out.'),
        ),
      ]);
}

/// Add or edit somebody on the payroll. Owners only — a salary is a standing
/// commitment, and every pay run is computed from it.
Future<void> showStaffForm(BuildContext context, EstatesState state, {Staff? existing}) async {
  final name = TextEditingController(text: existing?.name ?? '');
  final role = TextEditingController(text: existing?.role ?? '');
  final phone = TextEditingController(text: existing?.phone ?? '');
  final salary = TextEditingController(
    text: existing == null ? '' : Money.format(existing.monthlyGross),
  );
  var startedOn = existing?.startedOn ?? dateOnly(state.today);
  var endedOn = existing?.endedOn;

  final saved = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(
          existing == null ? tr('Add staff') : tr('Edit staff'),
          style: Grimoire.display(20),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: tr('NAME'))),
              const SizedBox(height: 10),
              TextField(
                controller: role,
                decoration: InputDecoration(
                  labelText: tr('WHAT THEY DO'),
                  helperText: tr('Guard · night, Cleaner, Building manager'),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: salary,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('MONTHLY SALARY'),
                  helperText: tr('Basic salary, before tax and pension'),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: tr('PHONE')),
              ),
              const SizedBox(height: 14),
              EthiopianDateField(
                label: 'STARTED',
                day: startedOn,
                onPick: (d) => setLocal(() => startedOn = d),
              ),
              const SizedBox(height: 10),
              EthiopianDateField(
                label: 'RESIGNED ON',
                day: endedOn,
                hint: 'Still employed',
                onPick: (d) => setLocal(() => endedOn = d),
                onClear: endedOn == null ? null : () => setLocal(() => endedOn = null),
              ),
              const SizedBox(height: 10),
              const T('Their last day. A pay run still includes the month they '
                  'leave in, and every month before it.',
                  style: TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
              const SizedBox(height: 10),
              const T('A pay run includes everybody employed during its month, at '
                  'their full salary — the ledger does not work out part-month pay. '
                  'Nobody is ever deleted: a sealed pay run names them.'),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SAVE')),
        ],
      ),
    ),
  );

  final nameText = name.text.trim();
  final roleText = role.text.trim();
  final phoneText = phone.text.trim();
  final salaryText = salary.text.trim();
  name.dispose();
  role.dispose();
  phone.dispose();
  salary.dispose();
  if (saved != true) return;

  final gross = Money.parse(salaryText);
  if (gross == null) {
    if (context.mounted) showResult(context, 'The monthly salary must be an amount.');
    return;
  }

  final person = Staff(
    id: existing?.id ?? state.repo.newId(),
    name: nameText,
    role: roleText,
    monthlyGross: gross,
    phone: phoneText,
    startedOn: startedOn,
    endedOn: endedOn,
  );
  try {
    await state.saveStaff(person, isNew: existing == null);
    if (context.mounted) showResult(context, existing == null ? 'Staff added' : 'Saved');
  } catch (e) {
    if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
  }
}
