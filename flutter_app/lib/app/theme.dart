import 'package:material_ui/material_ui.dart';

/// Design tokens (`.agents/design-system/MASTER.md`).
abstract final class UstanomiTokens {
  static const Color bgPrimary = Color(0xFF0A0F1D);
  static const Color bgSurface = Color(0xFF111A2E);
  static const Color bgElevated = Color(0xFF1A2642);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color accentPrimary = Color(0xFF2563EB);
  static const Color accentSecondary = Color(0xFF10B981);
  static const Color accentCoral = Color(0xFFF43F5E);
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color borderSubtle = Color(0xFF1E2D4A);

  static const TextStyle tabularMono = TextStyle(
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    fontWeight: FontWeight.w800,
    color: textPrimary,
  );
}

ThemeData buildUstanomiTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: UstanomiTokens.accentPrimary,
    brightness: Brightness.dark,
  ).copyWith(
    surface: UstanomiTokens.bgSurface,
    primary: UstanomiTokens.accentPrimary,
    secondary: UstanomiTokens.accentSecondary,
    tertiary: UstanomiTokens.accentAmber,
    error: UstanomiTokens.accentCoral,
    outlineVariant: UstanomiTokens.borderSubtle,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: UstanomiTokens.bgPrimary,
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: UstanomiTokens.bgPrimary,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
      height: 56,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: UstanomiTokens.accentAmber,
        foregroundColor: UstanomiTokens.bgPrimary,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    cardTheme: const CardThemeData(
      color: UstanomiTokens.bgSurface,
      margin: EdgeInsets.zero,
    ),
  );
}
