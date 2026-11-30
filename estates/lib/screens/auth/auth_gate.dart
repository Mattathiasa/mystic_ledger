import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../data/building_setup.dart';
import '../../data/firestore_repository.dart';
import '../../session/session.dart';
import '../../theme/estates_theme.dart';
import 'onboarding_screen.dart';
import 'sign_in_screen.dart';

/// Decides what the app opens on:
///   signed out            → sign-in (with a door to the sample building)
///   signed in, no building → onboarding (create one or join with a code)
///   signed in, building    → that building's ledger
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _demo = false;
  String? _lookupUid;
  Future<String?>? _lookup;

  /// Re-reads `userBuildings/{uid}`, e.g. after creating or joining a building.
  void _reload() => setState(() => _lookupUid = null);

  Future<String?> _buildingFor(User user) {
    if (_lookupUid != user.uid || _lookup == null) {
      _lookupUid = user.uid;
      _lookup = FirestoreEstatesRepository.buildingFor(user.uid);
    }
    return _lookup!;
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
        return FutureBuilder<String?>(
          future: _buildingFor(user),
          builder: (context, pointer) {
            if (pointer.connectionState != ConnectionState.done) return const _Loading();
            if (pointer.hasError) {
              return _Problem(
                message: 'Could not open your building: ${pointer.error}',
                onRetry: _reload,
              );
            }
            final buildingId = pointer.data;
            if (buildingId == null) return OnboardingScreen(user: user, onReady: _reload);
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
