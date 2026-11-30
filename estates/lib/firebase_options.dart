// PLACEHOLDER — replace by running, inside estates/:
//
//   flutterfire configure --project=<your-estates-firebase-project>
//
// Until then the app starts on the in-memory sample building.
import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Firebase is not configured for Estates yet — run `flutterfire configure`.');
}
