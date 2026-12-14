import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'l10n/l10n.dart';
import 'screens/auth/auth_gate.dart';
import 'services/local_alerts.dart';
import 'session/session.dart';
import 'theme/estates_theme.dart';
import 'theme/motion.dart';

/// `flutter run`                               → real mode once Firebase is
///                                               configured, sample otherwise
/// `flutter run --dart-define=ESTATES_DEMO=true` → always the sample building
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await L10n.instance.load();
  // Rent days, filing dates and leases ending, scheduled on the device. No
  // server and no Cloud Functions, so this works on the free plan and offline.
  await LocalAlerts.instance.init();
  var firebaseReady = false;
  // Why Firebase did not start, when it was supposed to. Carried into the app
  // rather than printed: debugPrint says nothing in a release build, so a
  // misconfigured deployment would quietly serve the sample building and look
  // identical to the demo.
  String? firebaseProblem;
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
      firebaseProblem = '$e';
      debugPrint('Estates: Firebase not available, opening the sample building ($e)');
    }
  }
  runApp(EstatesApp(firebaseReady: firebaseReady, firebaseProblem: firebaseProblem));
}

class EstatesApp extends StatelessWidget {
  const EstatesApp({super.key, required this.firebaseReady, this.firebaseProblem});
  final bool firebaseReady;

  /// Set only when Firebase was meant to start and did not.
  final String? firebaseProblem;

  @override
  Widget build(BuildContext context) {
    // Keyed by language: switching rebuilds every screen, const ones too.
    return ListenableBuilder(
      listenable: L10n.instance,
      builder: (context, _) => MaterialApp(
        key: ValueKey(L10n.instance.code),
        title: 'Clarion',
        debugShowCheckedModeBanner: false,
        theme: Grimoire.theme(),
        scrollBehavior: const GrimoireScrollBehavior(), // rule 19: rubber-band past bounds, everywhere
        home: firebaseReady
            ? const AuthGate()
            : BuildingSession.demo(because: firebaseProblem),
      ),
    );
  }
}
