import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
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
      'sortBy': 'PRICE',
      'currency': 'TRY',
    });
    expect(s.copyWith(cluster: null).cluster, isNull, reason: 'explicit null');
    expect(s.copyWith(onlyOpen: false).cluster, 'HOME_TECH');
  });

  test('server row maps to MarketplaceItem with exact kuruş', () {
    final MarketplaceItem m = marketplaceItemFromJson(_row);
    expect(m.id, '17');
    expect(m.handle, 'mehmet.elektrik', reason: '@ stripped for /pro/:handle');
    expect(m.category, 'Ev Teknik');
    expect(m.priceKurus, 150050);
    expect(m.scheduleState, 'DUTY_24_7');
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
  });

  test('demo repository honours cluster chip and sort', () async {
    const DemoMarketplaceRepository repo = DemoMarketplaceRepository();
    final List<MarketplaceItem> tech =
        await repo.search(const MarketplaceSearch(cluster: 'HOME_TECH'));
    expect(tech.map((MarketplaceItem m) => m.category).toSet(),
        <String>{'Elektrik', 'Tesisat'});
    final List<MarketplaceItem> cheap =
        await repo.search(const MarketplaceSearch(sort: MarketplaceSort.price));
    expect(cheap.first.priceKurus, 60000);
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
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('Salon boya badana'), findsOneWidget);

    await tester.enterText(find.byType(SearchBar), 'boya');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget,
        reason: 'still debouncing');
    await tester.pump(kExploreDebounce);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Salon boya badana'), findsOneWidget);
    expect(find.text('Sigorta panosu yenileme'), findsNothing);

    await tester.tap(find.text('Ev Teknik'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Sonuç bulunamadı'), findsOneWidget);
  });
}
