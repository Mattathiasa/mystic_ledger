import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/push_kind.dart';
import 'local_alerts.dart';

export '../domain/push_kind.dart' show PushKind;

/// Push, for the one kind of news a device cannot work out alone.
///
/// Everything a phone *can* know by itself — rent days, filing dates, a lease
/// about to end — is scheduled on the device by [LocalAlerts], free and
/// offline. This is only for *somebody else did something that needs you*.
///
/// Spark gives FCM away and withholds Cloud Functions, so there is no
/// Firestore trigger behind this: the app asks `estates/server` to send, after
/// its own write has succeeded. If that ask fails the entry still stands and
/// the push does not arrive — the in-app list is the source of truth and a
/// notification is only a nudge. [nudge] therefore never throws.
class Push {
  Push._();

  static final Push instance = Push._();

  /// Where `estates/server` is deployed. Empty by default so a build that has
  /// not been told stays silent instead of posting to nowhere:
  /// `--dart-define=ESTATES_PUSH_URL=https://tewekay-push.vercel.app`
  static const endpoint = String.fromEnvironment('ESTATES_PUSH_URL');

  /// Firebase console → Cloud Messaging → Web Push certificates. The web
  /// needs it; `getToken` returns null without it and says nothing:
  /// `--dart-define=ESTATES_VAPID_KEY=...`
  static const vapidKey = String.fromEnvironment('ESTATES_VAPID_KEY');

  /// Taps on a push, carrying the `screen` the server named. The shell listens
  /// and opens it — the same stream shape [LocalAlerts.onTap] has.
  final _taps = StreamController<String>.broadcast();
  Stream<String> get onTap => _taps.stream;

  bool _ready = false;
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _foreground;
  StreamSubscription<RemoteMessage>? _opened;

  /// False where there is nothing to register with, so every caller can ask
  /// one question instead of three.
  bool get configured => endpoint.isNotEmpty;

  /// Asks for permission, registers this device, and starts listening.
  ///
  /// Safe to call on every sign-in: the device document's id is the token, so
  /// re-registering overwrites rather than accumulating.
  Future<void> start() async {
    if (_ready) return;
    if (kIsWeb && vapidKey.isEmpty) {
      // getToken would return null and the failure would be invisible.
      debugPrint('Push: no VAPID key, so web push is off.');
      return;
    }
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }

      final token = await messaging.getToken(vapidKey: kIsWeb ? vapidKey : null);
      if (token != null) await _register(token);

      // A token is replaced when the app is reinstalled or the browser clears
      // its storage. The old document is left for the server to delete when
      // FCM reports it dead — deleting it here would need to know which one
      // it was, and the token that is being replaced is already gone.
      _refresh = messaging.onTokenRefresh.listen(_register);

      _foreground = FirebaseMessaging.onMessage.listen(_onForeground);
      _opened = FirebaseMessaging.onMessageOpenedApp.listen((m) {
        final screen = m.data['screen'];
        if (screen is String && screen.isNotEmpty) _taps.add(screen);
      });
      _ready = true;
    } catch (e) {
      // A device that cannot be registered simply does not get pushes. The
      // ledger is unaffected, and the Overview still shows everything.
      debugPrint('Push: could not start — $e');
    }
  }

  /// Android does not show a notification to a foregrounded app, so put it on
  /// screen through the plugin that is already initialised.
  Future<void> _onForeground(RemoteMessage m) async {
    final n = m.notification;
    if (n == null) return;
    final screen = m.data['screen'];
    await LocalAlerts.instance.show(
      // The id has to fit a 32-bit int; the token-free parts of the message
      // are what make it stable, so a resend replaces rather than repeats.
      id: _smallHash('${m.data['kind']}_${m.data['id']}'),
      title: n.title ?? 'Tewekay Profile',
      body: n.body ?? '',
      payload: screen is String ? screen : null,
    );
  }

  Future<void> _register(String token) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || token.isEmpty) return;
    // Exactly the three fields `firestore.rules` accepts here, and nothing
    // else: a device document is reachable, not readable by anyone else.
    await FirebaseFirestore.instance
        .collection('userBuildings')
        .doc(uid)
        .collection('devices')
        .doc(token)
        .set({
      'platform': _platform,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static String get _platform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'macos';
    }
  }

  /// Asks the server to tell whoever needs telling. Never throws: the write
  /// this follows has already succeeded.
  Future<void> nudge({
    required String buildingId,
    required PushKind kind,
    required String docId,
  }) async {
    if (!configured) return;
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) return;
      await http
          .post(
            Uri.parse('$endpoint/api/notify'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'buildingId': buildingId,
              'kind': kind.name,
              'docId': docId,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('Push: nobody was told — $e');
    }
  }

  Future<void> stop() async {
    await _refresh?.cancel();
    await _foreground?.cancel();
    await _opened?.cancel();
    _refresh = null;
    _foreground = null;
    _opened = null;
    _ready = false;
  }
}

/// FNV-1a, folded into a positive 31-bit int.
///
/// `String.hashCode` is not stable across Dart versions, and a notification id
/// that changes between releases would show the same message twice. The same
/// reasoning as `domain/alerts.dart`, which does this for the same reason.
int _smallHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = (h ^ c) & 0xffffffff;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}
