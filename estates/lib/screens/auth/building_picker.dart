import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../data/building_setup.dart';
import '../../l10n/l10n.dart';
import '../../models/member.dart';
import '../../theme/estates_theme.dart';
import '../../theme/motion.dart';
import '../../widgets/grimoire_widgets.dart';
import 'onboarding_screen.dart';

/// Shown when somebody belongs to more than one building and none is
/// remembered — an owner of their own building who is also finance staff in
/// another, say.
///
/// The building's name lives on its own document, which only a member may
/// read, so each row fetches its own name. A row whose name cannot be read
/// still opens: the membership is what grants access, and a failed read here
/// is a transient thing, not a permission problem.
class BuildingPicker extends StatelessWidget {
  const BuildingPicker({
    super.key,
    required this.memberships,
    required this.onPick,
    required this.onJoinAnother,
    required this.user,
    required this.onReady,
  });

  final List<Membership> memberships;
  final ValueChanged<String> onPick;
  final VoidCallback onJoinAnother;
  final User user;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Grimoire.parchment,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr('PROFILE'), style: Grimoire.label(size: 11, color: Grimoire.gold)),
                  const SizedBox(height: 4),
                  Text(tr('Which ledger?'), style: Grimoire.display(30)),
                  const SizedBox(height: 8),
                  const T('You hold a key to more than one building. Pick one — the app '
                      'remembers it for next time.'),
                  const SizedBox(height: 20),
                  for (final m in memberships) ...[
                    _BuildingRow(membership: m, onPick: () => onPick(m.buildingId)),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      GrimoireRoute<void>(
                        builder: (_) => OnboardingScreen(user: user, onReady: onReady),
                      ),
                    ),
                    child: const T('JOIN OR OPEN ANOTHER BUILDING'),
                  ),
                  TextButton(
                    onPressed: FirebaseAuth.instance.signOut,
                    child: const T('SIGN OUT'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _BuildingRow extends StatelessWidget {
  const _BuildingRow({required this.membership, required this.onPick});

  final Membership membership;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        future: FirebaseFirestore.instance.collection('buildings').doc(membership.buildingId).get(),
        builder: (context, snap) {
          final data = snap.data?.data();
          final name = (data?['name'] as String?)?.trim();
          final city = (data?['city'] as String?)?.trim();
          return LedgerRow(
            color: Grimoire.slipLow,
            onTap: onPick,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    name == null || name.isEmpty ? tr('Opening…') : name,
                    style: Grimoire.figure(15),
                  ),
                  Text(
                    [
                      if (city != null && city.isNotEmpty) city,
                      membership.orderedRoles.map((r) => tr(r.label)).join(' + '),
                    ].join(' · '),
                    style: Grimoire.label(size: 9),
                  ),
                ]),
              ),
              const Icon(Icons.chevron_right, color: Grimoire.gold),
            ]),
          );
        },
      );
}
