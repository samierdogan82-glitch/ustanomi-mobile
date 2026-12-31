import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/gifts/post_gifts.dart';
import 'package:ustanomi_flutter/features/social/comments_sheet.dart';
import 'package:ustanomi_flutter/features/social/pro_details.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/pro_sub_screens.dart';
import 'package:ustanomi_flutter/features/social/social_controller.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/video_grid.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

/// Demo repo whose profile is an account without a pro profile.
class _CustomerProfile extends DemoSocialRepository {
  _CustomerProfile({this.isMe = false});
  final bool isMe;

  @override
  Future<ProProfile> profile(String handle) async =>
      ProProfile.fromJson(<String, Object?>{
        'userId': 77,
        'isMe': isMe,
        'handle': '@$handle',
        'displayName': 'Zeynep Demir',
        'professionTitle': '',
        'city': '',
        'isPro': false,
        'isVerifiedPro': false,
        'followersCount': 3,
        'postsCount': 0,
        'openHour': 0,
        'closeHour': 0,
        'priceMenu': <Object?>[],
      }, const <FeedVideo>[]);
}

/// Demo repo whose like/save calls fail, to test optimistic rollback.
class _FailingSocial extends DemoSocialRepository {
  @override
  Future<void> setLike(String postId, {required bool on}) async =>
      throw ApiException('Bağlantı yok');
}

void main() {
  test('FeedVideo reads commentsCount and proUserId', () {
    final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
      'id': 3,
      'proUserId': 12,
      'commentsCount': '4',
      'videoUrl': 'https://x/y.mp4',
    });
    expect(v.proUserId, 12);
    expect(v.commentsCount, 4);
  });

  test('relativeTimeTr', () {
    final DateTime now = DateTime(2026, 1, 10, 12);
    expect(relativeTimeTr(now, now: now), 'şimdi');
    expect(relativeTimeTr(now.subtract(const Duration(minutes: 5)), now: now),
        '5 dk');
    expect(relativeTimeTr(now.subtract(const Duration(hours: 3)), now: now),
        '3 sa');
    expect(relativeTimeTr(now.subtract(const Duration(days: 9)), now: now),
        '1 hf');
  });

  group('optimistic sets', () {
    test('like flips at once and rolls back on failure', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(_FailingSocial()),
      ]);
      addTearDown(c.dispose);
      final Future<void> call = c.read(likedPostsProvider.notifier).toggle('7');
      expect(c.read(likedPostsProvider), contains('7'));
      await expectLater(call, throwsA(isA<ApiException>()));
      expect(c.read(likedPostsProvider), isNot(contains('7')));
    });

    test('counts never double count what the server already has', () {
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ]);
      addTearDown(c.dispose);
      final LikedPosts liked = c.read(likedPostsProvider.notifier);
      // Server says I already liked post 1 (count 10 includes me).
      liked.hydrate(<String>['1', '2'], <String>{'1'});
      expect(liked.adjust('1', 10), 10);
      expect(liked.adjust('2', 5), 5);
      liked.set('2', on: true);
      expect(liked.adjust('2', 5), 6);
      liked.set('1', on: false);
      expect(liked.adjust('1', 10), 9);
    });
  });

  testWidgets('comments: post, see it, delete it', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(overrides: [
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child:
          const MaterialApp(home: Scaffold(body: CommentsSheet(postId: 'd1'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1 yorum'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Ne zaman müsaitsiniz?');
    await tester.pump();
    await tester.tap(find.byTooltip('Gönder'));
    await tester.pumpAndSettle();
    expect(find.text('2 yorum'), findsOneWidget);
    expect(find.text('Ne zaman müsaitsiniz?'), findsOneWidget);
    expect(c.read(commentDeltasProvider)['d1'], 1);

    await tester.tap(find.byTooltip('Seçenekler').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(find.text('1 yorum'), findsOneWidget);
    expect(c.read(commentDeltasProvider)['d1'], 0);
  });

  testWidgets('own profile without a level gates its gift hint',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider
            .overrideWithValue(_CustomerProfile(isMe: true)),
      ],
      child: const MaterialApp(home: ProProfileScreen(handle: 'owner')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Zeynep Demir'), findsOneWidget);
    expect(find.byKey(const Key('profile-gift-summary')),
        kGiftsEnabled ? findsOneWidget : findsNothing);
    expect(find.textContaining('Hediye almak için'),
        kGiftsEnabled ? findsOneWidget : findsNothing);
  });

  testWidgets('pro profile: stats, follow toggles follower count',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child:
          const MaterialApp(home: ProProfileScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mehmet Kaya'), findsOneWidget);
    expect(find.text('157'), findsOneWidget); // 120 + 1 * 37 followers
    // 1240 likes on a verified pro → Gümüş: the summary row says so.
    const Matcher giftVisibility =
        kGiftsEnabled ? findsOneWidget : findsNothing;
    expect(find.byKey(const Key('profile-gift-summary')), giftVisibility);
    expect(find.text('Gümüş'), giftVisibility);
    expect(find.text('Hediye alabilir'), giftVisibility);
    await tester.tap(find.text('Takip et'));
    await tester.pump();
    expect(find.text('Takip ediliyor'), findsOneWidget);
    // Follower count animates to its new value.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('158'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Takip ediliyor'));
    await tester.pumpAndSettle();
    expect(find.text('157'), findsOneWidget);
  });

  test('ProProfile.isPro defaults to true for older servers', () {
    ProProfile p(Map<String, Object?> j) =>
        ProProfile.fromJson(j, const <FeedVideo>[]);
    expect(p(<String, Object?>{'userId': 1}).isPro, isTrue);
    expect(p(<String, Object?>{'userId': 1, 'isPro': false}).isPro, isFalse);
    expect(
        p(<String, Object?>{'userId': 1, 'isPro': false})
            .copyWith(isFollowing: true)
            .isPro,
        isFalse);
  });

  testWidgets('an account without a pro profile: follow, no quote button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(_CustomerProfile()),
      ],
      child: const MaterialApp(home: ProProfileScreen(handle: 'zeynep_d')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Zeynep Demir'), findsOneWidget);
    expect(find.text('Takip et'), findsOneWidget);
    expect(find.byTooltip('Mesaj gönder'), findsOneWidget);
    expect(find.text('Teklif al'), findsNothing);
    expect(find.byType(ProDetailsSection), findsNothing);
  });

  test('VideoComment carries the author id for blocking', () {
    final VideoComment c = VideoComment.fromJson(<String, Object?>{
      'id': 1,
      'authorName': 'Ali',
      'authorUserId': 42,
      'body': 'x',
      'createdAt': '2026-01-01 00:00:00',
    });
    expect(c.authorUserId, 42);
    expect(c.copyWith(likesCount: 1).authorUserId, 42);
    expect(
        VideoComment.fromJson(<String, Object?>{'id': 2, 'body': 'y'})
            .authorUserId,
        isNull);
  });

  testWidgets('blocking from the profile hides its content until unblocked',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child:
          const MaterialApp(home: ProProfileScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(VideoGrid), findsOneWidget);

    await tester.tap(find.byTooltip('Profil işlemleri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Engelle'));
    await tester.pumpAndSettle();
    expect(find.text('Bu hesabı engellediniz'), findsOneWidget);
    expect(find.byKey(const Key('profile-blocked-hidden')), findsOneWidget);
    expect(find.byType(VideoGrid), findsNothing, reason: 'posts hidden');
    expect(find.text('Teklif al'), findsNothing);

    await tester.tap(find.text('Engeli kaldır'));
    await tester.pumpAndSettle();
    expect(find.byType(VideoGrid), findsOneWidget);
    expect(find.byKey(const Key('profile-blocked-hidden')), findsNothing);
  });

  testWidgets('unknown pro shows a friendly error',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: const MaterialApp(home: ProProfileScreen(handle: 'yok_boyle')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Uzman bulunamadı.'), findsOneWidget);
  });

  test('ProProfile reads avatarUrl and completedJobsCount', () {
    final ProProfile p = ProProfile.fromJson(<String, Object?>{
      'userId': 9,
      'handle': '@kemal.muzik',
      'displayName': 'Kemal Yılmaz',
      'avatarUrl': 'https://cdn.example/avatar.jpg',
      'completedJobsCount': 14,
      'isPro': true,
      'isVerifiedPro': true,
    }, const <FeedVideo>[]);
    expect(p.avatarUrl, 'https://cdn.example/avatar.jpg');
    expect(p.completedJobsCount, 14);
    expect(p.copyWith(isFollowing: true).completedJobsCount, 14);
    expect(p.copyWith(isFollowing: true).avatarUrl,
        'https://cdn.example/avatar.jpg');
  });

  testWidgets('unverified pro hides verified badge and quote button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(_UnverifiedProProfile()),
      ],
      child: const MaterialApp(home: ProProfileScreen(handle: 'ali.tesisat')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ali Çelik'), findsOneWidget);
    expect(find.byIcon(Icons.verified), findsNothing);
    expect(find.text('Teklif al'), findsNothing);
  });

  testWidgets('UST-150 034/035/037 pro sub-screens render cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: const MaterialApp(
          home: ServicesPricingScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Hizmetler ve fiyatlar'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Kapsamı sor'), findsOneWidget);

    await tester.pumpWidget(ProviderScope(
      key: const ValueKey<String>('biz-035'),
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: const MaterialApp(
          home: BusinessDetailScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Kimlik doğrulandı'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Ustaya yaz'), findsOneWidget);

    await tester.pumpWidget(ProviderScope(
      key: const ValueKey<String>('rev-037'),
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: const MaterialApp(home: ProReviewsScreen(handle: 'emre.marangoz')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Değerlendirmeler'), findsOneWidget);
    expect(find.text('Yorumlar'), findsNothing);
    expect(find.textContaining('Elif Kaya'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Profile dön'), findsOneWidget);

    await tester.pumpWidget(ProviderScope(
      key: const ValueKey<String>('biz-035-emre'),
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: const MaterialApp(
          home: BusinessDetailScreen(handle: 'emre.marangoz')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Servis talebi oluştur'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Ustaya yaz'), findsOneWidget);
  });

  testWidgets(
      '023 handles resolve to the matching pro profile and 3 work items',
      (WidgetTester tester) async {
    final DemoSocialRepository repo = DemoSocialRepository();
    final ProProfile emre = await repo.profile('emre.marangoz');
    expect(emre.displayName, 'Emre Yılmaz');
    expect(emre.completedJobsCount, 128);
    expect(emre.posts, hasLength(3));
    expect(emre.business?.displayName, 'Yılmaz Ahşap');
    expect((await repo.profile('ayse.pasta')).displayName, 'Ayşe Demir');
    expect((await repo.profile('mehmet.servis')).displayName, 'Mehmet Arslan');
    expect((await repo.profile('elif.foto')).displayName, 'Elif Kaya');
  });

  testWidgets('033 guest guard on Mesaj gönder and own-profile guard',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final List<String> pushed = <String>[];
    final GoRouter router = GoRouter(
      initialLocation: '/pro/emre.marangoz',
      routes: <RouteBase>[
        GoRoute(
          path: '/pro/:handle',
          builder: (_, GoRouterState s) =>
              ProProfileScreen(handle: s.pathParameters['handle']!),
        ),
        GoRoute(
          path: '/login',
          builder: (_, GoRouterState s) {
            pushed.add(s.uri.toString());
            return Text('LOGIN ${s.uri.queryParameters['from']}');
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('128'), findsOneWidget);
    expect(find.text('1.240'), findsOneWidget);
    expect(find.text('Mesaj gönder'), findsOneWidget);
    expect(find.text('Teklif al'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pro-send-message')));
    await tester.pumpAndSettle();
    expect(pushed.single, startsWith('/login?from=%2Fmessages%2Fnew%2F101'));

    // Signed-in user matching the profile id hides Takip et, Mesaj gönder and Teklif al.
    final ProviderContainer ownContainer = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(ownContainer.dispose);
    await tester.runAsync(() async {
      final AuthController auth =
          ownContainer.read(authControllerProvider.notifier);
      await auth.requestCode(rawPhone: '5551234567');
      await auth.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: ownContainer,
      child: const MaterialApp(home: ProProfileScreen(handle: 'ayse.boya')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ayşe Demir'), findsOneWidget);
    expect(find.text('Teklif al'), findsNothing);
    expect(find.text('Takip et'), findsNothing);
    expect(find.text('Mesaj gönder'), findsNothing);
  });
}

class _UnverifiedProProfile extends DemoSocialRepository {
  @override
  Future<ProProfile> profile(String handle) async =>
      ProProfile.fromJson(<String, Object?>{
        'userId': 44,
        'handle': '@$handle',
        'displayName': 'Ali Çelik',
        'professionTitle': 'Tesisatçı',
        'city': 'Konya',
        'isPro': true,
        'isVerifiedPro': false,
        'followersCount': 12,
        'postsCount': 2,
        'completedJobsCount': 0,
      }, const <FeedVideo>[]);
}
