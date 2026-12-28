import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/building_policy.dart';
import '../theme/estates_theme.dart';
import 'grimoire_widgets.dart';
import 'responsive.dart';

/// Every page and every action in the app, with a box each for the manager
/// and for finance. Shared by Admin and the platform desk, so the two can
/// never offer different lists.
///
/// The owner's column is not drawn as boxes to tick: an owner always has
/// everything, and what only an owner has is listed at the bottom.
class PermissionsMatrix extends StatelessWidget {
  const PermissionsMatrix({super.key, required this.policy, required this.onChanged});

  final BuildingPolicy policy;

  /// Null shows the matrix read-only.
  final ValueChanged<BuildingPolicy>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('WHAT MANAGER AND FINANCE CAN DO'), style: Grimoire.label()),
      const SizedBox(height: 4),
      const Observation('An owner always has everything. Tick a page to let a role open it, '
          'and an action to let them do it.'),
      const SizedBox(height: 14),
      _heading('PAGES THEY CAN OPEN'),
      for (final c in kPageControls) _row(c),
      const SizedBox(height: 6),
      _note('Closing Payroll also hides salaries everywhere else. Closing Members & Audit also '
          'hides recent entries. The figures on the other pages are shared between pages, so '
          'closing one of those hides the page, not the figures behind it.'),
      const SizedBox(height: 18),
      _heading('WHAT THEY CAN DO'),
      for (final c in kActionControls) _row(c),
      const SizedBox(height: 6),
      _note('An action is used from its page, so leave that page open too. A backup needs '
          'Payroll and Members & Audit open.'),
      const SizedBox(height: 18),
      Text(tr('OWNERS ONLY, ALWAYS'), style: Grimoire.label(size: 10)),
      const SizedBox(height: 6),
      for (final what in kOwnerOnlyActions)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            const Icon(Icons.lock_outline, size: 16, color: Grimoire.gold),
            const SizedBox(width: 10),
            Expanded(child: T(what)),
          ]),
        ),
    ]);
  }

  Widget _note(String text) =>
      T(text, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft));

  Widget _heading(String title) => Builder(
        builder: (context) => Row(children: [
          Expanded(child: Text(tr(title), style: Grimoire.label(size: 10))),
          for (final role in ['MANAGER', 'FINANCE'])
            SizedBox(
              width: _boxWidth(context),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tr(role), style: Grimoire.label(size: 10)),
              ),
            ),
        ]),
      );

  double _boxWidth(BuildContext context) => isCompact(context) ? 64 : 110;

  Widget _row(AccessControl control) => Builder(
        builder: (context) => Row(children: [
          Expanded(child: Text(tr(control.label))),
          for (final manager in [true, false])
            SizedBox(
              width: _boxWidth(context),
              child: Checkbox(
                key: ValueKey('${manager ? 'manager' : 'finance'}:${control.id}'),
                semanticLabel: '${tr(manager ? 'MANAGER' : 'FINANCE')} · ${tr(control.label)}',
                value: accessAllows(
                  manager ? policy.managerCapabilities : policy.financeCapabilities,
                  manager ? policy.managerBlocked : policy.financeBlocked,
                  control.id,
                ),
                onChanged: onChanged == null ? null : (v) => onChanged!(_switched(control, manager, v == true)),
              ),
            ),
        ]),
      );

  BuildingPolicy _switched(AccessControl control, bool manager, bool allowed) {
    if (manager) {
      final (caps, off) = withAccess(policy.managerCapabilities, policy.managerBlocked, control, allowed);
      return policy.copyWith(managerCapabilities: caps, managerBlocked: off);
    }
    final (caps, off) = withAccess(policy.financeCapabilities, policy.financeBlocked, control, allowed);
    return policy.copyWith(financeCapabilities: caps, financeBlocked: off);
  }
}
