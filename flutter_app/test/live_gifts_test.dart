import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/professions.dart';
import 'package:ustanomi_flutter/features/live/gift_art.dart';
import 'package:ustanomi_flutter/features/live/live_gifts.dart';

void main() {
  test('every gift has its own SVG asset', () {
    for (final LiveGift g in kLiveGifts) {
      expect(giftSvg(g.asset), File(g.asset).readAsStringSync().trim(),
          reason: 'Run dart run tool/gift_art.dart after changing SVGs');
      expect(g.asset, 'assets/gifts/${g.code.toLowerCase()}.svg');
    }
  });

  test('each profession cluster: 4 own gifts + universal, cheapest first', () {
    for (final ProfessionCluster c in kProfessionClusters) {
      final List<LiveGift> list = liveGiftsForCluster(c.code);
      expect(list.where((LiveGift g) => g.cluster == c.code), hasLength(4),
          reason: c.code);
      expect(list.where((LiveGift g) => g.cluster == kUniversalGiftCluster),
          hasLength(2));
      final List<int> coins = list.map((LiveGift g) => g.coins).toList();
      expect(coins, List<int>.of(coins)..sort());
    }
    final LiveGift piston =
        kLiveGifts.firstWhere((LiveGift g) => g.code == 'GOLDEN_PISTON');
    expect(piston.title, 'Altın Piston');
    expect(piston.tier, LiveGiftTier.legend);
    expect(piston.cluster, 'AUTO_LOGISTICS');
  });

  testWidgets('catalog screen shows the chosen cluster with icons',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LiveGiftCatalogScreen())));
    await tester.pump();

    await tester.tap(find.byKey(const Key('gift-cluster-AUTO_LOGISTICS')));
    await tester.pumpAndSettle();
    expect(find.text('Altın Piston'), findsOneWidget);
    expect(find.text('Buji'), findsOneWidget);
    expect(find.text('Teşekkürler'), findsOneWidget);
    expect(find.text('Altın Anahtar'), findsNothing); // ev & teknik
    expect(find.byType(SvgPicture), findsNWidgets(6));
    expect(find.text('1.000 jeton'), findsOneWidget);
  });
}
