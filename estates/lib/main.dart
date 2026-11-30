import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'l10n/l10n.dart';
import 'screens/auth/auth_gate.dart';
import 'session/session.dart';
import 'theme/estates_theme.dart';

/// `flutter run`                               → real mode once Firebase is
///                                               configured, sample otherwise
/// `flutter run --dart-define=ESTATES_DEMO=true` → always the sample building
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await L10n.instance.load();
  var firebaseReady = false;
  const forceDemo = bool.fromEnvironment('ESTATES_DEMO');
  if (!forceDemo) {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      // Keep a full local copy so the ledger opens and records entries with
      // no connection (common on Ethiopian mobile data); writes sync later.
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      firebaseReady = true;
    } catch (e) {
      debugPrint('Estates: Firebase not available, opening the sample building ($e)');
    }
  }
  runApp(EstatesApp(firebaseReady: firebaseReady));
}

class EstatesApp extends StatelessWidget {
  const EstatesApp({super.key, required this.firebaseReady});
  final bool firebaseReady;

  @override
  Widget build(BuildContext context) {
    // Keyed by language: switching rebuilds every screen, const ones too.
    return ListenableBuilder(
      listenable: L10n.instance,
      builder: (context, _) => MaterialApp(
        key: ValueKey(L10n.instance.code),
        title: 'Mystic Ledger Estates',
        debugShowCheckedModeBanner: false,
        theme: Grimoire.theme(),
        home: firebaseReady ? const AuthGate() : BuildingSession.demo(),
      ),
    );
  }
}
