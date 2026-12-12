import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// The Archivist's Grimoire palette — same values as Mystic Ledger's
/// `lib/widgets/app_theme.dart`, so the two apps feel like one family.
class Grimoire {
  Grimoire._();

  static const parchment = Color(0xFFFBFBE2); // background
  static const appBar = Color(0xFFFDFCF0);
  static const nav = Color(0xFFF5F4E8);
  static const slipLow = Color(0xFFF5F5DC); // surfaceContainerLow
  static const slip = Color(0xFFEFEFD7); // surfaceContainer
  static const slipHigh = Color(0xFFEAEAD1);
  static const slipHighest = Color(0xFFE4E4CC);

  static const gold = Color(0xFF735C00); // primary — buttons, links
  static const goldLeaf = Color(0xFFD4AF37); // rules, underlines
  static const goldWash = Color(0xFFFFE088); // highlight swash
  static const onGoldWash = Color(0xFF554300);

  static const forest = Color(0xFF3C6929); // income, paid
  static const forestWash = Color(0xFFBCF1A1);
  static const onForestWash = Color(0xFF2B5119);

  static const oxblood = Color(0xFFAD302F); // expenses, overdue
  static const oxbloodWash = Color(0xFFFFDAD6);

  static const ink = Color(0xFF1B1D0E);
  static const inkSoft = Color(0xFF4D4635);
  static const outline = Color(0xFF7F7663);

  /// Ambient shadow from the design doc: ink at ~8%, soft and low.
  static const shadow = [BoxShadow(color: Color(0x141B1D0E), blurRadius: 32, offset: Offset(0, 8))];

  /// [shadow] is sized for a whole summary card — at a small tile (a unit, a
  /// floor bar) it reads as a smudge, not a lift. These two are scaled down
  /// for that, the resting state and the hover state.
  static const tileShadow = [BoxShadow(color: Color(0x0F1B1D0E), blurRadius: 10, offset: Offset(0, 3))];
  static const tileShadowHover = [BoxShadow(color: Color(0x1F1B1D0E), blurRadius: 14, offset: Offset(0, 5))];

  /// Epilogue, Manrope and Space Grotesk have no Ethiopic letters; every
  /// style falls back to Noto Sans Ethiopic so Amharic renders, not boxes.
  static final List<String> ethiopic = [GoogleFonts.notoSansEthiopic().fontFamily!];

  /// Degrees → radians for the slight hand-placed tilts.
  static double tilt(double degrees) => degrees * math.pi / 180;

  // ── Type ────────────────────────────────────────────────────────────────

  /// Journal headings: Epilogue, black, italic.
  static TextStyle display(double size, {Color color = ink}) => GoogleFonts.epilogue(
        fontSize: size,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: -0.5,
        color: color,
      ).copyWith(fontFamilyFallback: ethiopic);

  /// Indexed labels: Space Grotesk, caps, tracked out.
  static TextStyle label({double size = 10, Color color = inkSoft, FontWeight weight = FontWeight.w700}) =>
      GoogleFonts.spaceGrotesk(fontSize: size, fontWeight: weight, letterSpacing: 1.4, color: color)
          .copyWith(fontFamilyFallback: ethiopic);

  /// All money and data: Manrope with tabular figures so columns line up.
  static TextStyle figure(double size, {Color color = ink, FontWeight weight = FontWeight.w700}) =>
      GoogleFonts.manrope(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ).copyWith(fontFamilyFallback: ethiopic);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamilyFallback: ethiopic,
      colorScheme: ColorScheme.fromSeed(
        seedColor: gold,
        primary: gold,
        secondary: forest,
        tertiary: oxblood,
        surface: parchment,
        error: const Color(0xFFBA1A1A),
      ),
      scaffoldBackgroundColor: parchment,
    );
    return base.copyWith(
      textTheme: GoogleFonts.manropeTextTheme(base.textTheme)
          .apply(bodyColor: ink, displayColor: ink, fontFamilyFallback: ethiopic),
      appBarTheme: const AppBarTheme(backgroundColor: appBar, foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: slip,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: label(size: 11),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 48),
          shape: const StadiumBorder(),
          textStyle: label(size: 12, color: Colors.white),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: slipHigh,
        selectedColor: ink,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: label(size: 11),
        secondaryLabelStyle: label(size: 11, color: parchment),
      ),
      dividerColor: Colors.transparent, // the "no-line" rule: tone, not strokes
      snackBarTheme: const SnackBarThemeData(backgroundColor: ink, behavior: SnackBarBehavior.floating),
    );
  }
}
