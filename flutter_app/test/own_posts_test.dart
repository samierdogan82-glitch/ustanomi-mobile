import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/social/own_posts.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';

const FeedVideo _local = FeedVideo(
  id: 'local_1',
  videoUrl: '/tmp/v.mp4',
  proName: 'Siz',
  handle: 'siz',
  category: 'Klima & Kombi',
  caption: 'Kombi bakımı 2 saatte',
  city: '',
  rating: 0,
  likesCount: 0,
  verifiedKyc: false,
  title: 'Kombi bakımı',
  startingPriceKurus: 24990,
);

/// Server without a `pro_social_profiles` row for the signed-in user.
class _NoProfileRepository extends DemoSocialRepository {
  @override
  Future<ProProfile> profile(String handle) async =>
      throw ApiException('Uzman bulunamadı.', statusCode: 404);
}

void main() {
  group('DemoSocialRepository own posts', () {
    test('delete drops the post from profile and saved lists', () async {
      final DemoSocialRepository repo = DemoSocialRepository();
      await repo.setSave('d1', on: true);
      expect((await repo.saved()).map((FeedVideo v) => v.id), <String>['d1']);

      await repo.deletePost('d1');
      expect(await repo.saved(), isEmpty);
      await expectLater(
          repo.profile('mehmet.elektrik'), throwsA(isA<ApiException>()),
          reason: 'the only post of this pro is gone');
      await expectLater(repo.deletePost('d1'), throwsA(isA<ApiException>()),
          reason: 'cannot delete twice');
    });

    test('update changes caption, title and price in the profile', () async {
      final DemoSocialRepository repo = DemoSocialRepository();
      await repo.updatePost('d2',
          title: 'Salon boyası', description: 'Tek günde', priceKurus: 150000);
      final ProProfile p = await repo.profile('ayse.boya');
      expect(p.posts.single.caption, 'Tek günde');
      expect(p.posts.single.title, 'Salon boyası');
      expect(p.posts.single.startingPriceKurus, 150000);
      // Empty description falls back to the title.
      await repo.updatePost('d2',
          title: 'Salon boyası', description: '', priceKurus: 0);
      expect((await repo.profile('ayse.boya')).posts.single.caption,
          'Salon boyası');
    });

    test('update rejects a short title and a negative price', () async {
      final DemoSocialRepository repo = DemoSocialRepository();
      await expectLater(
          repo.updatePost('d2', title: 'Ab', description: '', priceKurus: 0),
          throwsA(isA<ApiException>()));
      await expectLater(
          repo.updatePost('d2', title: 'Boya', description: '', priceKurus: -1),
          throwsA(isA<ApiException>()));
    });
  });

  test('parsePriceKurus: last separator is the decimal mark', () {
    expect(parsePriceKurus('249,90'), 24990);
    expect(parsePriceKurus('249.90'), 24990, reason: 'Android decimal key');
    expect(parsePriceKurus('250'), 25000);
    expect(parsePriceKurus(' ₺ 250 '), 25000);
    expect(parsePriceKurus('1.250,50'), 125050);
    expect(parsePriceKurus('1,250.50'), 125050);
    expect(parsePriceKurus('1.250.000'), 125000000, reason: 'grouping only');
    expect(parsePriceKurus('1.5'), 150);
    expect(parsePriceKurus(''), 0);
    expect(parsePriceKurus('abc'), isNull);
    expect(parsePriceKurus('12,'), isNull);
    expect(parsePriceKurus('-5'), isNull);
  });

  test('myPostsProvider falls back to session uploads without a profile',
      () async {
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      apiClientProvider.overrideWithValue(
          ApiClient(Dio(BaseOptions(baseUrl: 'https://example.invalid')))),
      socialRepositoryProvider.overrideWithValue(_NoProfileRepository()),
    ]);
    addTearDown(c.dispose);
    await c
        .read(authControllerProvider.notifier)
        .requestCode(rawPhone: '5551234567', serviceTitle: 'Boya');
    await c
        .read(authControllerProvider.notifier)
        .verify(kDemoOtp, ageConfirmed: true);
    expect(c.read(authControllerProvider).user?.handle, '@demo.usta');
    c.read(myUploadsProvider.notifier).add(_local);

    final List<FeedVideo> posts = await c.read(myPostsProvider.future);
    expect(posts.map((FeedVideo v) => v.id), <String>[_local.id]);
  });

  test('validatePostEdit mirrors the server rules', () {
    expect(validatePostEdit(title: 'Boya', description: '', priceKurus: 0),
        isEmpty);
    expect(validatePostEdit(title: 'Ab', description: '', priceKurus: 0).keys,
        <String>['title']);
    expect(
        validatePostEdit(title: 'Boya', description: 'x' * 1501, priceKurus: 0)
            .keys,
        <String>['description']);
    expect(
        validatePostEdit(title: 'Boya', description: '', priceKurus: -5).keys,
        <String>['price']);
  });

  test('isOwnPost: local uploads, matching owner id or handle', () {
    const AuthUser me =
        AuthUser(id: 7, displayName: 'Ben', role: 'MASTER', handle: '@ben');
    expect(isOwnPost(_local, null), isTrue);
    expect(isOwnPost(demoFeed.first, me), isFalse);
    final FeedVideo byId = FeedVideo.fromJson(<String, Object?>{
      'id': 5,
      'proUserId': 7,
      'proHandle': '@baska',
      'videoUrl': 'https://x/y.mp4',
    });
    expect(isOwnPost(byId, me), isTrue);
    final FeedVideo otherId = FeedVideo.fromJson(<String, Object?>{
      'id': 6,
      'proUserId': 8,
      'proHandle': '@ben',
      'videoUrl': 'https://x/y.mp4',
    });
    expect(isOwnPost(otherId, me), isFalse, reason: 'owner id wins');
    final FeedVideo byHandle = FeedVideo.fromJson(<String, Object?>{
      'id': 9,
      'proHandle': '@ben',
      'videoUrl': 'https://x/y.mp4',
    });
    expect(isOwnPost(byHandle, me), isTrue);
  });

  test('FeedVideo parses price in kuruş or TL', () {
    expect(
        FeedVideo.fromJson(
                <String, Object?>{'id': 1, 'startingPriceKurus': 24990})
            .startingPriceKurus,
        24990);
    expect(
        FeedVideo.fromJson(<String, Object?>{'id': 1, 'startingPriceTl': 249.9})
            .startingPriceKurus,
        24990);
  });

  test('PostOverrides hide deleted posts and swap edited ones in the feed',
      () async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(myUploadsProvider.notifier).add(_local);
    await c.read(remoteFeedProvider(FeedScope.forYou).future);
    expect(c.read(feedProvider(FeedScope.forYou)).value!.length,
        demoFeed.length + 1);

    c.read(postOverridesProvider.notifier).edited(
        demoFeed.first.copyWith(title: 'Pano', description: 'Yeni açıklama'));
    expect(c.read(feedProvider(FeedScope.forYou)).value![1].caption,
        'Yeni açıklama');

    c.read(postOverridesProvider.notifier).deleted(_local.id);
    expect(
        c
            .read(feedProvider(FeedScope.forYou))
            .value!
            .map((FeedVideo v) => v.id),
        isNot(contains(_local.id)));
  });

  group('profile "Paylaşımlarım"', () {
    Future<ProviderContainer> signedIn(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3600);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ]);
      addTearDown(c.dispose);
      await tester.runAsync(() async {
        await c
            .read(authControllerProvider.notifier)
            .requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
        await c
            .read(authControllerProvider.notifier)
            .verify(kDemoOtp, ageConfirmed: true);
      });
      c.read(myUploadsProvider.notifier).add(_local);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: ProfileScreen()),
      ));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('delete asks for confirmation and removes the tile',
        (WidgetTester tester) async {
      final ProviderContainer c = await signedIn(tester);
      expect(find.text(kTabPosts), findsOneWidget); // default tab
      expect(find.text(_local.caption), findsOneWidget);

      await tester.tap(find.byTooltip('Seçenekler'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Sil'));
      await tester.pumpAndSettle();
      expect(find.text('Paylaşım silinsin mi?'), findsOneWidget);

      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(find.text(_local.caption), findsOneWidget, reason: 'kept');

      await tester.tap(find.byTooltip('Seçenekler'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Sil'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sil'));
      await tester.pumpAndSettle();

      expect(find.text(_local.caption), findsNothing);
      expect(find.text('Paylaştığın videolar burada görünür.'), findsOneWidget);
      expect(find.text('Paylaşım silindi.'), findsOneWidget);
      expect(c.read(postOverridesProvider), containsPair(_local.id, isNull));
    });

    testWidgets('edit sheet changes the caption on the tile',
        (WidgetTester tester) async {
      final ProviderContainer c = await signedIn(tester);
      await tester.tap(find.byTooltip('Seçenekler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Düzenle'));
      await tester.pumpAndSettle();
      expect(find.text('Paylaşımı düzenle'), findsOneWidget);
      expect(find.text('Kombi bakımı'), findsOneWidget, reason: 'title filled');

      // Too short title is refused before any call.
      await tester.enterText(find.byType(TextField).at(0), 'Ab');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Başlık en az 4 karakter olmalı.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'Kombi bakımı');
      await tester.enterText(
          find.byType(TextField).at(1), 'Aynı gün servis, garantili.');
      await tester.enterText(find.byType(TextField).at(2), '300');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();

      expect(find.text('Paylaşımı düzenle'), findsNothing);
      expect(find.text('Aynı gün servis, garantili.'), findsOneWidget);
      expect(find.text(_local.caption), findsNothing);
      final FeedVideo? edited = c.read(postOverridesProvider)[_local.id];
      expect(edited?.startingPriceKurus, 30000);
      expect(edited?.title, 'Kombi bakımı');
    });
  });
}
