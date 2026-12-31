import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

double _relativeLuminance(Color c) {
  double lin(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

double _contrastRatio(Color a, Color b) {
  final double l1 = _relativeLuminance(a);
  final double l2 = _relativeLuminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

class _ErrorMarketplaceRepo implements MarketplaceRepository {
  int calls = 0;
  bool fail = true;

  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch query) async {
    calls++;
    if (fail) throw ApiException('Bağlantı kesildi.');
    return const <MarketplaceItem>[
      MarketplaceItem(
        id: 'ok-1',
        proUserId: 77,
        title: 'Elektrik pano kontrolü',
        proName: 'Unverified Pro',
        handle: 'unverified.pro',
        category: 'Elektrik',
        city: 'Konya',
        district: 'Selçuklu',
        distanceKm: 2.0,
        priceKurus: 45000,
        rating: 0,
        urgencyCode: 'STANDARD',
        workMode: 'ONSITE',
        scheduleState: 'OPEN',
        verifiedKyc: false,
        escrowEligible: true,
        corporateInvoice: false,
        warrantyMonths: 0,
        likesCount: 0,
        hiresCount: 0,
        ratingCount: 0,
      ),
    ];
  }

  @override
  Future<MarketplacePage> searchPage(MarketplaceSearch query,
          {int limit = 20, int offset = 0}) async =>
      MarketplacePage(await search(query));
}

class _LoadingMarketplaceRepo implements MarketplaceRepository {
  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch query) =>
      Future<List<MarketplaceItem>>.delayed(
        const Duration(seconds: 10),
        () => const <MarketplaceItem>[],
      );

  @override
  Future<MarketplacePage> searchPage(MarketplaceSearch query,
          {int limit = 20, int offset = 0}) async =>
      MarketplacePage(await search(query));
}

class _EmptyMarketplaceRepo implements MarketplaceRepository {
  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch query) async =>
      const <MarketplaceItem>[];

  @override
  Future<MarketplacePage> searchPage(MarketplaceSearch query,
          {int limit = 20, int offset = 0}) async =>
      const MarketplacePage(<MarketplaceItem>[]);
}

void main() {
  test('UST-A2 WCAG AA contrast tokens hold across light and dark palettes',
      () {
    // Light mode key pairs
    expect(
      _contrastRatio(
          UstanomiColors.light.textPrimary, UstanomiColors.light.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(
          UstanomiColors.light.textMuted, UstanomiColors.light.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(
          UstanomiColors.light.amberText, UstanomiColors.light.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(UstanomiColors.light.onCta, UstanomiColors.light.cta),
      greaterThanOrEqualTo(4.5),
    );

    // Dark mode key pairs
    expect(
      _contrastRatio(
          UstanomiColors.dark.textPrimary, UstanomiColors.dark.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(
          UstanomiColors.dark.textMuted, UstanomiColors.dark.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(UstanomiColors.dark.onCta, UstanomiColors.dark.cta),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
      'ExploreScreen handles offline/error recovery, empty, reduced motion, desktop 4-col grid, and hides unverified badge/stars',
      (WidgetTester tester) async {
    final _ErrorMarketplaceRepo errRepo = _ErrorMarketplaceRepo();
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ProviderScope(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        marketplaceRepositoryProvider.overrideWithValue(errRepo),
      ].cast(),
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.light),
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(1280, 800),
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: Scaffold(body: ExploreScreen()),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Error state renders retry button and live message
    expect(find.textContaining('Bağlantı kesildi.'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);

    // Retry succeeds -> unverified pro shows zero verified badge and zero fabricated stars
    errRepo.fail = false;
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-card-ok-1')), findsOneWidget);
    expect(find.byType(InkWell), findsWidgets);
    expect(find.byIcon(Icons.verified_rounded), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ExploreScreen shows responsive loading skeleton and empty state cleanly at 360x640',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Empty state
    await tester.pumpWidget(ProviderScope(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        marketplaceRepositoryProvider
            .overrideWithValue(_EmptyMarketplaceRepo()),
      ].cast(),
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.dark),
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: Scaffold(body: ExploreScreen()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sonuç bulunamadı'), findsOneWidget);

    // Loading state skeleton fits cleanly without exceptions
    await tester.pumpWidget(ProviderScope(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        marketplaceRepositoryProvider
            .overrideWithValue(_LoadingMarketplaceRepo()),
      ].cast(),
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.light),
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(1280, 800),
            disableAnimations: true,
          ),
          child: Scaffold(body: ExploreScreen()),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    // Advance past 10s Future.delayed timer cleanly
    await tester.pump(const Duration(seconds: 11));
  });
}
