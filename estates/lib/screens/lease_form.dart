import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/lease.dart';
import '../models/money.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';

/// New lease for a vacant unit, or edits to an existing one.
Future<void> showLeaseForm(BuildContext context, {required Unit unit, Lease? lease}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Grimoire.parchment,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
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
  late final _rent = TextEditingController(text: widget.lease == null ? '' : Money.format(widget.lease!.monthlyRent));
  late final _deposit = TextEditingController(text: widget.lease == null ? '' : Money.format(widget.lease!.deposit));
  late final _dueDay = TextEditingController(text: '${widget.lease?.dueDay ?? 1}');
  late DateTime _start = widget.lease?.start ?? DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.lease == null;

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
    final due = int.tryParse(_dueDay.text.trim());
    if (rent == null || deposit == null || due == null) {
      setState(() => _error = 'Rent, deposit and due day must be numbers.');
      return;
    }
    final lease = (widget.lease ??
            Lease(
              id: s.newLeaseId(),
              unitId: widget.unit.id,
              tenantName: '',
              monthlyRent: rent,
              dueDay: due,
              start: _start,
            ))
        .copyWith(
      tenantName: _tenant.text.trim(),
      tenantPhone: _phone.text.trim(),
      monthlyRent: rent,
      dueDay: due,
      start: _start,
      deposit: deposit,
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
      messenger.showSnackBar(SnackBar(content: Text(_isNew ? 'Lease signed for ${widget.unit.label}' : 'Lease updated')));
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
          Text(_isNew ? 'Sign a Lease' : 'Edit the Lease', style: Grimoire.display(28)),
          const SizedBox(height: 16),
          TextField(controller: _tenant, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'TENANT (PERSON OR COMPANY)')),
          const SizedBox(height: 10),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'PHONE')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _rent,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: Grimoire.figure(18),
                decoration: InputDecoration(labelText: widget.unit.chargesVat ? 'MONTHLY RENT (BEFORE VAT)' : 'MONTHLY RENT'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _dueDay,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'DUE DAY'),
              ),
            ),
          ]),
          if (hasInvoices)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'A new rent applies to invoices issued from now on. Invoices already issued keep their amounts.',
                style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
              ),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _deposit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'DEPOSIT HELD'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _start,
                firstDate: DateTime(2000),
                lastDate: DateTime.now().add(const Duration(days: 366)),
              );
              if (d != null) setState(() => _start = d);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text('Lease starts ${shortDate(_start)} ${_start.year}'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy ? null : () => _save(s),
            child: Text(_busy ? 'SEALING…' : _isNew ? 'SIGN THE LEASE' : 'SAVE CHANGES'),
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
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text('Move-out: ${lease.tenantName}', style: Grimoire.display(22)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('No new invoices are issued after the last day. Unpaid invoices stay owed.'),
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
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('END LEASE')),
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
  var use = UnitUse.residential;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text('Add a Unit', style: Grimoire.display(22)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<int>(
            initialValue: floor,
            decoration: const InputDecoration(labelText: 'FLOOR'),
            items: [
              for (var f = 0; f <= (s.building?.floorCount ?? 10); f++)
                DropdownMenuItem(value: f, child: Text(f == 0 ? 'Ground' : 'Floor $f')),
            ],
            onChanged: (v) => setLocal(() => floor = v ?? floor),
          ),
          const SizedBox(height: 12),
          SegmentedButton<UnitUse>(
            segments: const [
              ButtonSegment(value: UnitUse.commercial, label: Text('Commercial')),
              ButtonSegment(value: UnitUse.residential, label: Text('Home')),
            ],
            selected: {use},
            onSelectionChanged: (v) => setLocal(() => use = v.first),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('ADD')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await s.addUnit(floor: floor, use: use);
    if (context.mounted) showResult(context, 'Unit added to ${floor == 0 ? 'the ground floor' : 'floor $floor'}');
  } catch (e) {
    if (context.mounted) showResult(context, '$e');
  }
}

/// Arrears from before Estates: entered once per lease.
Future<void> showOpeningBalanceDialog(BuildContext context, Lease lease) async {
  final s = context.read<EstatesState>();
  final amount = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: Text('Opening Balance', style: Grimoire.display(22)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('What ${lease.tenantName} already owed on the day you started using Estates, VAT included. '
            'It is recorded once, shows as owed today, and does not count as this month\'s rent.'),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: Grimoire.figure(22, color: Grimoire.oxblood),
          decoration: const InputDecoration(labelText: 'AMOUNT OWED (ETB)'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('RECORD')),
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
