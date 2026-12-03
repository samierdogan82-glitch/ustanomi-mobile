import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/home/home_screen.dart';
import 'package:ustanomi_flutter/features/home/post_card.dart';

Future<void> _settle(WidgetTester t, [int ms = 600]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: ms));
}

ProviderContainer _container() => ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    ]);

void main() {
  testWidgets('home opens on posts, not on a full-screen video',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: HomeScreen())));
    await _settle(tester);

    for (final HomeTab t in HomeTab.values) {
      expect(find.text(t.label), findsOneWidget);
    }
    expect(find.byType(FeedPager), findsNothing, reason: 'cards first');
    expect(find.byType(PostCard), findsWidgets);
    expect(find.text('@${demoFeed.first.handle}'), findsOneWidget);
    expect(find.text('Teklif al'), findsWidgets);
    // Guest quick actions
    expect(find.text('Talep oluştur'), findsOneWidget);
    expect(find.text('Uzman bul'), findsOneWidget);
    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('Uzmanlardan'), findsOneWidget);
  });

  testWidgets('"Videolar" shows the vertical player, "Akış" comes back',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: HomeScreen())));
    await _settle(tester);

    await tester.tap(find.text('Videolar'));
    await _settle(tester);
    expect(find.byType(FeedPager), findsOneWidget);
    expect(find.byType(PostCard), findsNothing);

    await tester.tap(find.text('Akış'));
    await _settle(tester);
    expect(find.byType(PostCard), findsWidgets);
  });

  testWidgets('guest on "Takip" is asked to sign in; a pro sees pro actions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: HomeScreen())));
    await _settle(tester);

    await tester.tap(find.text('Takip'));
    await _settle(tester);
    expect(find.text('Giriş yap'), findsOneWidget);

    // Demo pro (555…) signs in: the quick actions switch to the pro set.
    final AuthController auth = c.read(authControllerProvider.notifier);
    await tester.runAsync(() async {
      await auth.requestCode(rawPhone: '5551234567');
      await auth.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.tap(find.text('Akış'));
    await _settle(tester);
    expect(c.read(authControllerProvider).isPro, isTrue);
    expect(find.text('Açık talepler'), findsOneWidget);
    expect(find.text('Hikâye paylaş'), findsOneWidget);
    expect(find.text('Talep oluştur'), findsNothing);
  });

  testWidgets('liking from a card updates the count once',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: HomeScreen())));
    await _settle(tester);

    final int before = demoFeed.first.likesCount;
    expect(find.text(formatCompactCount(before)), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Beğen').first);
    await _settle(tester, 900);
    expect(find.text(formatCompactCount(before + 1)), findsOneWidget);
    expect(find.bySemanticsLabel('Beğeniyi kaldır'), findsOneWidget);
  });
}
