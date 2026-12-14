import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/building_policy.dart';
import '../models/member.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';

/// The platform super admin's desk.
///
/// Every building on the service, who holds a key in each, and the
/// permissions matrix they run on. This screen is deliberately narrow: it
/// can read anything and repair roles and matrices, and it has no balances,
/// invoices, payments, close buttons or seals to click. The rules enforce
/// that; the screen simply does not pretend otherwise.
///
/// The flag that opens this screen is a custom claim set by
/// `server/scripts/grant-superadmin.mjs`, never a membership.
class PlatformScreen extends StatelessWidget {
  const PlatformScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('buildings').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return _Problem(message: 'Could not read the buildings: ${snap.error}');
        }
        final buildings = [...?snap.data?.docs]
          ..sort((a, b) => ((a.data()['name'] ?? '') as String)
              .toLowerCase()
              .compareTo(((b.data()['name'] ?? '') as String).toLowerCase()));
        return CustomScrollView(
          slivers: [
            SliverAppBar.large(
              pinned: true,
              backgroundColor: Grimoire.appBar,
              foregroundColor: Grimoire.ink,
              title: Text(tr('Platform')),
              titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
              toolbarTextStyle: Grimoire.display(18),
            ),
            SliverPadding(
              padding: pageCritical(context),
              sliver: SliverList.list(children: [
                Text(tr('EVERY BUILDING ON THE SERVICE').toUpperCase(),
                    style: Grimoire.label(size: 11)),
                const SizedBox(height: 12),
                const Observation(
                  'You can read every building, change anyone’s roles and edit the '
                  'permissions matrix. Money, invoices, the seal, closed months, '
                  'payroll, billing and a building’s own settings stay closed to '
                  'this account — the rules refuse them, not just this screen.',
                ),
                const SizedBox(height: 18),
                if (snap.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator(color: Grimoire.gold))
                else if (buildings.isEmpty)
                  const T('No buildings yet.')
                else
                  for (final doc in buildings) ...[
                    _BuildingCard(document: doc),
                    const SizedBox(height: 12),
                  ],
              ]),
            ),
          ],
        );
      },
    );
  }
}

class _BuildingCard extends StatefulWidget {
  const _BuildingCard({required this.document});
  final QueryDocumentSnapshot<Map<String, dynamic>> document;

  @override
  State<_BuildingCard> createState() => _BuildingCardState();
}

class _BuildingCardState extends State<_BuildingCard> {
  bool _open = false;

  String get _id => widget.document.id;

  @override
  Widget build(BuildContext context) {
    final b = widget.document.data();
    final name = (b['name'] ?? 'Unnamed building') as String;
    final city = (b['city'] ?? '') as String;
    final floors = b['floorCount'];
    return Slip(
      padding: const EdgeInsets.all(18),
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: Grimoire.display(20)),
                const SizedBox(height: 2),
                Text(
                  [if (city.isNotEmpty) city, if (floors != null) '$floors floors', _id].join(' · '),
                  style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft),
                ),
              ]),
            ),
            Icon(_open ? Icons.expand_less : Icons.expand_more, color: Grimoire.inkSoft),
          ]),
        ),
        if (_open) ...[
          const SizedBox(height: 18),
          Text(tr('MEMBERS'), style: Grimoire.label(size: 11)),
          const SizedBox(height: 6),
          _Members(buildingId: _id),
          const SizedBox(height: 18),
          _MatrixEditor(buildingId: _id),
        ],
      ]),
    );
  }
}

class _Members extends StatelessWidget {
  const _Members({required this.buildingId});
  final String buildingId;

  Future<void> _changeRoles(BuildContext context, Member member) async {
    final chosen = {...member.roles};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          backgroundColor: Grimoire.parchment,
          title: Text('Change ${member.name}’s roles'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final r in MemberRole.values)
              CheckboxListTile(
                value: chosen.contains(r),
                title: Text(tr(r.label)),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: chosen.length == 1 && chosen.contains(r)
                    ? null
                    : (v) => setLocal(() => v == true ? chosen.add(r) : chosen.remove(r)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, true),
              child: const T('SAVE'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFirestore.instance
          .collection('buildings')
          .doc(buildingId)
          .collection('members')
          .doc(member.uid)
          // Enum order, owner first — the same list the invite rule compares
          // against and every other reader expects.
          .update({'roles': [for (final r in rolesInOrder(chosen)) r.name]});
      if (context.mounted) showSuccess(context, '${member.name}: ${rolesLabel(chosen)}');
    } catch (e) {
      if (context.mounted) showResult(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('buildings')
          .doc(buildingId)
          .collection('members')
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Text('Could not read the members: ${snap.error}',
              style: const TextStyle(fontSize: 12, color: Grimoire.oxblood));
        }
        final members = [...?snap.data?.docs]
            .map((d) => Member.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.primary.index.compareTo(b.primary.index));
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator(color: Grimoire.gold)),
          );
        }
        if (members.isEmpty) return const T('Nobody holds a key yet.');
        return Column(children: [
          for (final m in members)
            LedgerRow(
              color: Colors.transparent,
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(m.email.isEmpty ? m.uid : m.email,
                        style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
                  ]),
                ),
                Text(m.roleLabel, style: const TextStyle(fontSize: 12)),
                IconButton(
                  tooltip: tr('Change roles…'),
                  onPressed: () => _changeRoles(context, m),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              ]),
            ),
        ]);
      },
    );
  }
}

class _MatrixEditor extends StatefulWidget {
  const _MatrixEditor({required this.buildingId});
  final String buildingId;

  @override
  State<_MatrixEditor> createState() => _MatrixEditorState();
}

class _MatrixEditorState extends State<_MatrixEditor> {
  Set<String>? _manager;
  Set<String>? _finance;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('buildings')
          .doc(widget.buildingId)
          .collection('policy')
          .doc('approvals')
          .get();
      final policy = doc.exists ? BuildingPolicy.fromMap(doc.data()!) : const BuildingPolicy();
      if (!mounted) return;
      setState(() {
        _manager = {...policy.managerCapabilities};
        _finance = {...policy.financeCapabilities};
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance
          .collection('buildings')
          .doc(widget.buildingId)
          .collection('policy')
          .doc('approvals')
          // Merge, so the approval count and scheduling defaults this screen
          // does not show are left exactly as the building set them.
          .set({
        'managerCapabilities': _manager!.toList(),
        'financeCapabilities': _finance!.toList(),
      }, SetOptions(merge: true));
      if (mounted) showSuccess(context, 'Matrix saved');
    } catch (e) {
      if (mounted) showResult(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return T('Could not read the matrix: $_error');
    if (_manager == null || _finance == null) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Center(child: CircularProgressIndicator(color: Grimoire.gold)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('WHAT MANAGER AND FINANCE CAN DO'), style: Grimoire.label(size: 11)),
      const SizedBox(height: 4),
      const Observation('An owner always has everything. Approval and every '
          'ownership action stay owner-only however this is set.'),
      const SizedBox(height: 8),
      Row(children: [
        const Expanded(flex: 3, child: SizedBox()),
        Expanded(child: Text(tr('MANAGER'), style: Grimoire.label(size: 10), textAlign: TextAlign.center)),
        Expanded(child: Text(tr('FINANCE'), style: Grimoire.label(size: 10), textAlign: TextAlign.center)),
      ]),
      for (final capability in kCapabilities)
        Row(children: [
          Expanded(flex: 3, child: Text(capability)),
          Expanded(
            child: Checkbox(
              value: _manager!.contains(capability),
              onChanged: (v) => setState(() => v == true
                  ? _manager!.add(capability)
                  : _manager!.remove(capability)),
            ),
          ),
          Expanded(
            child: Checkbox(
              value: _finance!.contains(capability),
              onChanged: (v) => setState(() => v == true
                  ? _finance!.add(capability)
                  : _finance!.remove(capability)),
            ),
          ),
        ]),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(tr(_busy ? 'SAVING…' : 'SAVE MATRIX')),
        ),
      ),
    ]);
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        ),
      );
}
