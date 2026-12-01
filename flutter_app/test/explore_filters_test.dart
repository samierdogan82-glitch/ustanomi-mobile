import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

void main() {
  test('onlyEfatura goes to the server and counts as a filter', () {
    const MarketplaceSearch s = MarketplaceSearch(onlyEfatura: true);
    expect(s.toQuery()['onlyEfatura'], '1');
    expect(s.hasFilters, isTrue);
    expect(const MarketplaceSearch().toQuery().containsKey('onlyEfatura'),
        isFalse);
    expect(s == const MarketplaceSearch(onlyEfatura: true), isTrue);
    expect(s == const MarketplaceSearch(), isFalse);
  });

  test('server hasEfatura maps to the e-invoice flag', () {
    final MarketplaceItem m = marketplaceItemFromJson(<String, Object?>{
      'id': 1,
      'proHandle': '@x',
      'clusterCode': 'DIGITAL_AI',
      'priceTl': 100,
      'hasEfatura': true,
    });
    expect(m.corporateInvoice, isTrue);
  });

  test('demo: onlyEfatura keeps e-invoice pros only', () async {
    final List<MarketplaceItem> r = await const DemoMarketplaceRepository()
        .search(const MarketplaceSearch(onlyEfatura: true));
    expect(r, isNotEmpty);
    expect(r.every((MarketplaceItem m) => m.corporateInvoice), isTrue);
  });

  testWidgets('filter sheet: city list, e-Fatura and sort apply together',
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

    await tester.tap(find.text('Filtre'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('filter-city')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ankara').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('e-Fatura'));
    await tester.tap(find.byKey(const Key('filter-sort-RATING_DESC')));
    await tester.pump();
    await tester.tap(find.text('Uygula'));
    await tester.pumpAndSettle();

    final ProviderContainer c =
        ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));
    final MarketplaceSearch s = c.read(exploreSearchProvider);
    expect(s.city, 'Ankara');
    expect(s.onlyEfatura, isTrue);
    expect(s.sort, MarketplaceSort.rating);
  });
}
