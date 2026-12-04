import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../data/building_setup.dart';
import '../../data/firestore_repository.dart';
import '../../session/session.dart';
import '../../theme/estates_theme.dart';
import 'building_picker.dart';
import 'onboarding_screen.dart';
import 'sign_in_screen.dart';

/// Decides what the app opens on:
///   signed out                → sign-in (with a door to the sample building)
///   no buildings              → onboarding (create one or join with a code)
///   one building              → that building's ledger
///   several, none remembered  → a picker
///
/// Somebody can be an owner of their own building and finance staff in
/// another, so "which building" is a real question once more than one
/// exists. `userBuildings/{uid}` remembers the last one so it is asked once,
/// not every visit.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _demo = false;
  String? _lookupUid;
  Future<_Opening>? _lookup;

  /// Chosen in the picker this session, overriding what was remembered.
  String? _chosen;

  /// Re-reads the memberships, e.g. after creating or joining a building.
  void _reload() => setState(() {
        _lookupUid = null;
        _chosen = null;
      });

  Future<_Opening> _openingFor(User user) {
    if (_lookupUid != user.uid || _lookup == null) {
      _lookupUid = user.uid;
      _lookup = _resolve(user);
    }
    return _lookup!;
  }

  Future<_Opening> _resolve(User user) async {
    final memberships = await BuildingSetup.membershipsFor(user);
    final remembered = await FirestoreEstatesRepository.buildingFor(user.uid);
    return _Opening(memberships, remembered);
  }

  /// Opens [buildingId] and remembers it for next time.
  Future<void> _open(User user, String buildingId) async {
    await BuildingSetup.remember(user, buildingId);
    if (mounted) setState(() => _chosen = buildingId);
  }

  @override
  Widget build(BuildContext context) {
    if (_demo) {
      return BuildingSession.demo(onExit: () => setState(() => _demo = false));
    }
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, auth) {
        if (auth.connectionState == ConnectionState.waiting) return const _Loading();
        final user = auth.data;
        if (user == null) {
          _lookupUid = null;
          return SignInScreen(onExploreDemo: () => setState(() => _demo = true));
        }
        return FutureBuilder<_Opening>(
          future: _openingFor(user),
          builder: (context, pointer) {
            if (pointer.connectionState != ConnectionState.done) return const _Loading();
            if (pointer.hasError) {
              return _Problem(
                message: 'Could not open your building: ${pointer.error}',
                onRetry: _reload,
              );
            }
            final opening = pointer.data!;
            final buildingId = _chosen ?? opening.openDirectly;
            if (buildingId == null) {
              // Nothing to open: either no memberships at all, or several and
              // none remembered.
              return opening.memberships.isEmpty
                  ? OnboardingScreen(user: user, onReady: _reload)
                  : BuildingPicker(
                      memberships: opening.memberships,
                      onPick: (id) => _open(user, id),
                      onJoinAnother: () => setState(() => _chosen = null),
                      user: user,
                      onReady: _reload,
                    );
            }
            return BuildingSession(
              key: ValueKey('$buildingId/${user.uid}'),
              repository: FirestoreEstatesRepository(
                buildingId: buildingId,
                currentUid: user.uid,
                currentName: user.displayName?.isNotEmpty == true ? user.displayName! : (user.email ?? 'Member'),
              ),
              controls: SessionControls(
                signOut: FirebaseAuth.instance.signOut,
                forgetBuilding: () async {
                  await BuildingSetup().forgetBuilding(user);
                  _reload();
                },
                switchBuilding: opening.memberships.length < 2
                    ? null
                    : () async {
                        // Forget the remembered one so the picker shows.
                        await BuildingSetup().forgetBuilding(user);
                        _reload();
                      },
              ),
            );
          },
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Grimoire.gold)),
      );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const T('TRY AGAIN')),
              TextButton(onPressed: FirebaseAuth.instance.signOut, child: const T('Sign out')),
            ]),
          ),
        ),
      );
}

/// What the gate needs to decide: every building this user is in, and which
/// one they last opened.
class _Opening {
  const _Opening(this.memberships, this.remembered);

  final List<Membership> memberships;
  final String? remembered;

  /// See `buildingToOpen` in `data/building_setup.dart`, which is where the
  /// decision lives so it can be tested without Firebase.
  String? get openDirectly => buildingToOpen(memberships, remembered);
}
