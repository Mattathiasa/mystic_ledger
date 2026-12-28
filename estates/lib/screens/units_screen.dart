import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/invoice_generator.dart';
import '../domain/shares.dart';
import '../l10n/l10n.dart';
import '../domain/ledger_math.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import '../models/payment.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import '../widgets/unit_type_picker.dart';
import '../widgets/lease_alert_banner.dart';
import 'invoices_screen.dart';
import 'import_screen.dart';
import 'lease_form.dart';
import 'reminders.dart';

class UnitsScreen extends StatelessWidget {
  const UnitsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final floors = s.unitsByFloor.keys.toList()..sort((a, b) => b.compareTo(a));
    final compact = isCompact(context);

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('Floors & Units'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(compact ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          // A phone gets a menu, not two wide buttons that would push the
          // title off its own app bar.
          actions: [
            AdaptiveActions(actions: [
              if (s.can('leases-import'))
                AdaptiveAction(
                  label: tr('Import tenants'),
                  wide: OutlinedButton(onPressed: () => showTenantImport(context), child: const T('IMPORT TENANTS')),
                  onSelected: () => showTenantImport(context),
                ),
              if (s.can('units-edit'))
                AdaptiveAction(
                  label: tr('Add a unit'),
                  wide: FilledButton(onPressed: () => showAddUnitDialog(context), child: const T('+ ADD UNIT')),
                  onSelected: () => showAddUnitDialog(context),
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(
              tr('The building · ${s.building?.floorCount ?? 0} floors · ${s.units.length} units').toUpperCase(),
              style: Grimoire.label(size: 11),
              maxLines: 2,
            ),
            const SizedBox(height: 16),
            LeaseAlertBanner(compact: compact),
            Wrap(spacing: compact ? 12 : 18, runSpacing: 8, children: [
              _legend(Grimoire.forestWash, 'Paid this month'),
              _legend(Grimoire.goldWash, 'Due / partial'),
              _legend(Grimoire.oxbloodWash, 'Overdue'),
              _legend(Grimoire.parchment, 'Vacant', dashed: true),
            ]),
            const SizedBox(height: 16),
            Slip(
              padding: EdgeInsets.all(compact ? 12 : 20),
              squircle: true,
              child: Column(children: [
                for (final (i, f) in floors.indexed) ...[
                  if (i > 0) const Divider(height: 20),
                  _FloorRow(floor: f, units: s.unitsByFloor[f]!),
                ],
              ]),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _legend(Color c, String text, {bool dashed = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(4),
            border: dashed ? Border.all(color: Grimoire.outline) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(text.toUpperCase(), style: Grimoire.label(size: 10)),
      ]);
}

class _FloorRow extends StatelessWidget {
  const _FloorRow({required this.floor, required this.units});
  final int floor;
  final List<Unit> units;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final commercial = units.isNotEmpty && units.first.use == UnitUse.commercial;
    final occupied = units.where((u) => s.activeLeaseFor(u.id) != null).length;
    final full = units.isNotEmpty && occupied == units.length;
    final empty = occupied == 0;
    final barColor = empty ? Grimoire.outline : (full ? Grimoire.forest : Grimoire.gold);
    final compact = isCompact(context);

    final label = _FloorLabel(
      floor: floor,
      type: tr(commercial ? 'COMMERCIAL' : 'RESIDENTIAL'),
      occupied: occupied,
      total: units.length,
      barColor: barColor,
      wide: !compact,
    );

    final tiles = LayoutBuilder(builder: (context, c) {
      // One tile per 96 pixels, never fewer than two and never more than
      // five, so a phone gets three narrow tiles and a laptop five wide ones.
      final perRow = (c.maxWidth / 96).floor().clamp(2, 5);
      final w = (c.maxWidth - 10 * (perRow - 1)) / perRow;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (final u in units) SizedBox(width: w, child: _UnitTile(unit: u, state: s)),
      ]);
    });

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      // A phone stacks the floor name above its units, so the tiles keep the
      // full width; a wide screen puts the name in its own column.
      child: compact
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              label,
              const SizedBox(height: 10),
              tiles,
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 100, child: label),
              Expanded(child: tiles),
            ]),
    );
  }
}

class _FloorLabel extends StatelessWidget {
  const _FloorLabel({
    required this.floor,
    required this.type,
    required this.occupied,
    required this.total,
    required this.barColor,
    required this.wide,
  });

  final int floor;
  final String type;
  final int occupied;
  final int total;
  final Color barColor;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final name = Text('Floor $floor', style: Grimoire.display(wide ? 18 : 16));
    final kind = Text(type, style: Grimoire.label(size: 9));
    final bar = Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          width: 34,
          height: 5,
          child: Stack(children: [
            Container(color: Grimoire.slipHighest),
            FractionallySizedBox(
              widthFactor: total == 0 ? 0 : occupied / total,
              child: Container(color: barColor),
            ),
          ]),
        ),
      ),
      const SizedBox(width: 6),
      Text('$occupied/$total', style: Grimoire.label(size: 9, color: barColor)),
    ]);

    // On a phone the name and the occupancy sit on one line above the tiles.
    if (!wide) {
      return Row(children: [
        name,
        const SizedBox(width: 8),
        Expanded(child: kind),
        const SizedBox(width: 8),
        bar,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      name,
      kind,
      const SizedBox(height: 7),
      bar,
    ]);
  }
}

class _UnitTile extends StatelessWidget {
  const _UnitTile({required this.unit, required this.state});
  final Unit unit;
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final lease = state.activeLeaseFor(unit.id);
    final status = state.worstStatusForUnit(unit.id);
    final overdue = status == InvoiceStatus.overdue;
    final accent = switch (status) {
      null => Grimoire.outline,
      InvoiceStatus.paid || InvoiceStatus.voided => Grimoire.forest,
      InvoiceStatus.due || InvoiceStatus.partial => Grimoire.gold,
      InvoiceStatus.overdue => Grimoire.parchment,
    };
    final wash = switch (status) {
      null => Grimoire.slipHigh,
      InvoiceStatus.paid || InvoiceStatus.voided => Grimoire.forestWash,
      InvoiceStatus.due || InvoiceStatus.partial => Grimoire.goldWash,
      // Overdue reads as an actual red flag, not the pale pink the other
      // statuses use — it's the one that needs to stop a scroll.
      InvoiceStatus.overdue => Grimoire.oxblood,
    };
    final onWash = overdue ? Grimoire.parchment : Grimoire.ink;
    final onWashSoft = overdue ? Grimoire.parchment : Grimoire.inkSoft;
    const shape = ContinuousRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)));
    return HoverLift(
      radius: 14,
      child: Material(
        color: wash,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showUnitSheet(context, unit),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 6, color: accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(color: Grimoire.parchment, shape: BoxShape.circle),
                        child: Icon(unitTypeIcon(unit.type), size: 15, color: overdue ? Grimoire.oxblood : accent),
                      ),
                      const SizedBox(width: 8),
                      // Rules 7/20: the same tag as the detail sheet's own title
                      // below, so opening a unit reads as that label growing into
                      // place rather than two unrelated screens cross-fading.
                      Expanded(
                        child: Hero(
                          tag: 'unit-${unit.id}',
                          child: Material(
                            type: MaterialType.transparency,
                            child: Text(unit.label, style: Grimoire.figure(15, weight: FontWeight.w800, color: onWash)),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 7),
                    Text(lease?.tenantName ?? 'Vacant',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: onWashSoft)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ── Unit detail (the mobile "Unit detail" design, also used on web) ───────

Future<void> showUnitSheet(BuildContext context, Unit unit) => showGrimoireSheet<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<EstatesState>(),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (context, scroll) => _UnitDetail(unit: unit, scroll: scroll),
        ),
      ),
    );

class _UnitDetail extends StatelessWidget {
  const _UnitDetail({required this.unit, required this.scroll});
  final Unit unit;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final lease = s.activeLeaseFor(unit.id);
    final priced = rentWithVat(
      rent: lease?.rent ?? 0,
      unit: unit,
      building: s.building,
      rules: s.rules,
    );
    final balance = s.balanceForUnit(unit.id);
    final views = s.invoiceViews.where((v) => v.invoice.unitId == unit.id).toList();
    final payments = s.payments.where((p) => p.unitId == unit.id).toList();
    final reversed = reversedPaymentIds(s.payments);
    final status = s.worstStatusForUnit(unit.id);
    final owing = views.where((v) => v.balance > 0).toList()
      ..sort((a, b) => a.invoice.dueDate.compareTo(b.invoice.dueDate));

    return ListView(
      controller: scroll,
      padding: EdgeInsets.fromLTRB(
        gutter(context),
        20,
        gutter(context),
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          'FLOOR ${unit.floor} · ${unit.description.toUpperCase()} · ${unit.use.name.toUpperCase()}'
          '${unit.chargesVat ? ' · VAT 15%' : ''}',
          style: Grimoire.label(),
        ),
        const SizedBox(height: 4),
        // A long label and a status stamp share the line when they fit and
        // wrap when a phone is too narrow for both.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            Hero(
              tag: 'unit-${unit.id}',
              child: Material(
                type: MaterialType.transparency,
                child: Text('Unit ${unit.label}', style: Grimoire.display(isCompact(context) ? 26 : 32)),
              ),
            ),
            if (status != null) Stamp.forStatus(status),
          ],
        ),
        const SizedBox(height: 16),
        if (s.can('leases-edit') || s.can('units-edit'))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (s.can('leases-edit')) ...[
                if (lease == null)
                  FilledButton(onPressed: () => showLeaseForm(context, unit: unit), child: const T('START RENT'))
                else ...[
                  OutlinedButton(onPressed: () => showLeaseForm(context, unit: unit, lease: lease), child: const T('EDIT RENT')),
                  OutlinedButton(onPressed: () => confirmEndLease(context, lease), child: const T('MOVE-OUT')),
                  if (s.canAddOpeningBalance && !s.hasOpeningBalance(lease.id))
                    OutlinedButton(onPressed: () => showOpeningBalanceDialog(context, lease), child: const T('OPENING BALANCE')),
                ],
                if (balance > 0 && s.can('messages'))
                  OutlinedButton(onPressed: () => showReminderFor(context, unit.id), child: const T('REMIND')),
              ],
              if (s.can('units-edit'))
                TextButton(onPressed: () => _editUnit(context, s, unit), child: const T('EDIT UNIT')),
            ]),
          ),
        if (lease == null)
          const Observation('This unit stands empty. Start a rental to begin invoicing it.')
        else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: GoldFigure(
              amount: balance,
              caption: 'BALANCE OWED',
              size: 28,
              wash: balance > 0 ? Grimoire.oxbloodWash : Grimoire.forestWash,
              ink: balance > 0 ? Grimoire.oxblood : Grimoire.onForestWash,
            ),
          ),
          const SizedBox(height: 18),
          Slip(
            color: Grimoire.slip,
            raised: true,
            squircle: true,
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              _kv('Tenant', lease.tenantName, bold: true),
              if (lease.tenantPhone.isNotEmpty) _kv('Phone', lease.tenantPhone),
              _kv('Rental period', '${shortDate(lease.start)} ${lease.start.year} – ${lease.end == null ? 'open' : '${shortDate(lease.end!)} ${lease.end!.year}'}'),
              _kvAmount(lease.isDaily ? 'Rent per day' : 'Rent', priced.rent),
              if (priced.charged) ...[
                _kvAmount('VAT ${formatBps(s.rules.vatRate)}', priced.vat),
                _kvAmount(lease.isDaily ? 'Per day with VAT' : 'Rent with VAT', priced.total),
              ],
              _kv('Due day', lease.isDaily ? tr('The first day of the stay') : '${lease.dueDay} of each month'),
              _kvAmount('Deposit held', lease.deposit),
            ]),
          ),
          const SizedBox(height: 14),
          if (s.can('payments-record') && owing.isNotEmpty)
            FilledButton(
              onPressed: () => showRecordPaymentSheet(context, preselect: owing.first),
              child: const T('RECORD PAYMENT'),
            ),
        ],
        const SizedBox(height: 22),
        if (views.isEmpty)
          const T('No invoices yet.')
        else ...[
          const GroupHeading('Invoices'),
          const SizedBox(height: 8),
          Slip(
            color: Grimoire.slipLow,
            squircle: true,
            child: Column(children: [
              for (final v in views) ...[
                LedgerRow(
                  color: Colors.transparent,
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(invoiceLabel(v.invoice),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('DUE ${shortDate(v.invoice.dueDate).toUpperCase()} · PAID ${Money.format(v.paid)}',
                            style: Grimoire.label(size: 9, weight: FontWeight.w500)),
                      ]),
                    ),
                    Amount(v.invoice.total, size: 14),
                    const SizedBox(width: 10),
                    Stamp.forStatus(v.status),
                    if (s.canVoid(v.invoice))
                      IconButton(
                        tooltip: tr('Void this invoice'),
                        icon: const Icon(Icons.block, size: 20),
                        onPressed: () => showVoidInvoice(context, v),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 16),
        if (payments.isEmpty)
          const T('No payments recorded.')
        else ...[
          const GroupHeading('Payment History'),
          const SizedBox(height: 8),
          Slip(
            color: Grimoire.slip,
            squircle: true,
            child: Column(children: [
              for (final p in payments) ...[
                LedgerRow(
                  color: Colors.transparent,
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.isReversal ? 'Reversal · ${p.note}' : p.method.label,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                          '${shortDate(p.receivedOn).toUpperCase()} · ${p.recordedByName.toUpperCase()}'
                          '${p.reference.isEmpty ? '' : ' · ${p.reference}'}'
                          '${reversed.contains(p.id) ? ' · REVERSED' : ''}',
                          style: Grimoire.label(size: 9, weight: FontWeight.w500),
                        ),
                      ]),
                    ),
                    Amount(p.amount, signed: true, size: 14, tone: p.amount < 0 ? AmountTone.negative : AmountTone.positive),
                    if (s.can('messages') && !p.isReversal && !reversed.contains(p.id))
                      IconButton(
                        tooltip: tr('Send a receipt'),
                        icon: const Icon(Icons.receipt_outlined, size: 20),
                        onPressed: () => showReceiptFor(context, p),
                      ),
                    if (s.can('payments-reverse') && !p.isReversal && !reversed.contains(p.id))
                      IconButton(
                        tooltip: tr('Reverse this payment'),
                        icon: const Icon(Icons.undo, size: 20),
                        onPressed: () => _reverse(context, s, p),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
              ],
            ]),
          ),
        ],
      ],
    );
  }

  Future<void> _editUnit(BuildContext context, EstatesState s, Unit unit) async {
    final desc = TextEditingController(text: unit.description);
    var type = unit.type;
    var vat = unit.chargesVat;
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          backgroundColor: Grimoire.parchment,
          title: Text('Unit ${unit.label}', style: Grimoire.display(22)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: desc, decoration: InputDecoration(labelText: tr('DESCRIPTION (E.G. OFFICE, 120 M²)'))),
            const SizedBox(height: 12),
            UnitTypePicker(
              value: type,
              onChanged: (t) => setLocal(() {
                type = t;
                vat = t.chargesVatByDefault;
              }),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: vat,
              onChanged: (v) => setLocal(() => vat = v),
              title: const T('Charge VAT on this unit'),
              subtitle: const T('Only applies when the owner is VAT-registered.'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SAVE')),
          ],
        ),
      ),
    );
    final text = desc.text.trim();
    desc.dispose();
    if (ok != true) return;
    try {
      await s.updateUnit(unit.copyWith(description: text, type: type, chargesVat: vat));
    } catch (e) {
      if (context.mounted) showResult(context, '$e');
    }
  }

  Widget _kv(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: Grimoire.inkSoft))),
          Flexible(
            child: Text(v,
                textAlign: TextAlign.right,
                style: Grimoire.figure(14, weight: bold ? FontWeight.w800 : FontWeight.w600)),
          ),
        ]),
      );

  /// The same row shape as [_kv], for the rows that are actually money.
  Widget _kvAmount(String k, Santim amount, {AmountTone tone = AmountTone.neutral}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: Grimoire.inkSoft))),
          Amount(amount, tone: tone, size: 14, weight: FontWeight.w600),
        ]),
      );

  Future<void> _reverse(BuildContext context, EstatesState s, Payment p) async {
    final reason = TextEditingController();
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Reverse ${Money.format(p.amount)}?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const T('The original entry stays in the ledger. A reversal entry cancels it, and both appear in the audit scroll.'),
          const SizedBox(height: 12),
          TextField(controller: reason, decoration: InputDecoration(labelText: tr('REASON (REQUIRED)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, reason.text.trim().isNotEmpty), child: const T('REVERSE')),
        ],
      ),
    );
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true || text.isEmpty || !context.mounted) return;
    try {
      await s.reversePayment(p, text);
      if (context.mounted) showSuccess(context, 'Payment reversed');
    } catch (e) {
      if (context.mounted) showResult(context, 'Could not reverse: $e');
    }
  }
}
