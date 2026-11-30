import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/messages.dart';

/// Hands a written message to the phone's own SMS or WhatsApp app.
///
/// Nothing is sent by Estates itself: the finance person sees the message
/// and presses send. That keeps the app on Firebase's free Spark plan (no
/// SMS gateway, no Cloud Functions) and keeps a human in the loop.
class Messaging {
  Messaging._();

  static Future<bool> sms(String phone, String text) {
    final number = normalizeEthiopianPhone(phone);
    return launchUrl(Uri(
      scheme: 'sms',
      path: number == null ? phone.trim() : '+$number',
      queryParameters: {'body': text},
    ));
  }

  /// False when the number isn't a usable Ethiopian mobile number.
  static Future<bool> whatsApp(String phone, String text) async {
    final number = normalizeEthiopianPhone(phone);
    if (number == null) return false;
    return launchUrl(
      Uri.https('wa.me', '/$number', {'text': text}),
      mode: LaunchMode.externalApplication,
    );
  }

  static Future<void> copy(String text) => Clipboard.setData(ClipboardData(text: text));
}
