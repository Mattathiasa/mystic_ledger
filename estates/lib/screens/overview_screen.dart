import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/ledger_math.dart';
import '../domain/shares.dart';
import '../domain/tax_center.dart';
import '../models/account.dart';
import '../models/audit_entry.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/reconciliation.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/lease_alert_banner.dart';
import 'invoices_screen.dart';
import 'shell.dart';

/// Whether a card may link to that page, or should just be a card.
bool _open(BuildContext context, String page) => context.read<EstatesState>().canOpen(page);

/// The Overview, and on a phone the "Today" tab — the same screen, laid out
/// for the width it has.
///
/// The order follows the design: what is in the bank today, then anything
/// that needs a decision, then the month's rent, then the figures, then the
/// slower questions (taxes, occupancy, shares, who did what).
class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    if (!s.ready) return const Center(child: CircularProgressIndicator());
    final b = s.building;
    final m = s.thisMonth;
    final today = s.today;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    // Last month is the one with returns to file; this month's are not worked
    // out until it ends.
    final prev = DateTime(today.year, today.month - 1);
    // "The TAMSS Ledger", as the design titles it — the building's own
    // name, not a generic one, once somebody has given it one.
    final title = wide
        ? (b != null && b.isNamed ? 'The ${b.name} Ledger' : 'The Building Ledger')
        : 'Today';
    final eyebrow = wide
        ? 'Current observations · ${monthName(today.month)} ${today.year} · '
            '${EthiopianDate.fromGregorian(today)} · ETB'
        : '${shortDate(today)} · ${EthiopianDate.fromGregorian(today)} · ETB';

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr(title)),
          titleTextStyle: Grimoire.display(28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            if (wide && s.canOpen('Reports'))
              OutlinedButton(
                onPressed: () => EstatesShell.goTo(context, 'Reports'),
                child: const T('EXPORT REPORT'),
              ),
            if (wide && s.can('payments-record')) ...[
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => showRecordPaymentSheet(context),
                child: const T('+ RECORD PAYMENT'),
              ),
            ],
            const SizedBox(width: 8),
          ],
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, wide ? 24 : 16, 40),
          sliver: SliverList.list(children: [
            Text(tr(eyebrow).toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 16),
            _BankCards(state: s, wide: wide),
            if (s.can('invoices-issue')) _IssueBanner(state: s),
            // Also the mobile "Today" tab: this screen is what the phone's
            // first destination shows.
            LeaseAlertBanner(compact: !wide),
            if (!wide && _PhoneActions.any(s)) ...[
              const SizedBox(height: 14),
              _PhoneActions(state: s),
            ],
            const SizedBox(height: 24),
            if (wide)
              Wrap(
                spacing: 28,
                runSpacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  GoldFigure(amount: m.collected, size: 36),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Observation(_rentSentence(s, m, today)),
                  ),
                ],
              )
            else
              Observation(_rentSentence(s, m, today)),
            const SizedBox(height: 28),
            if (wide)
              ResponsiveGrid(
                columns: 4,
                minItemWidth: 180,
                gap: 18,
                children: _figures(s, m),
              )
            else
              ResponsiveGrid(columns: 2, minItemWidth: 140, gap: 12, children: _figures(s, m)),
            const SizedBox(height: 28),
            if (wide)
              ResponsiveGrid(children: [
                _TaxesThisMonth(state: s, month: prev),
                _Occupancy(state: s),
                _DuesApproaching(state: s),
                _Shares(state: s),
                if (s.canSeeAudit) _RecentEntries(entries: s.audit.take(5).toList()),
              ])
            else ...[
              // On a phone, who owes comes first: it is what somebody
              // standing in the lobby needs.
              _WhoOwes(state: s),
              const SizedBox(height: 20),
              _TaxesThisMonth(state: s, month: prev),
              const SizedBox(height: 20),
              _Occupancy(state: s),
              const SizedBox(height: 20),
              _Shares(state: s),
              const SizedBox(height: 20),
              if (s.canSeeAudit) _RecentEntries(entries: s.audit.take(5).toList()),
            ],
          ]),
        ),
      ],
    );
  }

  String _rentSentence(EstatesState s, MonthSummary m, DateTime today) => m.invoiceCount == 0
      ? 'No rent invoices issued for ${monthName(today.month)} yet.'
      : 'Rent collected so far this month: ${m.collectedPercent}% of the '
          '${Money.format(m.expected)} owed by ${m.invoiceCount} tenants. '
          '${m.owingCount == 0 ? 'Every door has paid.' : '${m.owingCount} still owe.'}';

  List<Widget> _figures(EstatesState s, MonthSummary m) => [
        FigureSlip(
          label: 'Rent expected',
          amount: m.expected,
          footnote: '${m.invoiceCount} invoices · ${s.occupiedCount} of ${s.units.length} units let',
          tone: AmountTone.neutral,
          tiltDegrees: -0.5,
          squircle: true,
        ),
        FigureSlip(
          label: 'Outstanding',
          amount: m.outstanding,
          footnote: '${m.owingCount} units · ${m.overdueCount} overdue',
          tone: AmountTone.negative,
          tiltDegrees: 0.5,
          background: Grimoire.slip,
          squircle: true,
        ),
        FigureSlip(
          label: 'Expenses',
          amount: m.expenses,
          footnote: m.pendingExpenseCount == 0
              ? 'All approved'
              : '${m.pendingExpenseCount} awaiting approval',
          tone: AmountTone.negative,
          tiltDegrees: -0.5,
          squircle: true,
        ),
        FigureSlip(
          label: 'Net cash, before tax',
          amount: m.net,
          footnote: 'Collected − expenses',
          tone: m.net >= 0 ? AmountTone.positive : AmountTone.negative,
          tiltDegrees: 0.5,
          background: Grimoire.slip,
          squircle: true,
        ),
      ];
}

/// What is in the bank today, as the design opens: one card per account, and
/// on a wide screen a third card totalling them with the last bank check.
class _BankCards extends StatelessWidget {
  const _BankCards({required this.state, required this.wide});
  final EstatesState state;
  final bool wide;

  /// Current first, then savings, then the cash boxes — the order the
  /// Accounts screen uses.
  static const _tones = {
    AccountType.current: (Grimoire.goldWash, Grimoire.onGoldWash),
    AccountType.savings: (Grimoire.forestWash, Grimoire.onForestWash),
    AccountType.cash: (Grimoire.slipHigh, Grimoire.inkSoft),
  };

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (s.accounts.isEmpty) return const SizedBox.shrink();
    // Two on a phone: a third card of figures would push everything else off
    // the screen.
    final shown = wide ? s.accounts : s.accounts.take(2).toList();
    final matched = _lastMatch(s);

    final cards = <Widget>[
      for (var i = 0; i < shown.length; i++)
        _BankCard(
          account: shown[i],
          balance: s.balanceFor(shown[i].id),
          tones: _tones[shown[i].type]!,
          tilt: i.isEven ? -0.6 : 0.5,
          wide: wide,
        ),
      if (wide && s.accounts.length > 1)
        Slip(
          color: Grimoire.slip,
          padding: const EdgeInsets.all(22),
          squircle: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${tr('AS OF TODAY')} · ${shortDate(s.today).toUpperCase()}',
              style: Grimoire.label(size: 10),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(Money.format(s.totalInAccounts), style: Grimoire.figure(26)),
                const SizedBox(width: 8),
                Text(
                  s.accounts.length == 2 ? tr('in both') : tr('in all accounts'),
                  style: Grimoire.figure(13, color: Grimoire.inkSoft, weight: FontWeight.w600),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            _MatchLine(matched: matched, state: s),
          ]),
        ),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ResponsiveGrid(
        columns: wide ? 3 : 2,
        minItemWidth: wide ? 260 : 130,
        gap: wide ? 18 : 10,
        children: cards,
      ),
      if (!wide) ...[
        const SizedBox(height: 10),
        _MatchLine(matched: matched, state: s),
      ],
    ]);
  }

  /// The most recent bank check that agreed with the ledger. Nothing is shown
  /// when none has ever been done — "matches the bank" is a claim, and only a
  /// person doing the check can make it.
  static Reconciliation? _lastMatch(EstatesState s) {
    Reconciliation? best;
    for (final r in s.checks) {
      if (!r.matches) continue;
      if (best == null || r.checkedOn.isAfter(best.checkedOn)) best = r;
    }
    return best;
  }
}

class _MatchLine extends StatelessWidget {
  const _MatchLine({required this.matched, required this.state});
  final Reconciliation? matched;
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final m = matched;
    final collected = state.thisMonth.collected;
    if (m == null) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.help_outline, size: 15, color: Grimoire.inkSoft),
        const SizedBox(width: 6),
        Expanded(
          child: T(
            'No bank check recorded yet',
            style: Grimoire.figure(12, color: Grimoire.inkSoft, weight: FontWeight.w600),
          ),
        ),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.check, size: 15, color: Grimoire.forest),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          '${tr('Matched the bank on')} ${shortDate(m.checkedOn)} · '
          '${Money.format(collected)} ${tr('rent in this month')}',
          style: Grimoire.figure(12, color: Grimoire.onForestWash, weight: FontWeight.w600),
        ),
      ),
    ]);
  }
}

class _BankCard extends StatelessWidget {
  const _BankCard({
    required this.account,
    required this.balance,
    required this.tones,
    required this.tilt,
    required this.wide,
  });

  final Account account;
  final Santim balance;
  final (Color, Color) tones;
  final double tilt;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final (back, fore) = tones;
    final a = account;
    return Slip(
      color: back,
      tiltDegrees: tilt,
      raised: true,
      squircle: true,
      padding: EdgeInsets.all(wide ? 22 : 14),
      child: InkWell(
        onTap: _open(context, 'Bank Accounts') ? () => EstatesShell.goTo(context, 'Bank Accounts') : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            [tr(a.type.label).toUpperCase(), if (wide && a.bankName.trim().isNotEmpty) a.bankName.trim()]
                .join(' · '),
            style: Grimoire.label(size: wide ? 10 : 9, color: fore),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: wide ? 8 : 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Money.format(balance), style: Grimoire.figure(wide ? 32 : 20)),
          ),
          if (wide && a.purpose.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              a.purpose,
              style: Grimoire.figure(12, color: fore, weight: FontWeight.w500),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ]),
      ),
    );
  }
}

/// The phone's two big buttons: the two things somebody standing in the
/// building actually does.
class _PhoneActions extends StatelessWidget {
  const _PhoneActions({required this.state});
  final EstatesState state;

  /// The expense button leads to the Expenses page, so it needs that open.
  static bool _canAddExpense(EstatesState s) => s.can('expenses-enter') && s.canOpen('Expenses');
  static bool any(EstatesState s) => s.can('payments-record') || _canAddExpense(s);

  @override
  Widget build(BuildContext context) {
    final tiles = [
      if (state.can('payments-record'))
        _ActionTile(
          sign: '+',
          label: 'RECORD PAYMENT',
          background: Grimoire.gold,
          foreground: Colors.white,
          signColor: Colors.white,
          onTap: () => showRecordPaymentSheet(context),
        ),
      if (_canAddExpense(state))
        _ActionTile(
          sign: '−',
          label: 'ADD EXPENSE',
          background: Grimoire.slipHigh,
          foreground: Grimoire.ink,
          signColor: Grimoire.oxblood,
          onTap: () => EstatesShell.goTo(context, 'Expenses'),
        ),
    ];
    // Equal heights: a phone's narrower tile wraps its label and grows, so
    // the row stretches every tile to the tallest one.
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, tile) in tiles.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: tile),
        ],
      ]),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.sign,
    required this.label,
    required this.background,
    required this.foreground,
    required this.signColor,
    required this.onTap,
  });

  final String sign;
  final String label;
  final Color background;
  final Color foreground;
  final Color signColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: background,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 68),
            padding: const EdgeInsets.all(12),
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(sign, style: Grimoire.figure(18, color: signColor)),
                Text(tr(label), style: Grimoire.label(size: 10, color: foreground)),
              ],
            ),
          ),
        ),
      );
}

/// The phone's "Who Owes": the three worst, and a way to the rest.
class _WhoOwes extends StatelessWidget {
  const _WhoOwes({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final owing = state.owing;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: Text(tr('Who Owes'), style: Grimoire.display(22))),
        if (owing.length > 3 && state.canOpen('Rent & Invoices'))
          TextButton(
            onPressed: () => EstatesShell.goTo(context, 'Rent & Invoices'),
            child: T('${tr('SEE ALL')} ${owing.length}'),
          ),
      ]),
      const SizedBox(height: 8),
      if (owing.isEmpty)
        const T('Nothing owed. A rare and pleasant page.')
      else
        for (final (i, v) in owing.take(3).indexed) ...[
          StaggeredEntrance(index: i, child: DueRow(view: v, today: state.today)),
          const SizedBox(height: 8),
        ],
    ]);
  }
}

/// "The Five Shares" — each shareholder's part of this month's net, before
/// profit tax. The heading counts whoever actually holds a share, so it reads
/// "The Three Shares" for three of them rather than lying about five.
///
/// Shows nothing but a prompt until an owner has set the shares in Admin:
/// a split that does not make 100% would put wrong figures in front of
/// stakeholders, which is worse than showing none.
class _Shares extends StatelessWidget {
  const _Shares({required this.state});

  final EstatesState state;

  static const _words = [
    'No', 'One', 'Two', 'Three', 'Four', 'Five',
    'Six', 'Seven', 'Eight', 'Nine', 'Ten',
  ];

  @override
  Widget build(BuildContext context) {
    final net = state.netThisMonthBeforeProfitTax;
    final parts = state.sharesOf(net);
    final count = parts.length;
    final title = count < _words.length ? 'The ${_words[count]} Shares' : 'The Shares';

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        count == 0 ? 'Shares' : title,
        action: state.canManage ? 'Edit shares' : null,
        onAction: state.canManage ? () => EstatesShell.goTo(context, 'Admin') : null,
      ),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(22),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('SHAREHOLDERS'), style: Grimoire.label(size: 9, color: Grimoire.gold)),
          const SizedBox(height: 8),
          if (count == 0)
            const T('No shares set yet. An owner enters each shareholder and their percentage '
                'in Admin; they must add up to exactly 100% before anything is shown here.')
          else ...[
            Text(
              '${tr("Each stakeholder's part of this month's")} ${Money.format(net)} '
              '${tr('net, before profit tax')}',
              style: Grimoire.label(size: 9),
            ),
            const SizedBox(height: 12),
            for (final p in parts) ...[
              _ShareRow(name: state.nameFor(p.uid), bps: p.bps, amount: p.amount),
              const SizedBox(height: 8),
            ],
          ],
        ]),
      ),
    ]);
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.name, required this.bps, required this.amount});

  final String name;
  final BasisPoints bps;
  final Santim amount;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Row(children: [
      Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Grimoire.goldWash, shape: BoxShape.circle),
        child: Text(initial, style: Grimoire.figure(13, color: Grimoire.onGoldWash)),
      ),
      const SizedBox(width: 10),
      Expanded(child: Text(name, style: Grimoire.figure(14))),
      Text(formatBps(bps), style: Grimoire.label(size: 10, color: Grimoire.gold)),
      const SizedBox(width: 12),
      Text(
        Money.format(amount),
        style: Grimoire.figure(15, color: amount >= 0 ? Grimoire.ink : Grimoire.oxblood),
      ),
    ]);
  }
}

class _Occupancy extends StatelessWidget {
  const _Occupancy({required this.state});
  final EstatesState state;

  /// What a floor is mostly for, which is what its bar is coloured by.
  static UnitType _mainType(List<Unit> units) {
    final counts = <UnitType, int>{};
    for (final u in units) {
      counts[u.type] = (counts[u.type] ?? 0) + 1;
    }
    final best = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return best.isEmpty ? UnitType.apartment : best.first.key;
  }

  static Color _tone(UnitType type) => switch (type) {
        UnitType.office || UnitType.terrace => Grimoire.gold,
        UnitType.parking || UnitType.storage => Grimoire.outline,
        UnitType.apartment || UnitType.penthouse => Grimoire.forest,
      };

  /// "Basement", "Ground", "Floor 7" — the same names the unit ids use.
  static String _floorName(int floor) => switch (floor) {
        -1 => 'Basement',
        0 => 'Ground',
        _ => 'Floor $floor',
      };

  @override
  Widget build(BuildContext context) {
    final byFloor = state.unitsByFloor;
    final floors = byFloor.keys.toList()..sort((a, b) => b.compareTo(a));
    // Only the kinds this building actually has, so the key explains the
    // bars in front of it and nothing else.
    final kinds = {for (final f in floors) _mainType(byFloor[f]!)};

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading('Occupancy by Floor',
          action: _open(context, 'Floors & Units') ? 'Floor map' : null, onAction: () => EstatesShell.goTo(context, 'Floors & Units')),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        raised: true,
        squircle: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${state.occupiedCount} of ${state.units.length} units let',
                style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft)),
            const SizedBox(height: 16),
            for (final f in floors) _floorBar(f, byFloor[f]!),
            const SizedBox(height: 6),
            Wrap(spacing: 16, runSpacing: 8, children: [
              for (final k in kinds)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(unitTypeIcon(k), size: 14, color: _tone(k)),
                  const SizedBox(width: 6),
                  Text(tr(k.label).toUpperCase(), style: Grimoire.label(size: 9)),
                ]),
            ]),
          ],
        ),
      ),
    ]);
  }

  Widget _floorBar(int floor, List<Unit> units) {
    final let = units.where((u) => state.activeLeaseFor(u.id) != null).length;
    final type = _mainType(units);
    final tone = _tone(type);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(children: [
        SizedBox(
          width: 70,
          child: Text(tr(_floorName(floor)),
              style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft, fontWeight: FontWeight.w600)),
        ),
        Icon(unitTypeIcon(type), size: 14, color: tone),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: units.isEmpty ? 0 : let / units.length,
              minHeight: 10,
              backgroundColor: Grimoire.slipHighest,
              color: tone,
            ),
          ),
        ),
        SizedBox(width: 48, child: Text('$let/${units.length}', textAlign: TextAlign.right, style: Grimoire.figure(13))),
      ]),
    );
  }
}

class _DuesApproaching extends StatelessWidget {
  const _DuesApproaching({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final rows = state.owing.take(6).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading('Dues Approaching',
          action: _open(context, 'Rent & Invoices') ? 'All invoices' : null, onAction: () => EstatesShell.goTo(context, 'Rent & Invoices')),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: T('Nothing owed. A rare and pleasant page.')),
            // One merged surface, not stacked pills — the rows' own
            // background is transparent so they read as one grouped card.
            for (final (i, v) in rows.indexed) ...[
              StaggeredEntrance(
                index: i,
                child: DueRow(view: v, today: state.today, rowColor: Colors.transparent),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    ]);
  }
}

/// One owing invoice: unit, tenant, balance, how late. Shared with mobile.
class DueRow extends StatelessWidget {
  const DueRow({super.key, required this.view, required this.today, this.onTap, this.rowColor = Grimoire.parchment});
  final InvoiceView view;
  final DateTime today;
  final VoidCallback? onTap;

  /// The row's own background — [Grimoire.parchment] everywhere this was
  /// used before. A caller that merges several rows into one surface (so
  /// they read as a single iOS-style grouped card, not stacked pills)
  /// passes [Colors.transparent] instead.
  final Color rowColor;

  @override
  Widget build(BuildContext context) {
    final inv = view.invoice;
    final late = view.status == InvoiceStatus.overdue;
    final when = late
        ? '${view.daysLate} ${view.daysLate == 1 ? 'DAY' : 'DAYS'} LATE'
        : 'DUE ${shortDate(inv.dueDate).toUpperCase()}';
    return LedgerRow(
      color: rowColor,
      onTap: onTap ?? () => showRecordPaymentSheet(context, preselect: view),
      child: Row(children: [
        SizedBox(width: 52, child: Text(inv.unitLabel, style: Grimoire.label(size: 13, color: Grimoire.gold))),
        Expanded(child: Text(inv.tenantName, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
        Text(Money.format(view.balance), style: Grimoire.figure(14, color: late ? Grimoire.oxblood : Grimoire.ink)),
        const SizedBox(width: 12),
        SizedBox(
          width: 96,
          child: Text(when,
              textAlign: TextAlign.right,
              style: Grimoire.label(size: 10, color: late ? Grimoire.oxblood : Grimoire.gold)),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
      ]),
    );
  }
}

/// "Taxes This Month": the four monthly returns for the month just gone, and
/// the quarter the building is in. Every figure and state comes from
/// `domain/tax_center.dart`, so this card and the Tax Center cannot disagree.
class _TaxesThisMonth extends StatelessWidget {
  const _TaxesThisMonth({required this.state, required this.month});
  final EstatesState state;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final returns = [
      for (final r in s.returnsFor(month.year, month.month))
        if (r.state != FilingState.nothing) r,
    ];
    final quarter = s.quarters.where((q) => q.current).firstOrNull;
    // Once a year, so it is only mentioned when it is nearly due or late.
    final property = s.propertyTaxDue;
    final propertyDue = property != null && property.daysLeft(s.today) <= 30;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading('Taxes This Month',
          action: _open(context, 'Tax Center') ? 'Tax Center' : null, onAction: () => EstatesShell.goTo(context, 'Tax Center')),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (returns.isEmpty)
              T('Nothing to file for ${monthName(month.month)}.',
                  style: Grimoire.figure(13, color: Grimoire.inkSoft, weight: FontWeight.w500))
            else
              for (final r in returns) ...[
                _TaxRow(
                  name: '${tr(r.name)} · ${monthName(month.month)}',
                  how: r.how,
                  amount: r.amount,
                  when: _when(r),
                  tone: switch (r.state) {
                    FilingState.paid => Grimoire.forest,
                    FilingState.notPaid => Grimoire.oxblood,
                    _ => Grimoire.gold,
                  },
                ),
                const SizedBox(height: 8),
              ],
            if (propertyDue) ...[
              _TaxRow(
                name: tr('Property tax'),
                how: tr('Paid to the government once a year'),
                amount: property.amount ?? 0,
                when: '${tr('DUE')} ${shortDate(property.dueDate).toUpperCase()}',
                tone: property.daysLeft(s.today) <= s.rules.deadlineNotifyDays ? Grimoire.oxblood : Grimoire.gold,
              ),
              const SizedBox(height: 8),
            ],
            if (quarter != null && quarter.amount > 0)
              _TaxRow(
                name: '${tr('Profit tax advance')} · ${quarter.label}',
                how: '${formatBps(s.rules.quarterlyAdvanceRate)} '
                    '${tr('of last year\'s profit tax')} · ${quarter.months}',
                amount: quarter.amount,
                when: quarter.deadline == null
                    ? tr('DATE FROM YOUR ACCOUNTANT')
                    : '${tr('DUE')} ${shortDate(quarter.deadline!.dueDate).toUpperCase()}',
                tone: Grimoire.gold,
              ),
          ],
        ),
      ),
    ]);
  }

  String _when(MonthlyReturn r) => switch (r.state) {
        FilingState.paid => '${tr('PAID')} · ${r.receiptNo}',
        _ => r.deadline == null
            ? tr('DATE FROM YOUR ACCOUNTANT')
            : '${tr('DUE')} ${shortDate(r.deadline!.dueDate).toUpperCase()}',
      };
}

class _TaxRow extends StatelessWidget {
  const _TaxRow({
    required this.name,
    required this.how,
    required this.amount,
    required this.when,
    required this.tone,
  });

  final String name;
  final String how;
  final Santim amount;
  final String when;
  final Color tone;

  @override
  Widget build(BuildContext context) => LedgerRow(
        color: Colors.transparent,
        onTap: _open(context, 'Tax Center') ? () => EstatesShell.goTo(context, 'Tax Center') : null,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(how,
                  style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(Money.format(amount), style: Grimoire.figure(15)),
            Text(when, style: Grimoire.label(size: 10, color: tone)),
          ]),
          const SizedBox(width: 4),
          if (_open(context, 'Tax Center')) const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
        ]),
      );
}

class _RecentEntries extends StatelessWidget {
  const _RecentEntries({required this.entries});
  final List<AuditEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading('Recent Entries', action: 'View archives', onAction: () => EstatesShell.goTo(context, 'Members & Audit')),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, e) in entries.indexed)
              StaggeredEntrance(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: e.actorName, style: const TextStyle(fontWeight: FontWeight.w700, color: Grimoire.ink)),
                    TextSpan(text: ' ${e.summary} '),
                    TextSpan(text: '· ${shortDate(e.at).toUpperCase()}', style: Grimoire.label(size: 10)),
                  ]), style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft)),
                ),
              ),
          ],
        ),
      ),
    ]);
  }
}

/// Free-plan replacement for a scheduled job: the first owner/finance member
/// to open the app in a new month is asked to issue its invoices. Doing it
/// twice is harmless — invoice ids are per lease per month and the rules
/// refuse duplicates.
class _IssueBanner extends StatefulWidget {
  const _IssueBanner({required this.state});
  final EstatesState state;

  @override
  State<_IssueBanner> createState() => _IssueBannerState();
}

class _IssueBannerState extends State<_IssueBanner> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final today = s.today;
    final pending = s.invoicesToIssue(today.year, today.month);
    if (pending.isEmpty) return const SizedBox.shrink();
    final label = '${monthName(today.month)} ${today.year}';
    final total = pending.fold<int>(0, (t, i) => t + i.total);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Slip(
        color: Grimoire.goldWash,
        tiltDegrees: -0.3,
        raised: true,
        padding: const EdgeInsets.all(18),
        child: Wrap(
          spacing: 16,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$label is open. ', style: Grimoire.display(18, color: Grimoire.onGoldWash)),
                TextSpan(
                  text: '${pending.length} rent invoices (${Money.format(total)} ETB) have not been issued yet.',
                  style: const TextStyle(color: Grimoire.onGoldWash, fontWeight: FontWeight.w600),
                ),
              ])),
            ),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      try {
                        final n = await s.issueInvoices(today.year, today.month, label);
                        if (context.mounted) showSuccess(context, 'Issued $n invoices for $label');
                      } catch (e) {
                        if (context.mounted) {
                          showResult(context, '$e'.contains('permission-denied')
                              ? 'Someone else just issued them — the list will refresh.'
                              : 'Could not issue invoices: $e');
                        }
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              child: Text(_busy ? 'ISSUING…' : 'ISSUE ${pending.length} INVOICES'),
            ),
          ],
        ),
      ),
    );
  }
}
