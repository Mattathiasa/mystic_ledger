import 'package:firebase_auth/firebase_auth.dart';

/// What the platform knows about this person beyond any one building.
///
/// Today that is a single flag: the `superAdmin` custom claim set by
/// `server/scripts/grant-superadmin.mjs`. It is NOT a [MemberRole] and lives
/// in no members list — one person may run the service and belong to no
/// building at all. Provided above [EstatesState] so every screen can ask,
/// and read once per cold start: a claim cannot change while the app runs.
class PlatformSession {
  const PlatformSession({this.isSuperAdmin = false});

  /// The sample building and every ordinary account.
  static const none = PlatformSession();

  final bool isSuperAdmin;

  /// One forced token refresh, at the one moment the app starts and somebody
  /// is signed in. Forcing it is what makes a freshly granted flag take
  /// effect on the next cold start rather than whenever the cached token
  /// would have expired. A failure is not fatal: the app opens as an
  /// ordinary account, which is the safe answer.
  static Future<PlatformSession> read(User user) async {
    try {
      final token = await user.getIdTokenResult(true);
      return PlatformSession(isSuperAdmin: token.claims?['superAdmin'] == true);
    } catch (_) {
      return none;
    }
  }
}
