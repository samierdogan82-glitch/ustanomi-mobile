import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/floating_nav.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

const List<FloatingNavItem> _navItems = <FloatingNavItem>[
  FloatingNavItem(
      icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Akış'),
  FloatingNavItem(
      icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
  FloatingNavItem(
      icon: Icons.assignment_outlined,
      selectedIcon: Icons.assignment,
      label: 'Talepler'),
  FloatingNavItem(
      icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Profil'),
];

void main() {
  test('UST-DESIGN-LOCK-001: locked palette tokens match reference theme.dart',
      () {
    expect(UstanomiTokens.bgPrimary, const Color(0xFF15120E));
    expect(UstanomiTokens.bgSurface, const Color(0xFF1F1B16));
    expect(UstanomiTokens.bgElevated, const Color(0xFF2A251E));
    expect(UstanomiTokens.primary, const Color(0xFFF9B84A));
    expect(UstanomiTokens.cta, const Color(0xFFF9A826));
    expect(UstanomiTokens.textPrimary, const Color(0xFFF7F2EA));
    expect(UstanomiTokens.textMuted, const Color(0xFFB3A898));

    expect(UstanomiColors.dark.bgPrimary, const Color(0xFF15120E));
    expect(UstanomiColors.dark.primary, const Color(0xFFF9B84A));
    expect(UstanomiColors.light.bgPrimary, const Color(0xFFFAF7F2));
    expect(UstanomiColors.light.primary, const Color(0xFF9A5B04));
    expect(UstanomiColors.light.cta, const Color(0xFFF6B21C));
  });

  group('UST-DESIGN-LOCK-001: FloatingNavBar responsive & theme regression',
      () {
    for (final double width in <double>[320, 360, 390, 430]) {
      for (final Brightness brightness in Brightness.values) {
        for (final double scale in <double>[1.0, 1.3]) {
          testWidgets(
              '$width px ${brightness.name} ${scale}x renders without overflow',
              (WidgetTester tester) async {
            tester.view.physicalSize = Size(width, 844);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(MaterialApp(
              theme: buildUstanomiTheme(brightness: brightness),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  bottomNavigationBar: FloatingNavBar(
                    items: _navItems,
                    selectedIndex: 0,
                    onSelect: (_) {},
                    onAction: () {},
                  ),
                ),
              ),
            ));
            await tester.pump();
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('UST-DESIGN-LOCK-001: ProProfileScreen full width/theme/scale matrix',
      () {
    for (final double width in <double>[320, 360, 390, 430]) {
      for (final Brightness brightness in Brightness.values) {
        for (final double scale in <double>[1.0, 1.3]) {
          testWidgets('ProProfileScreen $width px ${brightness.name} ${scale}x',
              (WidgetTester tester) async {
            tester.view.physicalSize = Size(width, 844);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(ProviderScope(
              overrides: [
                sessionStoreProvider.overrideWithValue(MemorySessionStore()),
                authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
                socialRepositoryProvider
                    .overrideWithValue(DemoSocialRepository()),
              ],
              child: MaterialApp(
                theme: buildUstanomiTheme(brightness: brightness),
                home: MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 844),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: const ProProfileScreen(handle: 'mehmet.elektrik'),
                ),
              ),
            ));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('UST-DESIGN-LOCK-001: ExploreScreen & FeedVideoPage matrix', () {
    for (final double width in <double>[320, 360, 390, 430]) {
      for (final Brightness brightness in Brightness.values) {
        testWidgets(
            'ExploreScreen $width px ${brightness.name} (1.3x text scale)',
            (WidgetTester tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(MemorySessionStore()),
              authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
              storiesRepositoryProvider
                  .overrideWithValue(DemoStoriesRepository()),
              marketplaceRepositoryProvider
                  .overrideWithValue(const DemoMarketplaceRepository()),
            ],
            child: MaterialApp(
              theme: buildUstanomiTheme(brightness: brightness),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 844),
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: const Scaffold(body: ExploreScreen()),
              ),
            ),
          ));
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pump();
          expect(tester.takeException(), isNull);
        });

        testWidgets(
            'FeedVideoPage $width px ${brightness.name} (1.3x text scale)',
            (WidgetTester tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(ProviderScope(
            overrides: [
              socialRepositoryProvider
                  .overrideWithValue(DemoSocialRepository()),
            ],
            child: MaterialApp(
              theme: buildUstanomiTheme(brightness: brightness),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 844),
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: Scaffold(
                  body: FeedVideoPage(
                    video: demoFeed.first,
                    controller: null,
                    muted: false,
                    onTogglePlay: () {},
                    onToggleMute: () {},
                  ),
                ),
              ),
            ),
          ));
          await tester.pump();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
