import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'am.dart';

/// English ⇄ Amharic for the interface.
///
/// English text in the code is the key; [amharic] maps it to Amharic, and any
/// string without a translation simply stays English. Money figures, names,
/// unit labels and audit entries are data and are never translated.
///
/// Switching language rebuilds the whole app once (the root is keyed by the
/// language), so even `const` widgets pick up the change.
class L10n extends ChangeNotifier {
  L10n._();
  static final L10n instance = L10n._();

  static const _prefsKey = 'estates.language';

  bool _amharic = false;
  bool get isAmharic => _amharic;
  String get code => _amharic ? 'am' : 'en';

  /// Reads the saved choice; call once before runApp.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _amharic = prefs.getString(_prefsKey) == 'am';
    } catch (_) {
      // No storage (e.g. a test) — stay in English.
    }
  }

  Future<void> setAmharic(bool value) async {
    if (value == _amharic) return;
    _amharic = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, value ? 'am' : 'en');
    } catch (_) {}
  }
}

/// Translates an interface string for the current language.
String tr(String english) => L10n.instance.isAmharic ? (amharic[english] ?? english) : english;

/// A `Text` whose (English) string is translated. Use for fixed interface
/// text; use plain `Text` for data such as names and amounts.
class T extends StatelessWidget {
  const T(this.text, {super.key, this.style, this.textAlign, this.overflow, this.maxLines});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;

  @override
  Widget build(BuildContext context) =>
      Text(tr(text), style: style, textAlign: textAlign, overflow: overflow, maxLines: maxLines);
}

/// "አማርኛ" / "English" switch for the sidebar and the sign-in screen.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l = L10n.instance;
    return TextButton.icon(
      onPressed: () => l.setAmharic(!l.isAmharic),
      icon: Icon(Icons.translate, size: 18, color: color),
      label: Text(l.isAmharic ? 'English' : 'አማርኛ', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
    );
  }
}
