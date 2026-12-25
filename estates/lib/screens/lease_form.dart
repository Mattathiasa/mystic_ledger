import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/invoice_generator.dart';
import '../domain/shares.dart';
import '../l10n/l10n.dart';
import '../widgets/ethiopian_date_field.dart';
import '../models/firestore_codec.dart';
import '../models/lease.dart';
import '../models/money.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/unit_type_picker.dart';

/// New lease for a vacant unit, or edits to an existing one.
Future<void> showLeaseForm(BuildContext context, {required Unit unit, Lease? lease}) => showGrimoireSheet<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<EstatesState>(),
        child: _LeaseForm(unit: unit, lease: lease),
      ),
    );

class _LeaseForm extends StatefulWidget {
  const _LeaseForm({required this.unit, this.lease});
  final Unit unit;
  final Lease? lease;

  @override
  State<_LeaseForm> createState() => _LeaseFormState();
}

class _LeaseFormState extends State<_LeaseForm> {
  late final _tenant = TextEditingController(text: widget.lease?.tenantName ?? '');
  late final _phone = TextEditingController(text: widget.lease?.tenantPhone ?? '');
  late final _rent = TextEditingController(text: widget.lease == null ? '' : Money.format(widget.lease!.rent));
  late final _deposit = TextEditingController(text: widget.lease == null ? '' : Money.format(widget.lease!.deposit));
  late final _dueDay = TextEditingController(text: '${widget.lease?.dueDay ?? 1}');
  late DateTime _start = widget.lease?.start ?? DateTime(DateTime.now().year, DateTime.now().month, 1);
  late DateTime? _end = widget.lease?.end;
  late RentPeriod _period = widget.lease?.period ?? RentPeriod.monthly;
  late bool _withholds = widget.lease?.tenantWithholds ?? false;
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.lease == null;
  bool get _daily => _period == RentPeriod.daily;

  void _setPeriod(RentPeriod p) => setState(() {
        _period = p;
        if (!_isNew) return;
        // A month's rent starts on the 1st; a stay starts when somebody
        // arrives, which is usually today.
        final now = DateTime.now();
        _start = _daily ? DateTime(now.year, now.month, now.day) : DateTime(now.year, now.month, 1);
        _end = null;
      });

  /// "3 days × 1,500 = 4,500", once there is enough typed to say it.
  String? get _stayText {
    final rate = Money.parse(_rent.text), end = _end;
    if (!_daily || rate == null || end == null || end.isBefore(_start)) return null;
    final days = daysBetween(_start, end) + 1;
    return '$days ${days == 1 ? tr('day') : tr('days')} × ${Money.format(rate)} = ${Money.format(rate * days)}';
  }

  @override
  void initState() {
    super.initState();
    // A new lease starts from the building's own default; an existing one
    // keeps whatever due day it was actually signed with.
    if (_isNew) {
      _dueDay.text = '${context.read<EstatesState>().policy.defaultDueDay}';
    }
  }

  @override
  void dispose() {
    for (final c in [_tenant, _phone, _rent, _deposit, _dueDay]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(EstatesState s) async {
    final rent = Money.parse(_rent.text);
    final deposit = _deposit.text.trim().isEmpty ? 0 : Money.parse(_deposit.text);
    final due = _daily ? _start.day : int.tryParse(_dueDay.text.trim());
    if (rent == null || deposit == null || due == null) {
      setState(() => _error = 'Rent, deposit and due day must be numbers.');
      return;
    }
    final lease = (widget.lease ??
            Lease(
              id: s.newLeaseId(),
              unitId: widget.unit.id,
              tenantName: '',
              rent: rent,
              dueDay: due,
              start: _start,
            ))
        .copyWith(
      tenantName: _tenant.text.trim(),
      tenantPhone: _phone.text.trim(),
      rent: rent,
      period: _period,
      dueDay: due,
      start: _start,
      end: _end,
      clearEnd: _end == null,
      deposit: deposit,
      tenantWithholds: _withholds,
    );
    final problem = s.leaseProblem(lease);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.saveLease(lease, isNew: _isNew);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(_isNew ? 'Rent started for ${widget.unit.label}' : 'Rent updated')));
    } catch (e) {
      setState(() {
        _busy = false;
        _error = e is ArgumentError ? '${e.message}' : '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final hasInvoices = !_isNew && s.invoices.any((i) => i.leaseId == widget.lease!.id);
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('UNIT ${widget.unit.label} · ${widget.unit.use.name.toUpperCase()}', style: Grimoire.label(color: Grimoire.gold)),
          Text(tr(_isNew ? 'Start Rent' : 'Edit Rent'), style: Grimoire.display(28)),
          const SizedBox(height: 16),
          TextField(controller: _tenant, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr('TENANT (PERSON OR COMPANY)'))),
          const SizedBox(height: 10),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('PHONE'))),
          const SizedBox(height: 10),
          Text(tr('RENT IS CHARGED'), style: Grimoire.label(size: 9)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final p in RentPeriod.values)
              ChoiceChip(
                label: Text(tr(p == RentPeriod.daily ? 'BY THE DAY' : 'BY THE MONTH')),
                selected: _period == p,
                showCheckmark: false,
                onSelected: hasInvoices ? null : (_) => _setPeriod(p),
              ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _rent,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: Grimoire.figure(18),
                decoration: InputDecoration(
                  labelText: '${tr(_daily ? 'RENT PER DAY' : 'MONTHLY RENT')}'
                      '${widget.unit.chargesVat ? ' ${tr('(BEFORE VAT)')}' : ''}',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            // A stay is due on its first day; there is no day to choose.
            if (!_daily) ...[
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _dueDay,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr('DUE DAY')),
                ),
              ),
            ],
          ]),
          // What the tenant is actually invoiced, as it is typed — the field
          // above takes the rent before VAT, which is not the figure anybody
          // quotes out loud.
          Builder(builder: (context) {
            final s = context.watch<EstatesState>();
            final priced = rentWithVat(
              rent: Money.parse(_rent.text) ?? 0,
              unit: widget.unit,
              building: s.building,
              rules: s.rules,
            );
            if (!priced.charged) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${Money.format(priced.rent)} + ${formatBps(s.rules.vatRate)} '
                '${tr('VAT')} ${Money.format(priced.vat)} = '
                '${Money.format(priced.total)} ${tr(_daily ? 'a day' : 'a month')}',
                style: Grimoire.label(size: 10, color: Grimoire.gold),
              ),
            );
          }),
          if (_stayText != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_stayText!, style: Grimoire.label(size: 10, color: Grimoire.gold)),
            ),
          if (hasInvoices)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr(_daily
                    ? 'Extra days get an invoice of their own. Days already invoiced stay charged, even if the stay ends sooner.'
                    : 'A new rent applies to invoices issued from now on. Invoices already issued keep their amounts.'),
                style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
              ),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _deposit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('DEPOSIT HELD')),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () async {
              final d = await pickDate(context, initial: _start);
              if (d != null) setState(() => _start = d);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text('Rent starts ${shortDate(_start)} ${_start.year}'),
          ),
          // The end date drives the expiry alerts, so it is worth entering
          // even while the lease is running.
          Row(children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () async {
                  final d = await pickDate(context, initial: _end ?? (_daily ? _start : _start.add(const Duration(days: 365))));
                  if (d != null) setState(() => _end = d);
                },
                icon: const Icon(Icons.event_busy_outlined),
                label: Text(
                  _end == null
                      ? tr(_daily ? 'Choose the last day charged' : 'No end date — runs on')
                      : '${tr(_daily ? 'Last day charged' : 'Rent ends')} ${shortDate(_end!)} ${_end!.year}',
                ),
              ),
            ),
            if (_end != null)
              IconButton(
                tooltip: tr('Clear the end date'),
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _end = null),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _withholds,
            onChanged: (v) => setState(() => _withholds = v),
            title: const T('This tenant withholds tax at source'),
            subtitle: const T('A company tenant pays the rent less withholding and gives a receipt '
                'for the difference, which the building claims back.'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy ? null : () => _save(s),
            child: Text(_busy ? 'SEALING…' : _isNew ? 'START RENT' : 'SAVE CHANGES'),
          ),
        ]),
      ),
    );
  }
}

/// Asks for the last day and ends the lease. Returns true when ended.
Future<bool> confirmEndLease(BuildContext context, Lease lease) async {
  final s = context.read<EstatesState>();
  var day = DateTime.now();
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text('Move-out: ${lease.tenantName}', style: Grimoire.display(22)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const T('No new invoices are issued after the last day. Unpaid invoices stay owed.'),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: c,
                initialDate: day,
                firstDate: lease.start,
                lastDate: DateTime.now().add(const Duration(days: 366)),
              );
              if (d != null) setLocal(() => day = d);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text('Last day ${shortDate(day)} ${day.year}'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('END RENT')),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  try {
    await s.endLease(lease, day);
    return true;
  } catch (e) {
    if (context.mounted) showResult(context, '$e');
    return false;
  }
}

/// Small dialog to add a unit to a floor.
Future<void> showAddUnitDialog(BuildContext context) async {
  final s = context.read<EstatesState>();
  var floor = 1;
  var type = UnitType.apartment;
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: T('Add a Unit', style: Grimoire.display(22)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<int>(
            initialValue: floor,
            decoration: InputDecoration(labelText: tr('FLOOR')),
            items: [
              for (var f = 0; f <= (s.building?.floorCount ?? 10); f++)
                DropdownMenuItem(value: f, child: Text(f == 0 ? 'Ground' : 'Floor $f')),
            ],
            onChanged: (v) => setLocal(() => floor = v ?? floor),
          ),
          const SizedBox(height: 12),
          UnitTypePicker(value: type, onChanged: (t) => setLocal(() => type = t)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('ADD')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await s.addUnit(floor: floor, type: type);
    if (context.mounted) showResult(context, 'Unit added to ${floor == 0 ? 'the ground floor' : 'floor $floor'}');
  } catch (e) {
    if (context.mounted) showResult(context, '$e');
  }
}

/// Arrears from before Estates: entered once per lease.
Future<void> showOpeningBalanceDialog(BuildContext context, Lease lease) async {
  final s = context.read<EstatesState>();
  final amount = TextEditingController();
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: T('Opening Balance', style: Grimoire.display(22)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('What ${lease.tenantName} already owed on the day you started using Estates, VAT included. '
            'It is recorded once, shows as owed today, and does not count as this month\'s rent.'),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: Grimoire.figure(22, color: Grimoire.oxblood),
          decoration: InputDecoration(labelText: tr('AMOUNT OWED (ETB)')),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('RECORD')),
      ],
    ),
  );
  final value = Money.parse(amount.text);
  amount.dispose();
  if (ok != true) return;
  if (value == null) {
    if (context.mounted) showResult(context, 'Enter an amount above zero.');
    return;
  }
  try {
    await s.addOpeningBalance(lease, value);
    if (context.mounted) showResult(context, 'Opening balance of ${Money.format(value)} recorded');
  } catch (e) {
    if (context.mounted) showResult(context, '$e');
  }
}
