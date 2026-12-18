import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/areas.dart';
import 'package:ustanomi_flutter/core/professions.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/explore/area_picker.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

Future<ProviderContainer> _pumpExplore(WidgetTester tester) async {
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
  return ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
}

/// Lets the demo repository answer (120 ms) and the grid settle.
Future<void> _results(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

/// Explore opens on "Uzmanlar"; the taxonomy browser is the second tab.
Future<void> _openCategories(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('explore-tab-categories')));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

void main() {
  group('areas', () {
    test('81 provinces, each in exactly one region', () {
      expect(kTurkeyCities.length, 81);
      expect(kTurkeyCities.toSet().length, 81, reason: 'no duplicates');
      final List<String> fromRegions = <String>[
        for (final TurkeyRegion r in kTurkeyRegions) ...r.cities,
      ];
      expect(fromRegions.length, 81);
      expect(fromRegions.toSet(), kTurkeyCities.toSet());
      expect(kTurkeyRegions.length, 7);
      expect(kPopularCities.every(kTurkeyCities.contains), isTrue);
      expect(kTurkeyCities.take(10), kPopularCities, reason: 'popular first');
      expect(regionOfCity('Kocaeli')?.code, 'MARMARA');
      expect(regionOfCity('Gaziantep')?.label, 'Güneydoğu Anadolu');
      expect(regionOfCity('Atlantis'), isNull);
    });

    test('districts of the popular cities are the official lists', () {
      const Map<String, int> counts = <String, int>{
        'İstanbul': 39,
        'Ankara': 25,
        'İzmir': 30,
        'Bursa': 17,
        'Antalya': 19,
        'Kocaeli': 12,
        'Konya': 31,
        'Adana': 15,
        'Gaziantep': 9,
        'Kayseri': 16,
      };
      expect(kDistrictsByCity.keys.toSet(), counts.keys.toSet());
      for (final MapEntry<String, int> e in counts.entries) {
        final List<String> d = districtsOf(e.key);
        expect(d.length, e.value, reason: e.key);
        expect(d.toSet().length, e.value, reason: '${e.key} duplicates');
        expect(isKnownCity(e.key), isTrue);
      }
      expect(districtsOf('Yozgat'), isEmpty, reason: 'not listed yet');
      expect(districtsOf(null), isEmpty);
      expect(districtsOf('İstanbul'), contains('Kadıköy'));
    });

    test('city search is Turkish-aware', () {
      expect(trLower('İZMİR'), 'izmir');
      expect(trLower('ISPARTA'), 'ısparta');
      expect(searchCities('izm').first, 'İzmir');
      expect(searchCities('ISPARTA'), <String>['Isparta']);
      expect(searchCities('kara'),
          containsAll(<String>['Karabük', 'Karaman', 'Ankara']));
      expect(searchCities('kara').first, 'Karabük',
          reason: 'prefix matches before substring matches');
      expect(searchCities(''), kTurkeyCities);
      expect(searchCities('xyz'), isEmpty);
    });

    test('Area labels', () {
      expect(const Area.all().label, 'Tüm Türkiye');
      expect(const Area.all().isAll, isTrue);
      expect(const Area(city: 'İzmir').label, 'İzmir');
      expect(const Area(city: 'İstanbul', district: 'Kadıköy').label,
          'İstanbul · Kadıköy');
      expect(const Area(city: 'İstanbul', district: 'Kadıköy').shortLabel,
          'Kadıköy');
      expect(const Area(city: 'İzmir'), const Area(city: 'İzmir'));
      expect(const Area(city: 'İzmir'), isNot(const Area(city: 'Bursa')));
    });
  });

  group('professions taxonomy', () {
    test('every profession has at least four distinct services', () {
      expect(kProfessionServices.keys.toSet(), kAllProfessions.toSet(),
          reason: 'services for every profession, none for unknown ones');
      for (final String p in kAllProfessions) {
        final List<String> s = servicesOf(p);
        expect(s.length, greaterThanOrEqualTo(4), reason: p);
        expect(s.toSet().length, s.length, reason: '$p duplicates');
      }
      expect(servicesOf('Falcılık'), isEmpty);
      expect(servicesOf(null), isEmpty);
    });

    test('popular services point at real professions and services', () {
      for (final (String, String) ps in kPopularServices) {
        expect(kAllProfessions, contains(ps.$1));
        expect(servicesOf(ps.$1), contains(ps.$2), reason: ps.$2);
      }
      expect(kPopularServices.map((e) => e.$2).toSet().length,
          kPopularServices.length);
    });

    test('clusters carry a distinct icon and hue; legacy codes resolve', () {
      expect(kProfessionClusters.map((c) => c.hue).toSet().length,
          kProfessionClusters.length);
      expect(kProfessionClusters.map((c) => c.icon).toSet().length,
          kProfessionClusters.length);
      expect(kProfessionClusters.every((c) => c.tagline.isNotEmpty), isTrue);
      expect(clusterByCode('RENOVATION')?.code, 'HOME_TECH');
      expect(clusterByCode('NOPE'), isNull);
      expect(professionsOfCluster('EVENTS_MEDIA'), contains('Müzik & DJ'));
      expect(professionsOfCluster(null), isEmpty);
      expect(clusterOfProfession('Nakliyat'), 'AUTO_LOGISTICS');
    });
  });

  group('MarketplaceSearch taxonomy + area', () {
    test('profession implies its cluster; a cluster change drops strangers',
        () {
      final MarketplaceSearch s =
          const MarketplaceSearch().withProfession('Tesisat');
      expect(s.cluster, 'HOME_TECH');
      expect(s.profession, 'Tesisat');
      final MarketplaceSearch withService = s.withService('Su kaçağı tespiti');
      expect(withService.service, 'Su kaçağı tespiti');
      expect(withService.withCluster('HOME_TECH').service, 'Su kaçağı tespiti',
          reason: 'same cluster keeps profession and service');
      final MarketplaceSearch moved = withService.withCluster('DIGITAL_AI');
      expect(moved.profession, isNull);
      expect(moved.service, isNull);
      expect(withService.withProfession('Elektrik').service, isNull,
          reason: 'service belongs to the old profession');
      expect(withService.withProfession(null).cluster, 'HOME_TECH',
          reason: '"Tümü" keeps the cluster');
      expect(withService.activeFilterCount, 1,
          reason: 'taxonomy counts once however deep');
    });

    test('toQuery sends taxonomy, area, price range and response time', () {
      const MarketplaceSearch s = MarketplaceSearch(
        cluster: 'HOME_TECH',
        profession: 'Tesisat',
        service: 'Tıkanıklık açma',
        city: 'İstanbul',
        district: 'Kadıköy',
        onlyDuty: true,
        minPriceKurus: 50000,
        maxPriceKurus: 200000,
        maxResponseMinutes: 60,
        sort: MarketplaceSort.newest,
      );
      expect(s.toQuery(), <String, Object?>{
        'cluster': 'HOME_TECH',
        'profession': 'Tesisat',
        'service': 'Tıkanıklık açma',
        'city': 'İstanbul',
        'district': 'Kadıköy',
        'onlyDuty': '1',
        'minPriceTl': 500,
        'maxPriceTl': 2000,
        'maxResponseMinutes': 60,
        'sortBy': 'NEWEST',
        'currency': 'TRY',
      });
      expect(s.activeFilterCount, 5,
          reason: 'taxonomy, area, duty, price, response');
      expect(
          const MarketplaceSearch(district: 'Kadıköy')
              .toQuery()
              .containsKey('district'),
          isFalse,
          reason: 'a district without its city is not sent');
      expect(s.toCriteria().category, 'Tesisat');
      expect(s.toCriteria().minPriceKurus, 50000);
    });

    test('withArea and clearFilters keep the typed text and the area', () {
      const MarketplaceSearch s =
          MarketplaceSearch(query: 'pano', onlyKyc: true, minRating: 4);
      final MarketplaceSearch inArea =
          s.withArea(const Area(city: 'İstanbul', district: 'Kadıköy'));
      expect(inArea.area, const Area(city: 'İstanbul', district: 'Kadıköy'));
      expect(inArea.withArea(const Area.all()).city, isNull);
      expect(inArea.withArea(const Area(city: 'Bursa')).district, isNull);
    });

    test('collections apply on top of query and area only', () {
      final ExploreCollection urgent =
          kExploreCollections.singleWhere((c) => c.code == 'URGENT');
      final MarketplaceSearch r = urgent.apply(const MarketplaceSearch(
          query: 'tesisat', city: 'İzmir', minRating: 4.5));
      expect(r.onlyDuty, isTrue);
      expect(r.sort, MarketplaceSort.fastest);
      expect(r.query, 'tesisat');
      expect(r.city, 'İzmir');
      expect(r.minRating, 4.5, reason: 'apply itself keeps what it is given');
      expect(kExploreCollections.map((c) => c.code).toSet().length,
          kExploreCollections.length);
    });
  });

  group('demo repository', () {
    const DemoMarketplaceRepository repo = DemoMarketplaceRepository();

    test('district, profession and service narrow the pool', () async {
      final List<MarketplaceItem> kadikoy = await repo.search(
          const MarketplaceSearch(city: 'İstanbul', district: 'Kadıköy'));
      expect(kadikoy.map((m) => m.id), <String>['m1']);
      final List<MarketplaceItem> istanbul =
          await repo.search(const MarketplaceSearch(city: 'İstanbul'));
      expect(istanbul.length, 2);
      final List<MarketplaceItem> tesisat = await repo
          .search(const MarketplaceSearch().withProfession('Tesisat'));
      expect(tesisat.map((m) => m.id), <String>['m3']);
      final List<MarketplaceItem> klima = await repo.search(
          const MarketplaceSearch()
              .withProfession('Klima & İklimlendirme')
              .withService('Klima montajı'));
      expect(klima.map((m) => m.id), <String>['m8']);
      final List<MarketplaceItem> none = await repo.search(
          const MarketplaceSearch()
              .withProfession('Klima & İklimlendirme')
              .withService('Şofben'));
      expect(none, isEmpty);
    });

    test('7/24 duty, response time and the newer sorts', () async {
      final List<MarketplaceItem> duty =
          await repo.search(const MarketplaceSearch(onlyDuty: true));
      expect(duty.every((m) => m.scheduleState == 'DUTY_24_7'), isTrue);
      expect(duty.length, 3);
      final List<MarketplaceItem> fast =
          await repo.search(const MarketplaceSearch(maxResponseMinutes: 10));
      expect(fast.map((m) => m.id).toSet(), <String>{'m7', 'm9'});
      final List<MarketplaceItem> newest = await repo
          .search(const MarketplaceSearch(sort: MarketplaceSort.newest));
      expect(newest.first.id, 'm10');
      expect(newest.last.id, 'm1');
      final List<MarketplaceItem> hired = await repo
          .search(const MarketplaceSearch(sort: MarketplaceSort.mostHired));
      expect(hired.first.id, 'm4');
      final List<MarketplaceItem> dear = await repo
          .search(const MarketplaceSearch(sort: MarketplaceSort.priceDesc));
      expect(dear.first.id, 'm9');
      final List<MarketplaceItem> band = await repo.search(
          const MarketplaceSearch(minPriceKurus: 50000, maxPriceKurus: 200000));
      expect(band.every((m) => m.priceKurus >= 50000 && m.priceKurus <= 200000),
          isTrue);
      expect(band, isNotEmpty);
    });
  });

  group('Explore screen', () {
    testWidgets('category card → profession chips → service chips → results',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      expect(c.read(exploreTabProvider), ExploreTab.pros,
          reason: 'results first');
      await _openCategories(tester);
      expect(find.byKey(const Key('cluster-card-HOME_TECH')), findsOneWidget);
      expect(find.byKey(const Key('cluster-bubble-HOME_TECH')), findsOneWidget,
          reason: 'story-style tray on top');
      expect(find.text('Ne lazım?'), findsOneWidget);
      expect(find.text('Alanlar'), findsOneWidget);
      expect(find.text('Şehrinde ara'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cluster-card-HOME_TECH')));
      await _results(tester);
      expect(c.read(exploreTabProvider), ExploreTab.pros);
      expect(c.read(exploreSearchProvider).cluster, 'HOME_TECH');
      expect(find.byKey(const Key('explore-professions')), findsOneWidget);
      expect(find.byKey(const Key('explore-services')), findsNothing);

      await tester.dragUntilVisible(
        find.byKey(const Key('profession-chip-Tesisat')),
        find.byKey(const Key('explore-professions')),
        const Offset(-150, 0),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('profession-chip-Tesisat')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).profession, 'Tesisat');
      expect(find.byKey(const Key('explore-services')), findsOneWidget);
      expect(find.text('Kırmadan su kaçağı tespiti'), findsOneWidget);
      expect(find.text('Sigorta panosu yenileme'), findsNothing);

      await tester.tap(find.byKey(const Key('service-chip-Su kaçağı tespiti')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).service, 'Su kaçağı tespiti');
      expect(find.text('1 uzman · Tüm Türkiye'), findsOneWidget);

      // The active-filter chip removes the whole taxonomy step by step.
      expect(find.text('Filtre (1)'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('profession-chip-Tesisat')),
        find.byKey(const Key('explore-professions')),
        const Offset(-150, 0),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('profession-chip-Tesisat')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).profession, isNull,
          reason: 'tapping the active profession clears it');
      expect(c.read(exploreSearchProvider).cluster, 'HOME_TECH');
    });

    testWidgets('popular service chip jumps straight to matching pros',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      await _openCategories(tester);
      await tester
          .ensureVisible(find.byKey(const Key('popular-Klima montajı')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('popular-Klima montajı')));
      await _results(tester);
      final MarketplaceSearch s = c.read(exploreSearchProvider);
      expect(s.profession, 'Klima & İklimlendirme');
      expect(s.service, 'Klima montajı');
      expect(s.cluster, 'HOME_TECH');
      expect(find.text('Klima montajı ve gaz dolumu'), findsOneWidget);
    });

    testWidgets('area pill: city + district narrow results, clear widens',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      expect(find.text('Tüm Türkiye'), findsOneWidget);
      await tester.tap(find.byKey(const Key('explore-area')));
      await tester.pumpAndSettle();
      expect(find.byType(AreaPickerSheet), findsOneWidget);
      await tester.tap(find.byKey(const Key('area-popular-İstanbul')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('area-district-Kadıköy')), findsOneWidget);
      await tester.tap(find.byKey(const Key('area-district-Kadıköy')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('area-apply')));
      await tester.pumpAndSettle();
      expect(c.read(exploreSearchProvider).area,
          const Area(city: 'İstanbul', district: 'Kadıköy'));
      // On "Uzmanlar" the same label is also a removable filter chip.
      expect(
          find.descendant(
              of: find.byKey(const Key('explore-area')),
              matching: find.text('İstanbul · Kadıköy')),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('explore-tab-pros')));
      await _results(tester);
      expect(find.text('1 uzman · İstanbul · Kadıköy'), findsOneWidget);
      expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
      expect(find.text('Salon boyası ve alçı tamiri'), findsNothing);

      await tester.tap(find.byKey(const Key('explore-area-clear')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).area.isAll, isTrue);
      expect(find.text('Salon boyası ve alçı tamiri'), findsOneWidget);
    });

    testWidgets('area picker search finds a city with Turkish letters',
        (WidgetTester tester) async {
      await _pumpExplore(tester);
      await tester.tap(find.byKey(const Key('explore-area')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('area-search')), 'izm');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('area-city-İzmir')), findsOneWidget);
      await tester.tap(find.byKey(const Key('area-city-İzmir')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('area-district-Bornova')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('area-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Bu adla bir şehir yok.'), findsOneWidget);
    });

    testWidgets('quick collection applies its preset and shows removable chips',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tab-quick')));
      await tester.pump();
      expect(find.byKey(const Key('collection-NEAR')), findsOneWidget);
      await tester.tap(find.byKey(const Key('collection-URGENT')));
      await _results(tester);
      expect(c.read(exploreTabProvider), ExploreTab.pros);
      final MarketplaceSearch s = c.read(exploreSearchProvider);
      expect(s.onlyDuty, isTrue);
      expect(s.sort, MarketplaceSort.fastest);
      expect(find.text('7/24 nöbetçi'), findsOneWidget);
      expect(find.text('3 uzman · Tüm Türkiye'), findsOneWidget);
      // Removing the chip drops the filter.
      await tester.tap(find.byTooltip('Kaldır'));
      await _results(tester);
      expect(c.read(exploreSearchProvider).onlyDuty, isFalse);
    });

    testWidgets('empty state offers to search all of Türkiye',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      c.read(exploreSearchProvider.notifier)
        ..setArea(const Area(city: 'Ankara'))
        ..setCluster('EVENTS_MEDIA');
      c.read(exploreTabProvider.notifier).select(ExploreTab.pros);
      await _results(tester);
      expect(find.text('Sonuç bulunamadı'), findsOneWidget);
      expect(find.text('Ankara için sonuç yok'), findsOneWidget);
      await tester.tap(find.byKey(const Key('explore-empty-all-turkey')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).area.isAll, isTrue);
      expect(find.text('Düğün fotoğraf ve video çekimi'), findsOneWidget);
    });

    testWidgets('filter sheet: price band, response time and 7/24 apply',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tab-pros')));
      await _results(tester);
      await tester.tap(find.byKey(const Key('explore-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filter-price-500–2.000 ₺')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('filter-response-60')));
      await tester.tap(find.byKey(const Key('filter-duty')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('filter-apply')));
      await tester.pumpAndSettle();
      final MarketplaceSearch s = c.read(exploreSearchProvider);
      expect(s.minPriceKurus, 50000);
      expect(s.maxPriceKurus, 200000);
      expect(s.maxResponseMinutes, 60);
      expect(s.onlyDuty, isTrue);
      expect(find.text('Filtre (3)'), findsOneWidget);

      // Typing a reversed range is a typo, not an empty result.
      await tester.tap(find.text('Filtre (3)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('filter-min-price')), '3000');
      await tester.enterText(find.byKey(const Key('filter-max-price')), '100');
      await tester.tap(find.byKey(const Key('filter-apply')));
      await tester.pumpAndSettle();
      expect(c.read(exploreSearchProvider).minPriceKurus, 10000);
      expect(c.read(exploreSearchProvider).maxPriceKurus, 300000);
    });
  });

  group('work mode, warranty, track record, media, join date', () {
    const DemoMarketplaceRepository repo = DemoMarketplaceRepository();

    test('toQuery sends the new filters; each counts once', () {
      const MarketplaceSearch s = MarketplaceSearch(
        workMode: 'REMOTE',
        minWarrantyMonths: 6,
        minRatingCount: 10,
        minHires: 50,
        mediaType: 'PHOTO',
        joinedWithinDays: 30,
        sort: MarketplaceSort.mostLiked,
      );
      expect(s.toQuery(), <String, Object?>{
        'workMode': 'REMOTE',
        'minWarrantyMonths': 6,
        'minRatingCount': 10,
        'minHires': 50,
        'mediaType': 'PHOTO',
        'joinedWithinDays': 30,
        'sortBy': 'MOST_LIKED',
        'currency': 'TRY',
      });
      expect(s.activeFilterCount, 5,
          reason: 'reviews + hires are one "deneyim" group');
      expect(s.copyWith(workMode: null).workMode, isNull);
      expect(s.toCriteria().minWarrantyMonths, 6);
      expect(s.toCriteria().workMode, isNull,
          reason: 'REMOTE also matches HYBRID: handled outside the engine');
      expect(
          const MarketplaceSearch(workMode: 'WORKSHOP').toCriteria().workMode,
          'WORKSHOP');
    });

    test('demo: ONSITE/REMOTE include HYBRID pros, WORKSHOP is exact',
        () async {
      final List<MarketplaceItem> remote =
          await repo.search(const MarketplaceSearch(workMode: 'REMOTE'));
      expect(remote.map((m) => m.id).toSet(), <String>{'m9', 'm6'},
          reason: 'web dev (REMOTE) and tutor (HYBRID)');
      final List<MarketplaceItem> onsite =
          await repo.search(const MarketplaceSearch(workMode: 'ONSITE'));
      expect(onsite.map((m) => m.id), contains('m6'));
      expect(onsite.map((m) => m.id), isNot(contains('m9')));
      final List<MarketplaceItem> workshop =
          await repo.search(const MarketplaceSearch(workMode: 'WORKSHOP'));
      expect(workshop.map((m) => m.id), <String>['k3-auto'],
          reason: 'WORKSHOP matches only WORKSHOP pros, never HYBRID');
    });

    test('demo: warranty, reviews, hires, media type, joined, most liked',
        () async {
      final List<MarketplaceItem> warranty =
          await repo.search(const MarketplaceSearch(minWarrantyMonths: 12));
      expect(warranty.map((m) => m.id).toSet(), <String>{'m1', 'm4'});
      final List<MarketplaceItem> reviewed =
          await repo.search(const MarketplaceSearch(minRatingCount: 100));
      expect(reviewed.every((m) => m.ratingCount >= 100), isTrue);
      expect(reviewed.length, 3);
      final List<MarketplaceItem> busy =
          await repo.search(const MarketplaceSearch(minHires: 500));
      expect(busy.map((m) => m.id).toSet(), <String>{'m3', 'm4'});
      expect(await repo.search(const MarketplaceSearch(mediaType: 'PHOTO')),
          isEmpty,
          reason: 'demo listings are clips');
      final List<MarketplaceItem> joined =
          await repo.search(const MarketplaceSearch(joinedWithinDays: 30));
      expect(
          joined.map((m) => m.id).toSet(), <String>{'m7', 'm8', 'm9', 'm10'});
      final List<MarketplaceItem> liked = await repo
          .search(const MarketplaceSearch(sort: MarketplaceSort.mostLiked));
      expect(liked.first.id, 'm4');
    });

    test('new collections', () {
      ExploreCollection c(String code) =>
          kExploreCollections.singleWhere((e) => e.code == code);
      final MarketplaceSearch remote =
          c('REMOTE').apply(const MarketplaceSearch(city: 'Bursa'));
      expect(remote.workMode, 'REMOTE');
      expect(remote.city, isNull, reason: 'remote work ignores the city');
      expect(
          c('WARRANTY').apply(const MarketplaceSearch()).minWarrantyMonths, 6);
      final MarketplaceSearch exp =
          c('EXPERIENCED').apply(const MarketplaceSearch());
      expect(exp.minHires, 50);
      expect(exp.minRatingCount, 10);
      expect(c('NEW').apply(const MarketplaceSearch()).joinedWithinDays, 30);
    });

    testWidgets('filter sheet applies work mode, warranty, experience, media',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tab-pros')));
      await _results(tester);
      await tester.tap(find.byKey(const Key('explore-filter')));
      await tester.pumpAndSettle();
      for (final String k in <String>[
        'filter-work-REMOTE',
        'filter-warranty-6',
        'filter-reviews-10',
        'filter-hires-5',
        'filter-media-VIDEO',
        'filter-joined-30',
      ]) {
        await tester.ensureVisible(find.byKey(Key(k)));
        await tester.tap(find.byKey(Key(k)));
        await tester.pump();
      }
      await tester.ensureVisible(find.byKey(const Key('filter-apply')));
      await tester.tap(find.byKey(const Key('filter-apply')));
      await tester.pumpAndSettle();
      final MarketplaceSearch s = c.read(exploreSearchProvider);
      expect(s.workMode, 'REMOTE');
      expect(s.minWarrantyMonths, 6);
      expect(s.minRatingCount, 10);
      expect(s.minHires, 5);
      expect(s.mediaType, 'VIDEO');
      expect(s.joinedWithinDays, 30);
      expect(find.text('Filtre (5)'), findsOneWidget);
      await _results(tester);
      // Active chips name every group and remove it on delete.
      expect(find.text('Uzaktan'), findsOneWidget);
      expect(find.text('Garanti 6 ay+'), findsOneWidget);
      expect(find.text('10+ değerlendirme'), findsOneWidget);
      expect(find.text('5+ iş'), findsOneWidget);
      expect(find.text('Videolu ilan'), findsOneWidget);
      expect(find.text('Yeni: Bu ay'), findsOneWidget);
      await tester.tap(find.byTooltip('Kaldır').first);
      await _results(tester);
      expect(c.read(exploreSearchProvider).workMode, isNull);
    });

    testWidgets('categories tab: bubbles, city chips and recent searches',
        (WidgetTester tester) async {
      final ProviderContainer c = await _pumpExplore(tester);
      await _openCategories(tester);
      expect(find.byKey(const Key('recent-clear')), findsNothing,
          reason: 'nothing searched yet');
      await tester.tap(find.byKey(const Key('cluster-bubble-DIGITAL_AI')));
      await _results(tester);
      expect(c.read(exploreTabProvider), ExploreTab.pros);
      expect(c.read(exploreSearchProvider).cluster, 'DIGITAL_AI');

      // A profession pick is remembered and re-applied from the chip.
      await tester.tap(find.byKey(const Key('profession-chip-Yazılım & Web')));
      await _results(tester);
      await tester.tap(find.byKey(const Key('explore-tab-categories')));
      await tester.pump();
      expect(find.byKey(const Key('recent-Yazılım & Web')), findsOneWidget);
      expect(c.read(recentSearchesProvider).first.label, 'Yazılım & Web');

      await tester.ensureVisible(find.byKey(const Key('city-chip-İzmir')));
      await tester.tap(find.byKey(const Key('city-chip-İzmir')));
      await _results(tester);
      expect(c.read(exploreSearchProvider).city, 'İzmir');
      expect(c.read(exploreTabProvider), ExploreTab.pros);

      await tester.tap(find.byKey(const Key('explore-tab-categories')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('recent-clear')));
      await tester.pump();
      expect(c.read(recentSearchesProvider), isEmpty);
      expect(find.byKey(const Key('recent-Yazılım & Web')), findsNothing);
    });

    test('recent searches: newest first, deduped, capped', () {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      final RecentSearches r = c.read(recentSearchesProvider.notifier);
      for (int i = 0; i < 12; i++) {
        r.remember('arama $i', MarketplaceSearch(query: 'arama $i'));
      }
      r.remember('arama 5', const MarketplaceSearch(query: 'again'));
      final List<RecentSearch> list = c.read(recentSearchesProvider);
      expect(list.length, kRecentSearchesMax);
      expect(list.first.label, 'arama 5');
      expect(list.first.search.query, 'again');
      expect(list.where((e) => e.label == 'arama 5').length, 1);
      r.remember('   ', const MarketplaceSearch());
      expect(c.read(recentSearchesProvider).length, kRecentSearchesMax);
    });
  });
}
