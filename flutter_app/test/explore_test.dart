import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

/// Answers every request with [body] and records the last request.
class _CannedAdapter implements HttpClientAdapter {
  _CannedAdapter(this.body);
  final Object body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
      RequestOptions options, Stream<Uint8List>? _, Future<void>? __) async {
    last = options;
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

const Map<String, Object?> _row = <String, Object?>{
  'id': 17,
  'proUserId': 3,
  'proHandle': '@mehmet.elektrik',
  'clusterCode': 'HOME_TECH',
  'skillTitle': 'Pano yenileme',
  'description': 'Sigorta panosu',
  'city': 'İstanbul',
  'district': 'Kadıköy',
  'availabilityMode': 'ON_DUTY_24_7',
  'responseTimeMinutes': 45,
  'isKycVerified': true,
  'priceTl': '1500.50',
  'displayPrice': '1.500,50 ₺',
  'likesCount': 12,
  'workRequestsCount': 4,
  'trendingScore': 99,
};

void main() {
  test('MarketplaceSearch.toQuery sends only the set filters', () {
    expect(const MarketplaceSearch().toQuery(),
        <String, Object?>{'sortBy': 'TRENDING', 'currency': 'TRY'});
    const MarketplaceSearch s = MarketplaceSearch(
      query: ' pano ',
      cluster: 'HOME_TECH',
      city: 'İzmir',
      onlyOpen: true,
      onlyKyc: true,
      maxPriceKurus: 250000,
      sort: MarketplaceSort.price,
    );
    expect(s.toQuery(), <String, Object?>{
      'q': 'pano',
      'cluster': 'HOME_TECH',
      'city': 'İzmir',
      'onlyOpen': '1',
      'onlyKyc': '1',
      'maxPriceTl': 2500,
      'sortBy': 'PRICE_ASC',
      'currency': 'TRY',
    });
    expect(s.copyWith(cluster: null).cluster, isNull, reason: 'explicit null');
    expect(s.copyWith(onlyOpen: false).cluster, 'HOME_TECH');
  });

  test('every sort sends its server code', () {
    const Map<MarketplaceSort, String> codes = <MarketplaceSort, String>{
      MarketplaceSort.trending: 'TRENDING',
      MarketplaceSort.price: 'PRICE_ASC',
      MarketplaceSort.fastest: 'FASTEST_ETA',
      MarketplaceSort.rating: 'RATING_DESC',
      MarketplaceSort.priceDesc: 'PRICE_DESC',
      MarketplaceSort.mostHired: 'MOST_HIRED',
      MarketplaceSort.mostLiked: 'MOST_LIKED',
      MarketplaceSort.newest: 'NEWEST',
    };
    expect(codes.keys.toSet(), MarketplaceSort.values.toSet(),
        reason: 'every enum value is covered');
    for (final MapEntry<MarketplaceSort, String> e in codes.entries) {
      expect(MarketplaceSearch(sort: e.key).toQuery()['sortBy'], e.value);
    }
    expect(MarketplaceSort.rating.label, 'En yüksek puan');
    expect(const MarketplaceSearch(sort: MarketplaceSort.rating).hasFilters,
        isFalse,
        reason: 'sort is not a filter');
  });

  test('minRating is sent only when set and counts as a filter', () {
    expect(
        const MarketplaceSearch().toQuery().containsKey('minRating'), isFalse);
    const MarketplaceSearch s = MarketplaceSearch(minRating: 4.5);
    expect(s.toQuery()['minRating'], 4.5);
    expect(s.hasFilters, isTrue);
    expect(s.toCriteria().minRating, 4.5);
    expect(s.copyWith(minRating: null).minRating, isNull);
    expect(s.copyWith(onlyOpen: true).minRating, 4.5, reason: 'kept');
    expect(s, const MarketplaceSearch(minRating: 4.5));
    expect(s, isNot(const MarketplaceSearch(minRating: 4.0)));
  });

  test('toCriteria maps every sort onto the domain engine', () {
    String crit(MarketplaceSort s) =>
        MarketplaceSearch(sort: s).toCriteria().sortBy;
    expect(crit(MarketplaceSort.trending), 'TRENDING');
    expect(crit(MarketplaceSort.price), 'PRICE_ASC');
    expect(crit(MarketplaceSort.fastest), 'DISTANCE_ASC');
    expect(crit(MarketplaceSort.rating), 'RATING_DESC');
    // The engine has no created_at / hires / price-desc order: the demo
    // repository re-sorts those itself.
    expect(crit(MarketplaceSort.newest), 'TRENDING');
    expect(crit(MarketplaceSort.mostHired), 'TRENDING');
    expect(crit(MarketplaceSort.mostLiked), 'TRENDING');
    expect(crit(MarketplaceSort.priceDesc), 'TRENDING');
  });

  test('rating fields parse camelCase and snake_case', () {
    final MarketplaceItem camel = marketplaceItemFromJson(<String, Object?>{
      ..._row,
      'ratingAvg': '4.75',
      'ratingCount': 12,
    });
    expect(camel.ratingAvg, 4.75);
    expect(camel.ratingCount, 12);
    final MarketplaceItem snake = marketplaceItemFromJson(<String, Object?>{
      ..._row,
      'rating_avg': 3.5,
      'rating_count': '7',
    });
    expect(snake.ratingAvg, 3.5);
    expect(snake.ratingCount, 7);
    final MarketplaceItem none = marketplaceItemFromJson(_row);
    expect(none.ratingAvg, 0);
    expect(none.ratingCount, 0);
  });

  test('server row maps to MarketplaceItem with exact kuruş', () {
    final MarketplaceItem m = marketplaceItemFromJson(_row);
    expect(m.id, '17');
    expect(m.handle, 'mehmet.elektrik', reason: '@ stripped for /pro/:handle');
    expect(m.category, 'Ev', reason: 'no profession title → cluster label');
    expect(
        marketplaceItemFromJson(<String, Object?>{
          ..._row,
          'professionTitle': 'Elektrik',
        }).category,
        'Elektrik');
    expect(m.priceKurus, 150050);
    expect(m.scheduleState, 'DUTY_24_7');
    // AUTO profiles: the server's isOpenNow (hours applied) decides.
    MarketplaceItem auto(Object? open) =>
        marketplaceItemFromJson(<String, Object?>{
          ..._row,
          'availabilityMode': 'AUTO',
          'isOpenNow': open
        });
    expect(auto(true).scheduleState, 'OPEN_NOW');
    expect(auto(false).scheduleState, 'CLOSED');
    expect(auto(null).scheduleState, 'CLOSED', reason: 'legacy row');
    expect(m.workMode, 'ONSITE', reason: 'no workMode in the row');
    expect(m.warrantyMonths, 0);
    final MarketplaceItem remote = marketplaceItemFromJson(<String, Object?>{
      ..._row,
      'workMode': 'REMOTE',
      'warrantyMonths': '12',
    });
    expect(remote.workMode, 'REMOTE');
    expect(remote.warrantyMonths, 12);
    expect(
        marketplaceItemFromJson(<String, Object?>{..._row, 'workMode': 'MAGIC'})
            .workMode,
        'ONSITE',
        reason: 'unknown mode falls back');
    expect(m.verifiedKyc, isTrue);
    expect(m.likesCount, 12);
    expect(m.hiresCount, 4);
  });

  test('ApiMarketplaceRepository calls search_marketplace.php', () async {
    final _CannedAdapter adapter = _CannedAdapter(<String, Object?>{
      'status': 'ok',
      'currency': 'TRY',
      'count': 1,
      'results': <Object?>[_row],
    });
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = adapter;
    final ApiMarketplaceRepository repo =
        ApiMarketplaceRepository(ApiClient(dio));
    final List<MarketplaceItem> r = await repo
        .search(const MarketplaceSearch(query: 'pano', onlyKyc: true));
    expect(r.single.title, 'Pano yenileme');
    expect(adapter.last!.path, kSearchMarketplacePath);
    expect(adapter.last!.queryParameters['q'], 'pano');
    expect(adapter.last!.queryParameters['onlyKyc'], '1');
    expect(adapter.last!.queryParameters['sortBy'], 'TRENDING');
    expect(adapter.last!.queryParameters.containsKey('minRating'), isFalse);

    await repo.search(
        const MarketplaceSearch(sort: MarketplaceSort.rating, minRating: 4.5));
    expect(adapter.last!.queryParameters['sortBy'], 'RATING_DESC');
    expect(adapter.last!.queryParameters['minRating'], 4.5);
    for (final MarketplaceSort s in MarketplaceSort.values) {
      await repo.search(MarketplaceSearch(sort: s));
      expect(adapter.last!.queryParameters['sortBy'], s.code);
    }
  });

  test('demo repository sorts by rating and honours minRating', () async {
    const DemoMarketplaceRepository repo = DemoMarketplaceRepository();
    final List<MarketplaceItem> best = await repo
        .search(const MarketplaceSearch(sort: MarketplaceSort.rating));
    expect(best.first.ratingAvg, 5.0);
    expect(best.map((MarketplaceItem m) => m.ratingAvg).toList(),
        <double>[5.0, 4.9, 4.9, 4.8, 4.8, 4.7, 4.6, 4.6, 4.5, 4.4, 4.3]);

    final List<MarketplaceItem> four =
        await repo.search(const MarketplaceSearch(minRating: 4.0));
    expect(four.length, demoMarketplace.length, reason: 'all demo pros >= 4');
    final List<MarketplaceItem> fourHalf =
        await repo.search(const MarketplaceSearch(minRating: 4.5));
    expect(fourHalf.map((MarketplaceItem m) => m.handle),
        isNot(contains('ayse.boya')));
    expect(fourHalf.every((MarketplaceItem m) => m.ratingAvg >= 4.5), isTrue);

    final List<MarketplaceItem> fastest = await repo
        .search(const MarketplaceSearch(sort: MarketplaceSort.fastest));
    expect(fastest.first.distanceKm, 0.5);
  });

  test('demo repository honours cluster chip and sort', () async {
    const DemoMarketplaceRepository repo = DemoMarketplaceRepository();
    final List<MarketplaceItem> tech =
        await repo.search(const MarketplaceSearch(cluster: 'HOME_TECH'));
    expect(tech.map((MarketplaceItem m) => m.category).toSet(), <String>{
      'Elektrik',
      'Tesisat',
      'Tadilat & Dekorasyon',
      'Özel Mobilya & İç Mimari',
      'Klima & İklimlendirme'
    });
    final List<MarketplaceItem> events =
        await repo.search(const MarketplaceSearch(cluster: 'EVENTS_MEDIA'));
    expect(events.map((MarketplaceItem m) => m.category),
        <String>['Fotoğraf & Video']);
    final List<MarketplaceItem> cheap =
        await repo.search(const MarketplaceSearch(sort: MarketplaceSort.price));
    expect(cheap.first.priceKurus, 35000);
    final List<MarketplaceItem> open =
        await repo.search(const MarketplaceSearch(onlyOpen: true));
    expect(
        open.any((MarketplaceItem m) => m.scheduleState == 'CLOSED'), isFalse);
  });

  testWidgets('typing searches after the debounce; chips filter',
      (WidgetTester tester) async {
    // Tall viewport so the whole demo grid is laid out (lazy sliver).
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    // Explore opens on the results; the category browser is the second tab.
    expect(find.text('Ne lazım?'), findsNothing);
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('Salon boyası ve alçı tamiri'), findsOneWidget);
    await tester.tap(find.byKey(const Key('explore-tab-categories')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Ne lazım?'), findsOneWidget);
    expect(find.text('Sigorta panosu yenileme'), findsNothing);
    await tester.tap(find.byKey(const Key('explore-tab-pros')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);

    await tester.enterText(find.byType(SearchBar), 'boya');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget,
        reason: 'still debouncing');
    await tester.pump(kExploreDebounce);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Salon boyası ve alçı tamiri'), findsOneWidget);
    expect(find.text('Sigorta panosu yenileme'), findsNothing);

    await tester.tap(find.text('Etkinlik'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Sonuç bulunamadı'), findsOneWidget);
    expect(find.byKey(const Key('explore-empty-request')), findsOneWidget,
        reason: 'the empty state offers to open a request');
  });

  testWidgets('opens on the results: "Uzmanlar" first, one full-width row each',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
    expect(container.read(exploreTabProvider), ExploreTab.pros);
    expect(find.byKey(const Key('explore-result-header')), findsOneWidget);
    expect(
        tester.getTopLeft(find.byKey(const Key('explore-tab-pros'))).dx,
        lessThan(tester
            .getTopLeft(find.byKey(const Key('explore-tab-categories')))
            .dx),
        reason: '"Uzmanlar" is the first tab');

    // A phone screen shows whole rows, not a three-column grid of tiles.
    final Finder rows = find.byWidgetPredicate((Widget w) {
      final Key? k = w.key;
      return k is ValueKey<String> && k.value.startsWith('explore-row-');
    });
    expect(rows, findsWidgets);
    expect(tester.getSize(rows.first).width, 390);
    expect(tester.takeException(), isNull, reason: 'no overflow at 390 px');

    // The smallest phones: the row narrows, nothing overflows.
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    expect(tester.getSize(rows.first).width, 320);
    // Only verified pros show the quote button; demo has mixed items.
    expect(tester.takeException(), isNull, reason: 'no overflow at 320 px');
  });

  test('server row keeps the pro id; a missing or zero id is no target', () {
    expect(
        marketplaceItemFromJson(<String, Object?>{'id': 7, 'proUserId': 42})
            .proUserId,
        42);
    expect(
        marketplaceItemFromJson(<String, Object?>{'id': 8}).proUserId, isNull);
    expect(
        marketplaceItemFromJson(<String, Object?>{'id': 9, 'proUserId': 0})
            .proUserId,
        isNull);
  });

  test('a listing is "own" by pro id, else by handle', () {
    final MarketplaceItem byId = marketplaceItemFromJson(
        <String, Object?>{'id': 7, 'proUserId': 42, 'proHandle': '@ali'});
    final MarketplaceItem byHandle = marketplaceItemFromJson(
        <String, Object?>{'id': 8, 'proHandle': '@ali'});
    const AuthUser ali =
        AuthUser(id: 42, displayName: 'Ali', role: 'MASTER', handle: '@ali');
    const AuthUser other =
        AuthUser(id: 5, displayName: 'Veli', role: 'CUSTOMER', handle: '@ali');
    expect(isOwnListing(byId, null), isFalse);
    expect(isOwnListing(byId, ali), isTrue);
    expect(isOwnListing(byId, other), isFalse,
        reason: 'the id decides when the server sent one');
    expect(isOwnListing(byHandle, ali), isTrue);
  });

  testWidgets('"Teklif al" on a row: guests sign in, members ask that pro',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final MarketplaceItem item = marketplaceItemFromJson(<String, Object?>{
      'id': 7,
      'proUserId': 42,
      'proHandle': '@ali.tesisat',
      'skillTitle': 'Su kaçağı tespiti',
      'professionTitle': 'Tesisat',
      'city': 'İzmir',
      'priceTl': '1500',
      'isKycVerified': true,
    });
    final GoRouter router = GoRouter(routes: <RouteBase>[
      GoRoute(
          path: '/', builder: (_, __) => const Scaffold(body: ExploreScreen())),
      GoRoute(
          path: '/login',
          builder: (_, GoRouterState s) => Text('LOGIN ${s.extra}')),
      GoRoute(
          path: '/requests/new',
          builder: (_, GoRouterState s) =>
              Text('FORM ${Uri.decodeFull(s.uri.query)}')),
    ]);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      marketplaceRepositoryProvider.overrideWithValue(
          DemoMarketplaceRepository(<MarketplaceItem>[item])),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    final Finder quote = find.byKey(const Key('explore-quote-7'));
    expect(quote, findsOneWidget);
    expect(tester.getSize(quote).height, greaterThanOrEqualTo(48),
        reason: 'touch target');
    expect(tester.takeException(), isNull, reason: 'no overflow at 390 px');

    // Guest: sign in first, the request title travels along.
    await tester.tap(quote);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('LOGIN'), findsOneWidget);
    expect(find.textContaining('Su kaçağı tespiti'), findsOneWidget);
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Signed-in customer: the form opens addressed to that pro and post.
    final AuthController auth = c.read(authControllerProvider.notifier);
    await tester.runAsync(() async {
      await auth.requestCode(rawPhone: '5321234567');
      await auth.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pump();
    await tester.tap(quote);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final String form =
        tester.widget<Text>(find.textContaining('FORM')).data ?? '';
    expect(form, contains('proUserId=42'));
    expect(form, contains('postId=7'));
    expect(form, contains('handle=ali.tesisat'));
  });

  testWidgets('a cover that cannot be loaded leaves a placeholder, not a hole',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The cover URL fails (tests have no network), as it does on a phone that
    // is offline. No rating and no badge, so the placeholder's icon is the
    // only icon in the row.
    final MarketplaceItem item = marketplaceItemFromJson(<String, Object?>{
      'id': 9,
      'proHandle': '@deneme',
      'skillTitle': 'Kapağı yüklenmeyen ilan',
      'professionTitle': 'Bilinmeyen Meslek',
      'posterUrl': 'https://example.invalid/kapak.jpg',
      'priceTl': '100',
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        marketplaceRepositoryProvider.overrideWithValue(
            DemoMarketplaceRepository(<MarketplaceItem>[item])),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Kapağı yüklenmeyen ilan'), findsOneWidget);
    final Finder row = find.byKey(const Key('explore-row-9'));
    expect(
        find.descendant(of: row, matching: find.byType(Icon)), findsOneWidget,
        reason: 'the placeholder stays under a cover that failed');
  });

  testWidgets('typing in the search box jumps to the pros tab',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(SearchBar), 'klima');
    await tester.pump(kExploreDebounce);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
    expect(container.read(exploreTabProvider), ExploreTab.pros);
    expect(find.text('Klima montajı ve gaz dolumu'), findsOneWidget);
    expect(find.text('1 uzman · Tüm Türkiye'), findsOneWidget);
  });

  testWidgets('sort popup offers the rating option and applies it',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.tap(find.byKey(const Key('explore-tab-pros')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    await tester.tap(find.text('Trend'));
    await tester.pumpAndSettle();
    expect(find.text('En yüksek puan'), findsOneWidget);
    expect(find.text('En hızlı'), findsOneWidget);
    expect(find.text('En yeni'), findsOneWidget);
    expect(find.text('En çok iş alan'), findsOneWidget);
    await tester.tap(find.text('En yüksek puan'));
    await tester.pumpAndSettle();

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
    expect(container.read(exploreSearchProvider).sort, MarketplaceSort.rating);
    expect(find.text('En yüksek puan'), findsOneWidget,
        reason: 'sort chip shows the active sort');
  });

  testWidgets('filter sheet "En az puan" chips set minRating and hide tiles',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
      ],
      child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.tap(find.byKey(const Key('explore-tab-pros')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Salon boyası ve alçı tamiri'), findsOneWidget);
    // Tiles show the star only for rated pros (every demo pro is rated).
    expect(find.byIcon(Icons.star_rounded), findsAtLeastNWidgets(9));
    expect(find.text('4,4'), findsOneWidget);

    await tester.tap(find.text('Filtre'));
    await tester.pumpAndSettle();
    expect(find.text('En az puan'), findsOneWidget);
    expect(find.text('4+'), findsOneWidget);
    expect(find.text('4,5+'), findsOneWidget);
    await tester.tap(find.text('4,5+'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('filter-apply')));
    await tester.pumpAndSettle();

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
    expect(container.read(exploreSearchProvider).minRating, 4.5);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Salon boyası ve alçı tamiri'), findsNothing,
        reason: '4,4 < 4,5');
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('Filtre (1)'), findsOneWidget);
    expect(find.text('4,5+ puan'), findsOneWidget,
        reason: 'active filter chip, removable');

    // Re-opening shows the chip selected; tapping it again clears the filter.
    await tester.tap(find.text('Filtre (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4,5+'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('filter-apply')));
    await tester.pumpAndSettle();
    expect(container.read(exploreSearchProvider).minRating, isNull);
  });
}
