import 'package:material_ui/material_ui.dart';

/// Design tokens: direction B, "Usta sıcaklığı" (`docs/TASARIM_YONU.md` §4).
/// These are the dark values; they also paint the media surfaces (feed,
/// stories, camera) in both themes.
abstract final class UstanomiTokens {
  static const Color bgPrimary = Color(0xFF15120E);
  static const Color bgSurface = Color(0xFF1F1B16);
  static const Color bgElevated = Color(0xFF2A251E);
  static const Color textPrimary = Color(0xFFF7F2EA);
  static const Color textMuted = Color(0xFFB3A898);

  /// Decorative divider only (about 1.3:1): never the edge of a control.
  static const Color borderSubtle = Color(0xFF3A3329);

  /// Edge of an interactive control (field, outlined button): 3:1 or more
  /// on every background.
  static const Color outline = Color(0xFF8A7E6D);

  /// Amber as text, icon, focus ring and Material's own primary, with
  /// [onPrimary] on top.
  static const Color primary = Color(0xFFF9B84A);
  static const Color onPrimary = Color(0xFF1F1A14);

  /// Amber as the fill of the main action, with [onCta] on top.
  static const Color cta = Color(0xFFF9A826);
  static const Color onCta = Color(0xFF1F1A14);
  static const Color success = Color(0xFF6FCF9F);
  static const Color warning = Color(0xFFF5C97A);
  static const Color danger = Color(0xFFFF9A8A);

  /// Verified badge and informational states.
  static const Color info = Color(0xFF8FBEF5);

  // Earlier names, kept until the screens move to the semantic ones above.
  static const Color accentAmber = cta;
  static const Color accentPrimary = info;
  static const Color verified = info;
  static const Color accentSecondary = success;
  static const Color accentCoral = danger;

  // Corners: small (thumbnails), medium (fields), large (cards, dialogs),
  // the top of a sheet. Buttons, chips and badges are pills.
  static const double radiusSm = 12;
  static const double radiusMd = 16;
  static const double radiusLg = 24;
  static const double radiusSheet = 28;

  // 4-pt spacing scale.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space8 = 32;
  static const double space12 = 48;

  // Warm shadows for the light theme. On dark, depth is a lighter surface
  // (bgPrimary → bgSurface → bgElevated) and cards carry no shadow.
  /// Under a card.
  static const List<BoxShadow> shadowCard = <BoxShadow>[
    BoxShadow(color: Color(0x0F1F1A14), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0F1F1A14), blurRadius: 12, offset: Offset(0, 4)),
  ];

  /// Under a floating button and the bottom bar.
  static const List<BoxShadow> shadowFloat = <BoxShadow>[
    BoxShadow(color: Color(0x1A1F1A14), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// Under a sheet or dialog.
  static const List<BoxShadow> shadowSheet = <BoxShadow>[
    BoxShadow(color: Color(0x241F1A14), blurRadius: 40, offset: Offset(0, 16)),
  ];

  /// Behind a sheet or dialog: 60% black on dark, 40% on light.
  static const Color scrimDark = Color(0x99000000);
  static const Color scrimLight = Color(0x66000000);

  /// Amber sheen for the few brand moments (the "+" button, the brand mark).
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[primary, cta, Color(0xFFD17306)],
  );

  /// Deep backdrop for hero screens.
  static const LinearGradient nightGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[bgElevated, bgPrimary],
  );

  /// No colour of its own: figures take the surrounding text colour, so
  /// they read on both themes.
  static const TextStyle tabularMono = TextStyle(
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    fontWeight: FontWeight.w700,
  );
}

/// The type scale: nine roles and the price figure. Sizes are sp; nothing
/// goes under 12 and nothing is heavier than w700. The brand typefaces are
/// not bundled yet (decision pending), so every role uses the system one.
abstract final class UstanomiType {
  /// One showcase line per screen at most (onboarding, earnings).
  static const TextStyle display = TextStyle(
      fontSize: 34,
      height: 40 / 34,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5);
  static const TextStyle headline = TextStyle(
      fontSize: 26,
      height: 32 / 26,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3);
  static const TextStyle titleL =
      TextStyle(fontSize: 20, height: 26 / 20, fontWeight: FontWeight.w600);
  static const TextStyle titleM =
      TextStyle(fontSize: 17, height: 24 / 17, fontWeight: FontWeight.w600);
  static const TextStyle bodyL =
      TextStyle(fontSize: 16, height: 24 / 16, fontWeight: FontWeight.w400);
  static const TextStyle bodyM =
      TextStyle(fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w400);
  static const TextStyle labelL =
      TextStyle(fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w600);
  static const TextStyle labelM =
      TextStyle(fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w600);
  static const TextStyle caption =
      TextStyle(fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w400);
  static const TextStyle price = TextStyle(
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w700,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );

  /// The roles on Material's slots; merged over the platform text theme,
  /// which keeps its typeface and takes its colour from the colour scheme.
  static const TextTheme textTheme = TextTheme(
    displayLarge: display,
    displayMedium: display,
    displaySmall: display,
    headlineLarge: display,
    headlineMedium: headline,
    headlineSmall: headline,
    titleLarge: titleL,
    titleMedium: titleM,
    titleSmall: labelL,
    bodyLarge: bodyL,
    bodyMedium: bodyM,
    bodySmall: caption,
    labelLarge: labelL,
    labelMedium: labelM,
    labelSmall: labelM,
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
    required this.outline,
    required this.primary,
    required this.onPrimary,
    required this.warning,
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

  /// Decorative divider; [outline] is the edge of an interactive control.
  final Color borderSubtle;
  final Color outline;

  /// Amber as text, icon and focus ring, and Material's own primary, with
  /// [onPrimary] on top. The main button is filled with [cta] instead.
  final Color primary;
  final Color onPrimary;
  final Color warning;

  /// Information and the verified badge ([info]).
  final Color accentPrimary;

  /// Success and trust ([success]).
  final Color accentSecondary;

  /// Errors and destructive actions ([danger]).
  final Color accentCoral;

  /// Amber as a fill ([cta]): the main button, a selected chip, badges.
  /// On light it reaches 3:1 on the background and the surface only, so it
  /// never sits on [bgElevated].
  final Color accentAmber;

  /// Amber as text or an icon on a background (same as [primary]).
  final Color amberText;

  /// Text and icons on an amber fill ([onCta]).
  final Color onAccent;

  Color get info => accentPrimary;
  Color get success => accentSecondary;
  Color get danger => accentCoral;
  Color get cta => accentAmber;
  Color get onCta => onAccent;

  static const UstanomiColors dark = UstanomiColors(
    bgPrimary: UstanomiTokens.bgPrimary,
    bgSurface: UstanomiTokens.bgSurface,
    bgElevated: UstanomiTokens.bgElevated,
    textPrimary: UstanomiTokens.textPrimary,
    textMuted: UstanomiTokens.textMuted,
    borderSubtle: UstanomiTokens.borderSubtle,
    outline: UstanomiTokens.outline,
    primary: UstanomiTokens.primary,
    onPrimary: UstanomiTokens.onPrimary,
    warning: UstanomiTokens.warning,
    accentPrimary: UstanomiTokens.info,
    accentSecondary: UstanomiTokens.success,
    accentCoral: UstanomiTokens.danger,
    accentAmber: UstanomiTokens.cta,
    amberText: UstanomiTokens.primary,
    onAccent: UstanomiTokens.onCta,
  );

  static const UstanomiColors light = UstanomiColors(
    bgPrimary: Color(0xFFFAF7F2),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFF1ECE3),
    textPrimary: Color(0xFF1F1A14),
    textMuted: Color(0xFF655C51),
    borderSubtle: Color(0xFFE2D9CB),
    outline: Color(0xFF8F8372),
    primary: Color(0xFF9A4A06),
    onPrimary: Color(0xFFFFFFFF),
    warning: Color(0xFF7A4A00),
    accentPrimary: Color(0xFF1D4E89),
    accentSecondary: Color(0xFF2F6B4F),
    accentCoral: Color(0xFFB42318),
    accentAmber: Color(0xFFD17306),
    amberText: Color(0xFF9A4A06),
    onAccent: UstanomiTokens.onCta,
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
      outline: mix(outline, other.outline),
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      warning: mix(warning, other.warning),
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
    seedColor: UstanomiTokens.primary,
    brightness: brightness,
  ).copyWith(
    surface: c.bgSurface,
    onSurface: c.textPrimary,
    onSurfaceVariant: c.textMuted,
    primary: c.primary,
    onPrimary: c.onPrimary,
    secondary: c.accentSecondary,
    // The tonal (secondary) button: elevated surface, text colour.
    secondaryContainer: c.bgElevated,
    onSecondaryContainer: c.textPrimary,
    tertiary: c.accentAmber,
    error: c.accentCoral,
    outline: c.outline,
    outlineVariant: c.borderSubtle,
  );
  final ThemeData base = ThemeData(useMaterial3: true, colorScheme: scheme);
  const StadiumBorder pill = StadiumBorder();
  // Fields are a filled, edgeless shape; focus draws the amber ring.
  final OutlineInputBorder field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
    borderSide: BorderSide.none,
  );

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[c],
    scaffoldBackgroundColor: c.bgPrimary,
    textTheme: base.textTheme.merge(UstanomiType.textTheme),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bgPrimary,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: UstanomiType.titleL.copyWith(color: c.textPrimary),
    ),
    // Selected tab: strong label on an amber underline; others muted.
    tabBarTheme: TabBarThemeData(
      labelColor: c.textPrimary,
      unselectedLabelColor: c.textMuted,
      indicatorColor: c.amberText,
      dividerColor: c.borderSubtle,
      labelStyle: UstanomiType.labelL,
      unselectedLabelStyle:
          UstanomiType.labelL.copyWith(fontWeight: FontWeight.w500),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.amberText),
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
        backgroundColor: c.cta,
        foregroundColor: c.onCta,
        shape: pill,
        minimumSize: const Size(64, 52),
        textStyle: UstanomiType.labelL,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        minimumSize: const Size(64, 52),
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.outline),
        textStyle: UstanomiType.labelL,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.amberText,
        shape: pill,
        textStyle: UstanomiType.labelL,
      ),
    ),
    // Chips are pills: a selected chip is amber with dark text, unselected
    // ones sit on the elevated surface with a thin edge.
    chipTheme: base.chipTheme.copyWith(
      shape: pill,
      side: BorderSide(color: c.borderSubtle),
      backgroundColor: c.bgElevated,
      selectedColor: c.cta,
      secondarySelectedColor: c.cta,
      checkmarkColor: c.onCta,
      iconTheme: IconThemeData(color: c.textMuted, size: 16),
      labelStyle: WidgetStateTextStyle.resolveWith(
        (Set<WidgetState> states) => UstanomiType.labelM.copyWith(
          color:
              states.contains(WidgetState.selected) ? c.onCta : c.textPrimary,
        ),
      ),
      secondaryLabelStyle: UstanomiType.labelM.copyWith(color: c.onCta),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.bgElevated,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: BorderSide(color: c.amberText, width: 2),
      ),
    ),
    cardTheme: CardThemeData(
      color: c.bgSurface,
      margin: EdgeInsets.zero,
      // Edgeless; a soft warm shadow on light, none on dark.
      elevation: brightness == Brightness.light ? 1 : 0,
      shadowColor: const Color(0x331F1A14),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UstanomiTokens.radiusSheet),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.bgElevated,
      contentTextStyle: UstanomiType.bodyM.copyWith(color: c.textPrimary),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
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
