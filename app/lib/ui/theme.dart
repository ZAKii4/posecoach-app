/// B3: "Studio Sportif", the app's design system.
/// Dark, high contrast (text at least 7:1 on the background), one accent colour for actions,
/// traffic-light colours reserved for feedback, tabular figures for every counter so digits do
/// not jump, and touch targets of at least 48 px.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

abstract final class Studio {
  static const background = Color(0xFF0B0F14);
  static const surface = Color(0xFF151B23);
  static const surfaceHigh = Color(0xFF1E2630);
  static const accent = Color(0xFF00E5A8); // actions
  static const text = Color(0xFFF2F5F8);
  static const muted = Color(0xFFA9B4C2);
  static const good = Color(0xFF00E676);
  static const warn = Color(0xFFFFC400);
  static const bad = Color(0xFFFF5252);
  static const info = Color(0xFF40C4FF);
  static const record = Color(0xFFFFD54F); // personal records, trophies

  /// Studio Pro tokens (presentation only, no business threshold here).
  static const surfaceDeep = Color(0xFF10151C);
  static const hudFill = Color(0xCC0B0F14);
  static const hairline = Color(0x14FFFFFF); // white at 8 %
  static const cardRadius = 22.0;
  static const space = (xs: 8.0, s: 12.0, m: 16.0, l: 24.0);
  static const motion = Duration(milliseconds: 600);

  static const tabular = [FontFeature.tabularFigures()];

  /// The iOS system font (SF Pro), named as Flutter's iOS typography names it. Text
  /// drawn by a CustomPainter or styled from scratch does not inherit the theme: it
  /// names this family so it matches the rest of the app.
  static const font = 'CupertinoSystemText';

  /// Big counter: tabular, heavy, tight.
  static const counter = TextStyle(
    fontSize: 96,
    height: 1,
    fontWeight: FontWeight.w800,
    color: text,
    fontFeatures: tabular,
  );

  static ThemeData theme() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: accent,
          onPrimary: Colors.black,
          surface: surface,
          onSurface: text,
          error: bad,
        );
    final base = ThemeData(colorScheme: scheme, brightness: Brightness.dark);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 56),
          textStyle: const TextStyle(
            fontFamily: font,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          foregroundColor: text,
          side: const BorderSide(color: muted),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}

/// Relative luminance contrast ratio (WCAG), used by the tests to keep text readable.
double contrastRatio(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final x = lum(a), y = lum(b);
  final hi = x > y ? x : y, lo = x > y ? y : x;
  return (hi + 0.05) / (lo + 0.05);
}
