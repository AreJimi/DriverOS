/// Snapp superapp preview — brand tokens and theme.
///
/// Colours are taken from the real Snapp 308 app resources
/// (``res/values/colors.xml`` of ``cab.snapp.passenger``): the green
/// family around ``#22A958`` (``colorPrimary``), ``#00B661`` and
/// ``#00DD7F`` for accents, ``#E9F6EE`` (``off_green``) for soft
/// fills, and ``#122B1C`` (``greenDarkest``) for dark surfaces.
library;

import 'package:flutter/material.dart';

/// Snapp brand palette used across the preview screens.
abstract final class SnappColors {
  /// ``green_dark_2`` — the app's ``colorPrimary``.
  static const green = Color(0xFF22A958);

  /// ``green_light_1`` — bright accent green.
  static const greenLight = Color(0xFF00DD7F);

  /// ``green_dark_1`` — deep accent green.
  static const greenDeep = Color(0xFF00B661);

  /// ``green_status_bar``.
  static const greenStatus = Color(0xFF2AC37C);

  /// ``off_green`` — soft surface tint.
  static const greenSoft = Color(0xFFE9F6EE);

  /// ``greenDarkest`` — dark brand surface.
  static const greenDarkest = Color(0xFF122B1C);

  /// Neutral ink used for text (the green-gray family in the APK).
  static const ink = Color(0xFF252A3C);

  /// Secondary text.
  static const inkSoft = Color(0xFF6B7280);

  /// Hairline dividers and card borders.
  static const line = Color(0xFFE8EAEE);

  /// Screen background.
  static const canvas = Color(0xFFF6F8F7);

  /// White surfaces.
  static const surface = Color(0xFFFFFFFF);

  // Venture accent tints used by the service grid, mirroring the
  // colourful venture icons of the real superapp.
  static const coral = Color(0xFFFF6B57);
  static const violet = Color(0xFF7C5CFF);
  static const sky = Color(0xFF3FA9F5);
  static const amber = Color(0xFFF5A623);
  static const teal = Color(0xFF23B5A8);
  static const plum = Color(0xFFB07CFF);
}

/// Builds the app's Material 3 theme with the Snapp palette.
abstract final class SnappTheme {
  static ThemeData build() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SnappColors.green,
      primary: SnappColors.green,
      surface: SnappColors.surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: SnappColors.canvas,
      splashFactory: InkRipple.splashFactory,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: SnappColors.ink,
          letterSpacing: -0.4,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: SnappColors.ink,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: SnappColors.ink,
        ),
        bodyMedium: TextStyle(fontSize: 13, color: SnappColors.inkSoft),
        bodySmall: TextStyle(fontSize: 11, color: SnappColors.inkSoft),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: SnappColors.surface,
        indicatorColor: SnappColors.greenSoft,
        height: 72,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? SnappColors.green : SnappColors.inkSoft,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? SnappColors.green : SnappColors.inkSoft,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SnappColors.green,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: SnappColors.ink,
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      ),
      dividerTheme: const DividerThemeData(
        color: SnappColors.line,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
