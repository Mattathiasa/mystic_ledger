import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../theme/estates_theme.dart';
import '../../widgets/grimoire_widgets.dart';

/// Shown to a signed-in user who is not in any building yet.
/// (Creating a building and joining with an invite code come next.)
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key, required this.user, required this.onReady});

  final User user;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('WELCOME, ${(user.displayName ?? user.email ?? '').toUpperCase()}', style: Grimoire.label(color: Grimoire.gold)),
              Text('No Building Yet', style: Grimoire.display(36)),
              const SizedBox(height: 12),
              const Observation('You are not a member of any building. Ask the owner for an invite code.'),
              const SizedBox(height: 20),
              Row(children: [
                FilledButton(onPressed: onReady, child: const Text('CHECK AGAIN')),
                const SizedBox(width: 8),
                TextButton(onPressed: FirebaseAuth.instance.signOut, child: const Text('Sign out')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
