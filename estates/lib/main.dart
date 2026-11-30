import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data/demo_repository.dart';
import 'data/estates_repository.dart';
import 'data/firestore_repository.dart';
import 'firebase_options.dart';
import 'screens/shell.dart';
import 'state/estates_state.dart';
import 'theme/estates_theme.dart';

/// Run with the sample building:   flutter run
/// Force the sample building even after Firebase is set up:
///                                  flutter run --dart-define=ESTATES_DEMO=true
///
/// Real mode (phase 2) needs a signed-in user whose `userBuildings/{uid}`
/// document points at a building they are a member of. Sign-in and building
/// onboarding screens are not built yet, so until then the app falls back to
/// the sample building whenever there is no signed-in member.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await _chooseRepository();
  runApp(EstatesApp(repository: repo));
}

Future<EstatesRepository> _chooseRepository() async {
  const forceDemo = bool.fromEnvironment('ESTATES_DEMO');
  if (forceDemo) return DemoEstatesRepository();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return DemoEstatesRepository();
    final pointer = await FirestoreEstatesRepository.buildingFor(user.uid);
    if (pointer == null) return DemoEstatesRepository();
    return FirestoreEstatesRepository(
      buildingId: pointer,
      currentUid: user.uid,
      currentName: user.displayName ?? user.email ?? 'Member',
    );
  } catch (e) {
    debugPrint('Estates: using the sample building ($e)');
    return DemoEstatesRepository();
  }
}

class EstatesApp extends StatelessWidget {
  const EstatesApp({super.key, required this.repository});
  final EstatesRepository repository;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => EstatesState(repository),
      child: MaterialApp(
        title: 'Mystic Ledger Estates',
        debugShowCheckedModeBanner: false,
        theme: Grimoire.theme(),
        home: const EstatesShell(),
      ),
    );
  }
}
