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

  /// No colour of its own: figures take the surrounding text colour, so
  /// they read on both themes.
  static const TextStyle tabularMono = TextStyle(
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    fontWeight: FontWeight.w800,
  );
}

/// Colours that change with the theme. Screens read them with
/// `context.colors`; [UstanomiTokens] keeps the dark values for the parts
/// that stay dark in both themes (video feed, stories, camera).
@immutable
class UstanomiColors extends ThemeExtension<UstanomiColors> {
  const UstanomiColors({
    required this.bgPrimary,
    required this.bgSurface,
    required this.bgElevated,
    required this.textPrimary,
    required this.textMuted,
    required this.borderSubtle,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.accentCoral,
    required this.accentAmber,
    required this.amberText,
    required this.onAccent,
  });

  final Color bgPrimary;
  final Color bgSurface;
  final Color bgElevated;
  final Color textPrimary;
  final Color textMuted;
  final Color borderSubtle;
  final Color accentPrimary;
  final Color accentSecondary;
  final Color accentCoral;

  /// Amber as a fill (buttons, badges, the brand mark).
  final Color accentAmber;

  /// Amber as text or an icon on a background (darker on light surfaces).
  final Color amberText;

  /// Text and icons on an amber fill.
  final Color onAccent;

  static const UstanomiColors dark = UstanomiColors(
    bgPrimary: UstanomiTokens.bgPrimary,
    bgSurface: UstanomiTokens.bgSurface,
    bgElevated: UstanomiTokens.bgElevated,
    textPrimary: UstanomiTokens.textPrimary,
    textMuted: UstanomiTokens.textMuted,
    borderSubtle: UstanomiTokens.borderSubtle,
    accentPrimary: UstanomiTokens.accentPrimary,
    accentSecondary: UstanomiTokens.accentSecondary,
    accentCoral: UstanomiTokens.accentCoral,
    accentAmber: UstanomiTokens.accentAmber,
    amberText: UstanomiTokens.accentAmber,
    onAccent: UstanomiTokens.bgPrimary,
  );

  static const UstanomiColors light = UstanomiColors(
    bgPrimary: Color(0xFFF8FAFC),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFEEF2F7),
    textPrimary: Color(0xFF0A0F1D),
    textMuted: Color(0xFF55627A),
    borderSubtle: Color(0xFFD8DFEA),
    accentPrimary: Color(0xFF2563EB),
    accentSecondary: Color(0xFF047857),
    accentCoral: Color(0xFFD11A43),
    accentAmber: UstanomiTokens.accentAmber,
    amberText: Color(0xFFA84D07),
    onAccent: UstanomiTokens.bgPrimary,
  );

  @override
  UstanomiColors copyWith() => this;

  @override
  UstanomiColors lerp(UstanomiColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return UstanomiColors(
      bgPrimary: mix(bgPrimary, other.bgPrimary),
      bgSurface: mix(bgSurface, other.bgSurface),
      bgElevated: mix(bgElevated, other.bgElevated),
      textPrimary: mix(textPrimary, other.textPrimary),
      textMuted: mix(textMuted, other.textMuted),
      borderSubtle: mix(borderSubtle, other.borderSubtle),
      accentPrimary: mix(accentPrimary, other.accentPrimary),
      accentSecondary: mix(accentSecondary, other.accentSecondary),
      accentCoral: mix(accentCoral, other.accentCoral),
      accentAmber: mix(accentAmber, other.accentAmber),
      amberText: mix(amberText, other.amberText),
      onAccent: mix(onAccent, other.onAccent),
    );
  }
}

final ThemeData _darkSurfaceTheme = buildUstanomiTheme();

/// Keeps what is below it dark in both themes: the full-screen video player,
/// stories, the camera and the upload flow sit on black media, where light
/// surfaces would glare. `context.colors` below it is the dark palette.
class DarkSurface extends StatelessWidget {
  const DarkSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Theme(data: _darkSurfaceTheme, child: child);
}

extension UstanomiColorsContext on BuildContext {
  /// The current theme's colours (dark when a test pumps no app theme).
  UstanomiColors get colors =>
      Theme.of(this).extension<UstanomiColors>() ?? UstanomiColors.dark;
}

/// The app theme. Dark is the default look; [Brightness.light] builds the
/// same components from [UstanomiColors.light].
ThemeData buildUstanomiTheme({Brightness brightness = Brightness.dark}) {
  final UstanomiColors c = brightness == Brightness.light
      ? UstanomiColors.light
      : UstanomiColors.dark;
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: c.accentAmber,
    brightness: brightness,
  ).copyWith(
    surface: c.bgSurface,
    // One action colour across the app: amber (dark text on it).
    primary: c.accentAmber,
    onPrimary: c.onAccent,
    secondary: c.accentSecondary,
    tertiary: c.accentAmber,
    error: c.accentCoral,
    outlineVariant: c.borderSubtle,
  );
  final ThemeData base = ThemeData(useMaterial3: true, colorScheme: scheme);
  const StadiumBorder pill = StadiumBorder();
  final OutlineInputBorder field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm + 4),
    borderSide: BorderSide(color: c.borderSubtle),
  );

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[c],
    scaffoldBackgroundColor: c.bgPrimary,
    // Bold, tight headlines like modern showcase apps; body stays readable.
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w900,
        letterSpacing: -1,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w900,
        letterSpacing: -0.8,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bgPrimary,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: c.textPrimary,
        letterSpacing: -0.3,
      ),
    ),
    // Selected tab: strong label on an amber underline; others muted.
    tabBarTheme: TabBarThemeData(
      labelColor: c.textPrimary,
      unselectedLabelColor: c.textMuted,
      indicatorColor: c.accentAmber,
      dividerColor: c.borderSubtle,
      labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      unselectedLabelStyle: const TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accentAmber),
    // Opaque pages that slide in: no half-faded previous page on top. iOS and
    // macOS keep the default (Cupertino) transition and its swipe-back.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.bgPrimary,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
      height: 56,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accentAmber,
        foregroundColor: c.onAccent,
        shape: pill,
        minimumSize: const Size(64, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        minimumSize: const Size(64, 48),
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.borderSubtle, width: 1.5),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.amberText,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    // Chips: a selected chip is solid amber with dark text (not a faint tint
    // on navy), unselected ones sit on the elevated surface with a thin edge.
    chipTheme: base.chipTheme.copyWith(
      shape: pill,
      side: BorderSide(color: c.borderSubtle),
      backgroundColor: c.bgElevated,
      selectedColor: c.accentAmber,
      secondarySelectedColor: c.accentAmber,
      checkmarkColor: c.onAccent,
      iconTheme: IconThemeData(color: c.textMuted, size: 16),
      labelStyle: WidgetStateTextStyle.resolveWith(
        (Set<WidgetState> states) => TextStyle(
          fontWeight: FontWeight.w700,
          color: states.contains(WidgetState.selected)
              ? c.onAccent
              : c.textPrimary,
        ),
      ),
      secondaryLabelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        color: c.onAccent,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.bgSurface,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: BorderSide(color: c.accentAmber, width: 1.6),
      ),
    ),
    cardTheme: CardThemeData(
      color: c.bgSurface,
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        side: BorderSide(color: c.borderSubtle),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UstanomiTokens.radiusLg),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.bgElevated,
      contentTextStyle: TextStyle(color: c.textPrimary),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg),
      ),
    ),
  );
}
