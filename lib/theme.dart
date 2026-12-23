import 'package:flutter/material.dart';

/// Colours from the logo. Amber is only a fill: as text on a light background
/// it is too faint to read.
const _green = Color(0xFF176B5B);
const _amber = Color(0xFFF5B55B);

final _light = ColorScheme.fromSeed(
  seedColor: _green,
  primary: _green,
  onPrimary: Colors.white,
  primaryContainer: const Color(0xFFD3EAE2),
  onPrimaryContainer: const Color(0xFF06382E),
  tertiaryContainer: _amber,
  onTertiaryContainer: const Color(0xFF3A2400),
  surface: const Color(0xFFF4F8F6),
  surfaceContainerLowest: Colors.white,
  outlineVariant: const Color(0xFFD5E0DB),
);

final _dark = ColorScheme.fromSeed(
  seedColor: _green,
  brightness: Brightness.dark,
  primary: const Color(0xFF8AD5C0),
  onPrimary: const Color(0xFF00382D),
  primaryContainer: const Color(0xFF1B4D41),
  onPrimaryContainer: const Color(0xFFC5EFE2),
  tertiaryContainer: _amber,
  onTertiaryContainer: const Color(0xFF3A2400),
  surface: const Color(0xFF0F1513),
  // Cards and bars use this role, and must stand out from the surface.
  surfaceContainerLowest: const Color(0xFF1A2320),
  outlineVariant: const Color(0xFF33403B),
);

ThemeData tradeTheme(Brightness brightness) {
  final colors = brightness == Brightness.light ? _light : _dark;
  final base = ThemeData(colorScheme: colors);
  final text = base.textTheme;
  final buttonShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const buttonSize = Size(64, 52);

  return base.copyWith(
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
      titleLarge: text.titleLarge
          ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      titleTextStyle: text.titleLarge?.copyWith(
        // base.textTheme carries no sizes, and AppBar uses this style as is.
        fontSize: 22,
        color: colors.onSurface,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLowest,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(minimumSize: buttonSize, shape: buttonShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(minimumSize: buttonSize, shape: buttonShape),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: buttonSize, shape: buttonShape),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      indicatorColor: colors.primaryContainer,
    ),
  );
}
