import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/ledger_math.dart';
import '../domain/shares.dart';
import '../models/audit_entry.dart';
import '../models/building.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/lease_alert_banner.dart';
import 'deadlines.dart';
import 'invoices_screen.dart';
import 'shell.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    if (!s.ready) return const Center(child: CircularProgressIndicator());
    final m = s.thisMonth;
    final today = s.today;
    final vat = s.vatMonths(1).first;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
      children: [
        PageHeader(
          eyebrow: 'Current observations · ${monthName(today.month)} ${today.year} · '
              '${EthiopianDate.fromGregorian(today)} · ETB',
          title: 'The Building Ledger',
          actions: [
            if (s.role.canWrite)
              FilledButton(
                onPressed: () => showRecordPaymentSheet(context),
                child: const T('+ RECORD PAYMENT'),
              ),
          ],
        ),
        if (s.role.canWrite) _IssueBanner(state: s),
        // Also the mobile "Today" tab: this screen is what the phone's first
        // destination shows.
        LeaseAlertBanner(compact: MediaQuery.of(context).size.width < 600),
        const SizedBox(height: 24),
        Wrap(
          spacing: 28,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            GoldFigure(amount: m.collected, size: 36),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Observation(
                m.invoiceCount == 0
                    ? 'No rent invoices issued for ${monthName(today.month)} yet.'
                    : 'Rent collected so far this month: ${m.collectedPercent}% of the '
                        '${Money.format(m.expected)} owed by ${m.invoiceCount} tenants. '
                        '${m.owingCount == 0 ? 'Every door has paid.' : '${m.owingCount} still owe.'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        ResponsiveGrid(
          columns: 4,
          minItemWidth: 180,
          gap: 18,
          children: [
            FigureSlip(
              label: 'Rent expected',
              amount: m.expected,
              footnote: '${m.invoiceCount} invoices',
              tiltDegrees: -0.5,
            ),
            FigureSlip(
              label: 'Outstanding',
              amount: m.outstanding,
              footnote: '${m.owingCount} units · ${m.overdueCount} overdue',
              color: Grimoire.oxblood,
              tiltDegrees: 0.5,
              background: Grimoire.slip,
            ),
            FigureSlip(
              label: 'Expenses',
              amount: m.expenses,
              footnote: '${m.pendingExpenseCount} awaiting approval',
              color: Grimoire.oxblood,
              tiltDegrees: -0.5,
            ),
            FigureSlip(
              label: 'Net cash, before tax',
              amount: m.net,
              footnote: 'Collected − expenses',
              color: m.net >= 0 ? Grimoire.forest : Grimoire.oxblood,
              tiltDegrees: 0.5,
              background: Grimoire.slip,
            ),
          ],
        ),
        const SizedBox(height: 28),
        ResponsiveGrid(children: [
          _Occupancy(state: s),
          _DuesApproaching(state: s),
          _TaxObligations(state: s, vat: vat),
          _Shares(state: s),
          _RecentEntries(entries: s.audit.take(5).toList()),
        ]),
      ],
    );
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

    return Slip(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle(
          count == 0 ? 'Shares' : title,
          action: state.role.canManage ? 'Edit shares' : null,
          onAction: state.role.canManage ? () => EstatesShell.goTo(context, 'Admin') : null,
        ),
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
    );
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

  @override
  Widget build(BuildContext context) {
    final floors = state.unitsByFloor.keys.toList()..sort((a, b) => b.compareTo(a));
    return Slip(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Occupancy by Floor',
              action: 'Floor map', onAction: () => EstatesShell.goTo(context, 'Floors & Units')),
          const SizedBox(height: 4),
          Text('${state.occupiedCount} of ${state.units.length} units let',
              style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft)),
          const SizedBox(height: 16),
          for (final f in floors) _floorBar(f, state.unitsByFloor[f]!),
        ],
      ),
    );
  }

  Widget _floorBar(int floor, List<Unit> units) {
    final let = units.where((u) => state.activeLeaseFor(u.id) != null).length;
    final commercial = units.isNotEmpty && units.first.use == UnitUse.commercial;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(children: [
        SizedBox(width: 64, child: Text('Floor $floor', style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft, fontWeight: FontWeight.w600))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: units.isEmpty ? 0 : let / units.length,
              minHeight: 10,
              backgroundColor: Grimoire.slipHighest,
              color: commercial ? Grimoire.gold : Grimoire.forest,
            ),
          ),
        ),
        SizedBox(width: 44, child: Text('$let/${units.length}', textAlign: TextAlign.right, style: Grimoire.figure(13))),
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
    return Slip(
      color: Grimoire.slip,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Dues Approaching',
              action: 'All invoices', onAction: () => EstatesShell.goTo(context, 'Rent & Invoices')),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const Padding(padding: EdgeInsets.all(12), child: T('Nothing owed. A rare and pleasant page.')),
          for (final v in rows) ...[
            DueRow(view: v, today: state.today),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

/// One owing invoice: unit, tenant, balance, how late. Shared with mobile.
class DueRow extends StatelessWidget {
  const DueRow({super.key, required this.view, required this.today, this.onTap});
  final InvoiceView view;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final inv = view.invoice;
    final late = view.status == InvoiceStatus.overdue;
    final when = late
        ? '${view.daysLate} ${view.daysLate == 1 ? 'DAY' : 'DAYS'} LATE'
        : 'DUE ${shortDate(inv.dueDate).toUpperCase()}';
    return LedgerRow(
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
      ]),
    );
  }
}

class _TaxObligations extends StatelessWidget {
  const _TaxObligations({required this.state, required this.vat});
  final EstatesState state;
  final VatMonth vat;

  @override
  Widget build(BuildContext context) {
    final est = state.rentalTaxSoFar;
    final ownershipSet = state.building?.ownership != OwnershipType.unset;
    return Slip(
      color: Grimoire.slip,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Tax Obligations', action: 'Tax Center', onAction: () => EstatesShell.goTo(context, 'Tax Center')),
          const SizedBox(height: 12),
          LedgerRow(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('VAT · ${monthName(vat.month)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const T('15% on commercial invoices, less input VAT',
                      style: TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
                ]),
              ),
              Text(Money.format(vat.net), style: Grimoire.figure(15)),
            ]),
          ),
          for (final d in state.deadlinesWithin(14)) ...[
            const SizedBox(height: 8),
            DeadlineRow(deadline: d, compact: true),
          ],
          const SizedBox(height: 8),
          LedgerRow(
            onTap: () => EstatesShell.goTo(context, 'Tax Center'),
            child: Row(children: [
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  T('Rental income tax · year to date', style: TextStyle(fontWeight: FontWeight.w700)),
                  T('Estimate — confirm with your accountant', style: TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
                ]),
              ),
              if (est != null)
                Text(Money.format(est.total), style: Grimoire.figure(15))
              else
                Text(tr(ownershipSet ? 'Fix shares →' : 'Choose owner type →'),
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Grimoire.gold)),
            ]),
          ),
        ],
      ),
    );
  }
}

class _RecentEntries extends StatelessWidget {
  const _RecentEntries({required this.entries});
  final List<AuditEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Slip(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Recent Entries', action: 'View archives', onAction: () => EstatesShell.goTo(context, 'Members & Audit')),
          const SizedBox(height: 12),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: e.actorName, style: const TextStyle(fontWeight: FontWeight.w700, color: Grimoire.ink)),
                TextSpan(text: ' ${e.summary} '),
                TextSpan(text: '· ${shortDate(e.at).toUpperCase()}', style: Grimoire.label(size: 10)),
              ]), style: const TextStyle(fontSize: 13, color: Grimoire.inkSoft)),
            ),
        ],
      ),
    );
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
                        if (context.mounted) showResult(context, 'Issued $n invoices for $label');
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
