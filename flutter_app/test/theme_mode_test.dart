import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/theme_mode.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/onboarding/onboarding.dart';

/// WCAG 2.x contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) =>
        v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4) as double;
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final double la = lum(a), lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

ProviderContainer _container(SessionStore store, {bool available = true}) {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(store),
    lightThemeAvailableProvider.overrideWithValue(available),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('the dark theme keeps the existing colours', () {
    final ThemeData t = buildUstanomiTheme();
    expect(t.brightness, Brightness.dark);
    expect(t.scaffoldBackgroundColor, UstanomiTokens.bgPrimary);
    expect(t.appBarTheme.backgroundColor, UstanomiTokens.bgPrimary);
    expect(t.cardTheme.color, UstanomiTokens.bgSurface);
    expect(t.colorScheme.error, UstanomiTokens.accentCoral);
    expect(t.extension<UstanomiColors>(), same(UstanomiColors.dark));
    final ButtonStyle filled = t.filledButtonTheme.style!;
    expect(filled.backgroundColor!.resolve(<WidgetState>{}),
        UstanomiTokens.accentAmber);
    expect(filled.foregroundColor!.resolve(<WidgetState>{}),
        UstanomiTokens.bgPrimary);
    expect(t.textButtonTheme.style!.foregroundColor!.resolve(<WidgetState>{}),
        UstanomiTokens.accentAmber);
  });

  test('the light theme is built from the light colours', () {
    final ThemeData t = buildUstanomiTheme(brightness: Brightness.light);
    expect(t.brightness, Brightness.light);
    expect(t.scaffoldBackgroundColor, UstanomiColors.light.bgPrimary);
    expect(t.extension<UstanomiColors>(), same(UstanomiColors.light));
    expect(t.textButtonTheme.style!.foregroundColor!.resolve(<WidgetState>{}),
        UstanomiColors.light.amberText);
  });

  test('text colours are readable on their backgrounds in both themes', () {
    for (final UstanomiColors c in <UstanomiColors>[
      UstanomiColors.dark,
      UstanomiColors.light
    ]) {
      for (final Color bg in <Color>[c.bgPrimary, c.bgSurface, c.bgElevated]) {
        expect(_contrast(c.textPrimary, bg), greaterThanOrEqualTo(7));
        expect(_contrast(c.textMuted, bg), greaterThanOrEqualTo(4.5));
        expect(_contrast(c.amberText, bg), greaterThanOrEqualTo(4.5));
      }
      expect(_contrast(c.onAccent, c.accentAmber), greaterThanOrEqualTo(4.5));
    }
    // Status colours used as text on every light background.
    const UstanomiColors l = UstanomiColors.light;
    for (final Color fg in <Color>[
      l.accentPrimary,
      l.accentSecondary,
      l.accentCoral
    ]) {
      expect(_contrast(fg, l.bgPrimary), greaterThanOrEqualTo(4.5));
      expect(_contrast(fg, l.bgSurface), greaterThanOrEqualTo(4.5));
      expect(_contrast(fg, l.bgElevated), greaterThanOrEqualTo(4.5));
    }
  });

  test('lerp ends at the other palette', () {
    final UstanomiColors end =
        UstanomiColors.dark.lerp(UstanomiColors.light, 1);
    expect(end.bgPrimary, UstanomiColors.light.bgPrimary);
    expect(end.textMuted, UstanomiColors.light.textMuted);
    expect(UstanomiColors.dark.lerp(null, 0.5), same(UstanomiColors.dark));
  });

  test('switched off: always dark, nothing is stored', () async {
    final MemorySessionStore store = MemorySessionStore();
    await store.write(kThemeModeKey, 'light');
    final ProviderContainer c = _container(store, available: false);
    await c.read(themeModeProvider.notifier).load();
    expect(c.read(themeModeProvider), ThemeMode.dark);
    await c.read(themeModeProvider.notifier).set(ThemeMode.system);
    expect(c.read(themeModeProvider), ThemeMode.dark);
    expect(await store.read(kThemeModeKey), 'light');
  });

  test('switched on: the choice is saved and restored', () async {
    final MemorySessionStore store = MemorySessionStore();
    ProviderContainer c = _container(store);
    await c.read(themeModeProvider.notifier).load();
    expect(c.read(themeModeProvider), ThemeMode.dark); // nothing chosen yet
    await c.read(themeModeProvider.notifier).set(ThemeMode.light);
    expect(await store.read(kThemeModeKey), 'light');

    c = _container(store);
    await c.read(themeModeProvider.notifier).load();
    expect(c.read(themeModeProvider), ThemeMode.light);

    await store.write(kThemeModeKey, 'neon');
    c = _container(store);
    await c.read(themeModeProvider.notifier).load();
    expect(c.read(themeModeProvider), ThemeMode.dark);
  });

  testWidgets('tile: hidden while switched off', (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [lightThemeAvailableProvider.overrideWithValue(false)],
        child: const MaterialApp(home: Scaffold(body: ThemeModeTile()))));
    expect(find.text('Görünüm'), findsNothing);
  });

  testWidgets('tile: offered by default', (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore())
    ], child: const MaterialApp(home: Scaffold(body: ThemeModeTile()))));
    expect(find.text('Görünüm'), findsOneWidget);
    expect(find.text('Koyu'), findsOneWidget); // nothing chosen yet
  });

  testWidgets('DarkSurface keeps media screens dark inside a light app',
      (WidgetTester tester) async {
    late UstanomiColors outside;
    late UstanomiColors inside;
    await tester.pumpWidget(MaterialApp(
      theme: buildUstanomiTheme(brightness: Brightness.light),
      home: Builder(builder: (BuildContext context) {
        outside = context.colors;
        return DarkSurface(
          child: Builder(builder: (BuildContext context) {
            inside = context.colors;
            return const SizedBox();
          }),
        );
      }),
    ));
    expect(outside, same(UstanomiColors.light));
    expect(inside, same(UstanomiColors.dark));
  });

  testWidgets('tile: picking "Açık" changes and saves the mode',
      (WidgetTester tester) async {
    final MemorySessionStore store = MemorySessionStore();
    final ProviderContainer c = _container(store);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: ThemeModeTile()))));
    expect(find.text('Koyu'), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-mode-tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-mode-light')));
    await tester.pumpAndSettle();
    expect(c.read(themeModeProvider), ThemeMode.light);
    expect(find.text('Açık'), findsOneWidget);
    expect(await store.read(kThemeModeKey), 'light');
  });

  testWidgets('real app: a saved light choice is applied at startup',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final MemorySessionStore store = MemorySessionStore();
    await store.write(kThemeModeKey, 'light');
    await store.write(kOnboardingSeenKey, '1');
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        lightThemeAvailableProvider.overrideWithValue(true),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final BuildContext ctx = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(ctx).brightness, Brightness.light);
    expect(ctx.colors, same(UstanomiColors.light));
  });

  testWidgets('real app: dark by default', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        onboardingEnabledProvider.overrideWithValue(false),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final BuildContext ctx = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(ctx).brightness, Brightness.dark);
    expect(ctx.colors, same(UstanomiColors.dark));
  });
}
