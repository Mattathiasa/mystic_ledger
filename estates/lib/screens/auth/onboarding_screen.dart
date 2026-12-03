import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../data/building_setup.dart';
import '../../domain/unit_plan.dart';
import '../../models/money.dart';
import '../../models/unit.dart';
import '../../theme/estates_theme.dart';
import '../../widgets/grimoire_widgets.dart';
import '../../widgets/unit_type_picker.dart';

/// Shown to a signed-in user who is not in any building yet: set one up.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key, required this.user, required this.onReady});

  final User user;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('WELCOME, ${BuildingSetup.displayName(user).toUpperCase()}', style: Grimoire.label(color: Grimoire.gold)),
                T('Open a Ledger', style: Grimoire.display(40)),
                const SizedBox(height: 12),
                const Observation('Joining a building someone already set up? Use the code they sent you. '
                    'Setting up your own? Describe it once and every unit is written for you.'),
                const SizedBox(height: 24),
                _JoinCard(user: user, onJoined: onReady),
                const SizedBox(height: 24),
                T('— OR SET UP A NEW BUILDING —', style: Grimoire.label()),
                const SizedBox(height: 12),
                SetupWizard(user: user, onCreated: onReady),
                const SizedBox(height: 16),
                TextButton(onPressed: FirebaseAuth.instance.signOut, child: const T('Sign out')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _JoinCard extends StatefulWidget {
  const _JoinCard({required this.user, required this.onJoined});
  final User user;
  final VoidCallback onJoined;

  @override
  State<_JoinCard> createState() => _JoinCardState();
}

class _JoinCardState extends State<_JoinCard> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await BuildingSetup().acceptInvite(user: widget.user, typedCode: _code.text);
      widget.onJoined();
    } on InviteProblem catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e'.contains('permission-denied')
          ? 'That invite can no longer be used. Ask the owner for a new one.'
          : 'Could not join: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Slip(
      color: Grimoire.goldWash,
      tiltDegrees: -0.4,
      raised: true,
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        T('Join with an Invite Code', style: Grimoire.display(22, color: Grimoire.onGoldWash)),
        const SizedBox(height: 12),
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          style: Grimoire.figure(20),
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(labelText: tr('CODE, E.G. ABCDE-FGHJK'), fillColor: Grimoire.parchment),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _join, child: Text(tr(_busy ? 'JOINING…' : 'JOIN THE BUILDING'))),
      ]),
    );
  }
}

class _PlanRow {
  _PlanRow({int from = 1, int to = 1, int units = 4, this.type = UnitType.apartment})
      : from = TextEditingController(text: '$from'),
        to = TextEditingController(text: '$to'),
        units = TextEditingController(text: '$units');

  /// Builds a row from one of the preset's groups, so the wizard and the
  /// Admin preset cannot describe the same building differently.
  _PlanRow.of(FloorPlan p)
      : type = p.type,
        from = TextEditingController(text: '${p.fromFloor}'),
        to = TextEditingController(text: '${p.toFloor}'),
        units = TextEditingController(text: '${p.unitsPerFloor}');
  final TextEditingController from, to, units;
  UnitType type;

  FloorPlan? get plan {
    final f = int.tryParse(from.text.trim()), t = int.tryParse(to.text.trim()), u = int.tryParse(units.text.trim());
    if (f == null || t == null || u == null) return null;
    return FloorPlan(fromFloor: f, toFloor: t, unitsPerFloor: u, type: type);
  }

  void dispose() {
    from.dispose();
    to.dispose();
    units.dispose();
  }
}

class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key, required this.user, required this.onCreated});
  final User user;
  final VoidCallback onCreated;

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  final _name = TextEditingController();
  final _city = TextEditingController(text: 'Addis Ababa');
  final _threshold = TextEditingController(text: '30,000');
  // Starts as the building on the design canvas: 1–3 commercial, 4–10 homes.
  final List<_PlanRow> _rows = [
    _PlanRow(from: 1, to: 3, units: 4, type: UnitType.office),
    _PlanRow(from: 4, to: 10, units: 6, type: UnitType.apartment),
  ];
  bool _vat = true;
  bool _busy = false;
  String? _error;

  /// Replaces the floor groups with the building the design was drawn for.
  void _applyPreset() {
    final rows = [for (final p in mixedUseBGPlus10()) _PlanRow.of(p)];
    setState(() {
      for (final r in _rows) {
        r.dispose();
      }
      _rows
        ..clear()
        ..addAll(rows);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _threshold.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  List<FloorPlan>? get _plans {
    final out = <FloorPlan>[];
    for (final r in _rows) {
      final p = r.plan;
      if (p == null) return null;
      out.add(p);
    }
    return out;
  }

  Future<void> _create() async {
    final plans = _plans;
    final problem = _name.text.trim().isEmpty
        ? 'Give the building a name.'
        : plans == null
            ? 'Every floor group needs numbers.'
            : validatePlans(plans);
    final threshold = Money.parse(_threshold.text) ?? 0;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await BuildingSetup().createBuilding(
        user: widget.user,
        name: _name.text,
        city: _city.text,
        plans: plans!,
        vatRegistered: _vat,
        approvalThreshold: threshold,
      );
      widget.onCreated();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not create the building: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = _plans;
    final valid = plans != null && validatePlans(plans) == null;
    final total = valid ? plans.fold<int>(0, (s, p) => s + p.unitCount) : 0;

    return Slip(
      color: Grimoire.slip,
      raised: true,
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        T('The Building', style: Grimoire.display(22)),
        const SizedBox(height: 12),
        TextField(controller: _name, decoration: InputDecoration(labelText: tr('BUILDING NAME'))),
        const SizedBox(height: 10),
        TextField(controller: _city, decoration: InputDecoration(labelText: tr('CITY'))),
        const SizedBox(height: 20),
        T('Floors & Units', style: Grimoire.display(22)),
        T('GROUP FLOORS THAT HAVE THE SAME LAYOUT', style: Grimoire.label(size: 9)),
        const SizedBox(height: 10),
        for (var i = 0; i < _rows.length; i++) ...[
          _planEditor(i),
          const SizedBox(height: 8),
        ],
        Wrap(spacing: 8, children: [
          TextButton(
            onPressed: () => setState(() {
              final last = _rows.last.plan;
              final next = (last?.toFloor ?? 0) + 1;
              _rows.add(_PlanRow(from: next, to: next));
            }),
            child: const T('+ ADD FLOOR GROUP'),
          ),
          // Admin's preset button is refused once units exist, and the wizard
          // creates them — so without this the only way to get the designed
          // building is to type six groups by hand, basement included.
          TextButton(
            onPressed: _applyPreset,
            child: Text(tr('USE "$mixedUsePresetName"')),
          ),
        ]),
        Text(
          valid ? '$total UNITS ACROSS ${plans.fold<int>(0, (s, p) => s + p.floorCount)} FLOORS' : (plans == null ? '' : validatePlans(plans)!.toUpperCase()),
          style: Grimoire.label(color: valid ? Grimoire.forest : Grimoire.oxblood),
        ),
        const SizedBox(height: 18),
        T('Money Rules', style: Grimoire.display(22)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _vat,
          onChanged: (v) => setState(() => _vat = v),
          title: const T('The owner is VAT-registered'),
          subtitle: const T('Commercial units will be invoiced with 15% VAT. Homes never are.'),
        ),
        TextField(
          controller: _threshold,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: tr('EXPENSES NEEDING OWNER APPROVAL FROM (ETB)'),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Who legally owns the building (company or individuals) is set later in the Tax Center.',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || !valid ? null : _create,
          child: Text(tr(_busy ? 'WRITING THE LEDGER…' : 'OPEN THE LEDGER')),
        ),
      ]),
    );
  }

  Widget _planEditor(int i) {
    final r = _rows[i];
    Widget num(TextEditingController c, String label) => SizedBox(
          width: 86,
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: label),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Grimoire.parchment, borderRadius: BorderRadius.circular(12)),
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        num(r.from, 'FROM'),
        num(r.to, 'TO'),
        num(r.units, 'UNITS'),
        SizedBox(
          width: 210,
          child: UnitTypePicker(
            value: r.type,
            label: 'WHAT THESE ARE',
            onChanged: (t) => setState(() => r.type = t),
          ),
        ),
        if (_rows.length > 1)
          IconButton(
            tooltip: tr('Remove this group'),
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _rows.removeAt(i).dispose()),
          ),
      ]),
    );
  }
}
