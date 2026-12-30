import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/gifts/post_gifts.dart';
import 'package:ustanomi_flutter/features/home/home_screen.dart';
import 'package:ustanomi_flutter/features/home/post_card.dart';
import 'package:ustanomi_flutter/features/live/live_gifts.dart';

const FeedVideo _young = FeedVideo(
    id: 'y1',
    videoUrl: '',
    proName: 'Yeni Usta',
    handle: 'yeni.usta',
    category: 'Tesisat',
    caption: 'ilk iş',
    city: 'Bursa',
    rating: 0,
    likesCount: 40,
    verifiedKyc: true);

void main() {
  test('levels mirror includes/post_gifts.php', () {
    expect(postGiftLevelFor(likes: 99, jobs: 4, verified: true), isNull);
    expect(postGiftLevelFor(likes: 100, jobs: 0, verified: true),
        PostGiftLevel.bronze);
    expect(postGiftLevelFor(likes: 0, jobs: 5, verified: true),
        PostGiftLevel.bronze);
    expect(postGiftLevelFor(likes: 1000, jobs: 0, verified: true),
        PostGiftLevel.silver);
    expect(postGiftLevelFor(likes: 0, jobs: 25, verified: true),
        PostGiftLevel.silver);
    expect(postGiftLevelFor(likes: 10000, jobs: 0, verified: true),
        PostGiftLevel.gold);
    expect(postGiftLevelFor(likes: 0, jobs: 100, verified: true),
        PostGiftLevel.gold);
    expect(postGiftLevelFor(likes: 50000, jobs: 500, verified: false), isNull,
        reason: 'unverified pros never receive');
    expect(postGiftLevelFromCode('SILVER'), PostGiftLevel.silver);
    expect(postGiftLevelFromCode(null), isNull);
    expect(PostGiftLevel.bronze.tiers, <LiveGiftTier>{LiveGiftTier.standard});
    expect(PostGiftLevel.gold.tiers.length, 3);
    expect(unlockLevelOf(LiveGiftTier.legend), PostGiftLevel.gold);
    expect(PostGiftLevel.gold.next, isNull);
  });

  test('FeedVideo carries the server level and coin total', () {
    final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
      'id': 5,
      'proHandle': '@x',
      'clusterCode': 'HOME_TECH',
      'giftLevel': 'GOLD',
      'totalGiftCoins': '120',
    });
    expect(v.giftLevel, 'GOLD');
    expect(v.totalGiftCoins, 120);
    expect(v.copyWith(title: 'a').giftLevel, 'GOLD', reason: 'kept on edit');
    expect(FeedVideo.fromJson(<String, Object?>{'id': 6}).giftLevel, isNull);
  });

  test('demo wallet: level from likes, locked tiers, balance, split', () async {
    final DemoGiftsRepository repo = DemoGiftsRepository();
    final FeedVideo silver = demoFeed.first; // 1240 likes, verified
    final PostGiftInfo info = await repo.info(silver);
    expect(info.level, PostGiftLevel.silver);
    expect(info.nextLevel, PostGiftLevel.gold);
    expect(info.likesToNext, 10000 - 1240);
    expect(info.balanceCoins, kDemoGiftBalance);
    expect(info.sendingEnabled, isTrue);
    final LiveGift lens =
        kLiveGifts.firstWhere((LiveGift g) => g.code == 'THERMAL_LENS');
    final LiveGift toolbox =
        kLiveGifts.firstWhere((LiveGift g) => g.code == 'MASTER_TOOLBOX');
    expect(info.isUnlocked(lens), isTrue, reason: 'pro tier at silver');
    expect(info.isUnlocked(toolbox), isFalse, reason: 'legend needs gold');

    final PostGiftReceipt r = await repo.send(silver, lens, 2);
    expect(r.totalCoins, 400);
    expect(r.creatorNetKurus, 400 * 50 - (400 * 50 * 1500 + 5000) ~/ 10000);
    expect(repo.balance, kDemoGiftBalance - 400);
    expect((await repo.info(silver)).totalGiftCoins, 400);

    await expectLater(
        repo.send(silver, toolbox, 1),
        throwsA(isA<ApiException>()
            .having((e) => e.errorCode, 'code', 'POST_GIFT_LOCKED')));
    await expectLater(
        repo.send(silver, lens, 100),
        throwsA(isA<ApiException>()
            .having((e) => e.errorCode, 'code', 'INSUFFICIENT_BALANCE')));

    final PostGiftInfo unverified = await repo.info(demoFeed[2]);
    expect(unverified.level, isNull);
    expect(unverified.verifiedRequired, isTrue);
    expect(unverified.nextHint, contains('kimlik onayı'));
    final PostGiftInfo young = await repo.info(_young);
    expect(young.nextHint,
        'Bronz seviye için 60 beğeni ya da 5 tamamlanan iş daha.');
  });

  testWidgets('gift sheet: pick an unlocked gift, choose 5, send',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => Center(
              child: FilledButton(
                onPressed: () => showGiftSheet(context, demoFeed.first),
                child: const Text('aç'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    expect(find.text('Hediye gönder'), findsOneWidget);
    expect(find.text('Gümüş'), findsWidgets, reason: 'badge + ladder');
    expect(find.byKey(const Key('gift-balance')), findsOneWidget);
    expect(find.text('Altın seviye'), findsOneWidget,
        reason: 'the legend gift says what unlocks it');

    // A locked gift cannot be picked.
    await tester.tap(find.byKey(const Key('gift-MASTER_TOOLBOX')));
    await tester.pump();
    expect(find.text('Bir hediye seç'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gift-THERMAL_LENS')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('gift-qty-5')));
    await tester.pump();
    expect(find.text('Gönder · 1.000 jeton'), findsOneWidget);
    await tester.tap(find.byKey(const Key('gift-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('5× Termal Kamera gönderildi'), findsOneWidget);
    expect(find.text('Hediye gönder'), findsNothing, reason: 'sheet closed');
  });

  testWidgets('feed card badge and gift action follow kGiftsEnabled',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: HomeScreen())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(PostCard), findsWidgets);
    expect(find.byType(PostGiftLevelBadge),
        kGiftsEnabled ? findsWidgets : findsNothing);
    expect(find.bySemanticsLabel(RegExp('Hediye gönder')),
        kGiftsEnabled ? findsWidgets : findsNothing);
  });
}
