/// Snapp Driver (cab.snapp.driver) look-and-feel for the DriverOS app.
///
/// Brand tokens are taken from the real driver APK's
/// ``res/values`` colors: ``green_dark_2`` (#FF22A958) is the
/// ``colorPrimary``, ``blue_dodger_dark_2`` (#FF5F60F7) the
/// ``colorSecondary``, ``colorSurface`` is white and body ink is the
/// ``black_dark_3`` family (#FF1A1C23).
library;

import 'package:flutter/material.dart';

/// Snapp Driver brand palette (from the real cab.snapp.driver APK).
abstract final class SnappColors {
  /// ``green_dark_2`` — the app's ``colorPrimary``.
  static const green = Color(0xFF22A958);

  /// ``green_light_1`` — bright accent green.
  static const greenLight = Color(0xFF00DD7F);

  /// ``green_dark_1`` — deep accent green.
  static const greenDeep = Color(0xFF00B661);

  /// ``off_green`` — soft surface tint.
  static const greenSoft = Color(0xFFE9F6EE);

  /// ``blue_dodger_dark_2`` — the app's ``colorSecondary`` (links,
  /// selected tab ink, action accents).
  static const indigo = Color(0xFF5F60F7);

  /// ``black_dark_3`` — primary text ink.
  static const ink = Color(0xFF1A1C23);

  /// Secondary text.
  static const inkSoft = Color(0xFF6B7280);

  /// Hairline dividers and card borders.
  static const line = Color(0xFFE8EAEE);

  /// Screen background.
  static const canvas = Color(0xFFFAFAFB);

  /// White surfaces.
  static const surface = Color(0xFFFFFFFF);

  /// Notification badge / negative state (like the unread badge dot).
  static const badge = Color(0xFFEF4D48);
}

/// Builds the app's Material 3 theme with the Snapp Driver palette.
abstract final class SnappDriverTheme {
  static ThemeData build() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SnappColors.green,
      primary: SnappColors.green,
      secondary: SnappColors.indigo,
      surface: SnappColors.surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: SnappColors.canvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: SnappColors.surface,
        foregroundColor: SnappColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      splashFactory: InkRipple.splashFactory,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: SnappColors.ink,
          letterSpacing: -0.3,
        ),
        titleLarge: TextStyle(
          fontSize: 17,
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
      cardTheme: CardThemeData(
        color: SnappColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: SnappColors.line),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: SnappColors.surface,
        indicatorColor: Colors.transparent,
        height: 72,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? SnappColors.indigo : SnappColors.inkSoft,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? SnappColors.indigo : SnappColors.inkSoft,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SnappColors.indigo,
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
