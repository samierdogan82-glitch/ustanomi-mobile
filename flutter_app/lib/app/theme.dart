import 'package:material_ui/material_ui.dart';

/// Design tokens (`.agents/design-system/MASTER.md`).
abstract final class UstanomiTokens {
  static const Color bgPrimary = Color(0xFF0A0F1D);
  static const Color bgSurface = Color(0xFF111A2E);
  static const Color bgElevated = Color(0xFF1A2642);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textMuted = Color(0xFF94A3B8);

  /// Legacy blue. Not a brand accent any more: amber is the one action
  /// colour. Blue only means "verified" / "information" ([verified], [info]).
  static const Color accentPrimary = Color(0xFF2563EB);

  /// Verified badge (blue tick) and informational states.
  static const Color verified = Color(0xFF3B82F6);
  static const Color info = Color(0xFF60A5FA);
  static const Color accentSecondary = Color(0xFF10B981);
  static const Color accentCoral = Color(0xFFF43F5E);
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color borderSubtle = Color(0xFF1E2D4A);

  // Radii: soft, generous corners on cards; pills for actions.
  static const double radiusSm = 12;
  static const double radiusMd = 20;
  static const double radiusLg = 28;

  // 4-pt spacing scale.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space6 = 24;
  static const double space8 = 32;

  /// Signature warm gradient (amber -> coral) for primary moments.
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xFFFBBF24), Color(0xFFF97316), accentCoral],
  );

  /// Deep backdrop for hero screens.
  static const LinearGradient nightGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[Color(0xFF1B2440), bgPrimary],
  );

  static const TextStyle tabularMono = TextStyle(
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    fontWeight: FontWeight.w800,
    color: textPrimary,
  );
}

ThemeData buildUstanomiTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: UstanomiTokens.accentAmber,
    brightness: Brightness.dark,
  ).copyWith(
    surface: UstanomiTokens.bgSurface,
    // One action colour across the app: amber (dark text on it).
    primary: UstanomiTokens.accentAmber,
    onPrimary: UstanomiTokens.bgPrimary,
    secondary: UstanomiTokens.accentSecondary,
    tertiary: UstanomiTokens.accentAmber,
    error: UstanomiTokens.accentCoral,
    outlineVariant: UstanomiTokens.borderSubtle,
  );
  final ThemeData base = ThemeData(useMaterial3: true, colorScheme: scheme);
  const StadiumBorder pill = StadiumBorder();
  final OutlineInputBorder field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm + 4),
    borderSide: const BorderSide(color: UstanomiTokens.borderSubtle),
  );

  return base.copyWith(
    scaffoldBackgroundColor: UstanomiTokens.bgPrimary,
    // Bold, tight headlines like modern showcase apps; body stays readable.
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge
          ?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -1),
      headlineMedium: base.textTheme.headlineMedium
          ?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.8),
      headlineSmall: base.textTheme.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: base.textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: UstanomiTokens.bgPrimary,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: UstanomiTokens.textPrimary,
          letterSpacing: -0.3),
    ),
    // Selected tab: white label on an amber underline; others muted.
    tabBarTheme: const TabBarThemeData(
      labelColor: UstanomiTokens.textPrimary,
      unselectedLabelColor: UstanomiTokens.textMuted,
      indicatorColor: UstanomiTokens.accentAmber,
      dividerColor: UstanomiTokens.borderSubtle,
      labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      unselectedLabelStyle:
          TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: UstanomiTokens.accentAmber),
    // Opaque pages that slide in: no half-faded previous page on top. iOS and
    // macOS keep the default (Cupertino) transition and its swipe-back.
    pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        }),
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
        shape: pill,
        minimumSize: const Size(64, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        minimumSize: const Size(64, 48),
        foregroundColor: UstanomiTokens.textPrimary,
        side: const BorderSide(color: UstanomiTokens.borderSubtle, width: 1.5),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
          foregroundColor: UstanomiTokens.accentAmber,
          textStyle: const TextStyle(fontWeight: FontWeight.w700)),
    ),
    // Chips: a selected chip is solid amber with dark text (not a faint tint
    // on navy), unselected ones sit on the elevated surface with a thin edge.
    chipTheme: base.chipTheme.copyWith(
      shape: pill,
      side: const BorderSide(color: UstanomiTokens.borderSubtle),
      backgroundColor: UstanomiTokens.bgElevated,
      selectedColor: UstanomiTokens.accentAmber,
      secondarySelectedColor: UstanomiTokens.accentAmber,
      checkmarkColor: UstanomiTokens.bgPrimary,
      iconTheme: const IconThemeData(color: UstanomiTokens.textMuted, size: 16),
      labelStyle: WidgetStateTextStyle.resolveWith((Set<WidgetState> states) =>
          TextStyle(
              fontWeight: FontWeight.w700,
              color: states.contains(WidgetState.selected)
                  ? UstanomiTokens.bgPrimary
                  : UstanomiTokens.textPrimary)),
      secondaryLabelStyle: const TextStyle(
          fontWeight: FontWeight.w700, color: UstanomiTokens.bgPrimary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: UstanomiTokens.bgSurface,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
          borderSide:
              const BorderSide(color: UstanomiTokens.accentAmber, width: 1.6)),
    ),
    cardTheme: CardThemeData(
      color: UstanomiTokens.bgSurface,
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        side: const BorderSide(color: UstanomiTokens.borderSubtle),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: UstanomiTokens.bgSurface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(UstanomiTokens.radiusLg))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: UstanomiTokens.bgElevated,
      contentTextStyle: const TextStyle(color: UstanomiTokens.textPrimary),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: UstanomiTokens.bgSurface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg)),
    ),
  );
}
