import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/alerts.dart';
import '../l10n/l10n.dart';

/// Schedules the alerts `domain/alerts.dart` decides on — nothing leaves the
/// device, and no server is involved.
///
/// This is the thin half on purpose: what to say and when to say it is a pure
/// function with tests, and everything here is the plugin call around it.
/// Mirrors the sibling app's `NotificationService`, including the two things
/// that app learned the hard way: the timezone has to be set explicitly or
/// schedules land in UTC, and exact alarms are unavailable on some Android
/// builds, so an inexact schedule inside a try/catch beats a crash.
class LocalAlerts {
  LocalAlerts._();

  static final LocalAlerts instance = LocalAlerts._();

  final _plugin = FlutterLocalNotificationsPlugin();

  /// Taps, carrying the alert's key (`deadline:d1:day`, `rent:2026-12-05`).
  /// The shell listens and opens the screen the key names.
  final _taps = StreamController<String>.broadcast();
  Stream<String> get onTap => _taps.stream;

  bool _ready = false;
  bool _granted = false;

  /// The web has no plugin: the browser's own Notification API is a different
  /// mechanism, and the same information is on the Overview anyway.
  bool get supported => !kIsWeb;

  Future<void> init() async {
    if (!supported || _ready) return;

    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Africa/Addis_Ababa'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    // Not the launcher icon: Android draws only its alpha here, so a filled
    // icon would show as a blank square.
    const android = AndroidInitializationSettings('ic_notification');
    const darwin = DarwinInitializationSettings(
      // Asked for at the first arm instead, so the prompt arrives when the
      // building has something to remind anybody about.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: darwin, macOS: darwin),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _taps.add(payload);
      },
    );
    _ready = true;
  }

  /// Asks once. Returns whether alerts may be shown.
  Future<bool> askPermission() async {
    if (!supported) return false;
    if (!_ready) await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        _granted = await android.requestNotificationsPermission() ?? false;
        return _granted;
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        _granted = await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
        return _granted;
      }
    } catch (_) {
      // A platform that cannot be asked is a platform that will not show
      // them; the ledger itself is unaffected either way.
    }
    return _granted;
  }

  /// Replaces everything scheduled with [alerts].
  ///
  /// Safe to call on every resume, which is the point: ids come from the
  /// alert's key, so re-arming overwrites rather than piling a second copy
  /// beside the first. Alerts that have dropped off the list — a deadline
  /// marked done, a lease replaced — go when the slate is cleared.
  Future<void> arm(List<ScheduledAlert> alerts) async {
    if (!supported) return;
    if (!_ready) await init();
    if (!_granted) return;

    try {
      await _plugin.cancelAll();
    } catch (_) {
      return;
    }

    final now = tz.TZDateTime.now(tz.local);
    for (final alert in alerts) {
      final when = tz.TZDateTime.from(alert.when, tz.local);
      if (!when.isAfter(now)) continue;
      try {
        await _plugin.zonedSchedule(
          alert.id,
          tr(alert.title),
          alert.body,
          when,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'estates_alerts',
              tr('Ledger reminders'),
              channelDescription: tr('Rent days, filing dates and rents ending'),
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: const DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: alert.payload,
        );
      } catch (_) {
        // One alert that cannot be scheduled must not take the rest with it.
      }
    }
  }

  /// Shows one notification right now, for a push that arrived while the app
  /// was open.
  ///
  /// Android does not display a notification to a foregrounded app, so the
  /// platform channel hands the message to Dart and this puts it on screen.
  /// Its own channel, because an approval someone is waiting on is not the
  /// same kind of thing as a reminder that rent is due; a phone can silence
  /// one without silencing the other.
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!supported) return;
    if (!_ready) await init();
    if (!_granted) return;
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'clarion_approvals',
            tr('Decisions and approvals'),
            channelDescription: tr('When somebody else needs you to look at something'),
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (_) {
      // Nothing here is the ledger; a notification that will not show is not
      // worth taking the screen down for.
    }
  }

  /// Everything scheduled, for a settings switch or a sign-out.
  Future<void> clear() async {
    if (!supported || !_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
