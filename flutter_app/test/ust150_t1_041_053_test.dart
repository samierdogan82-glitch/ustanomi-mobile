import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart'
    show QuoteTarget, routerProvider;
import 'package:ustanomi_flutter/core/network/api_client.dart'
    show ApiException, apiClientProvider;
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart'
    show FeedPage, FeedRepository, FeedScope, feedRepositoryProvider;
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/feed/poster_image.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/offer_detail_screen.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';
import 'package:ustanomi_flutter/features/requests/request_form_screen.dart';
import 'package:ustanomi_flutter/features/social/follow_list_screen.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart'
    show ProProfile;
import 'package:ustanomi_flutter/features/social/social_repository.dart';

import 'schedule_form_helper.dart';

Future<ProviderContainer> _signedIn(String phone,
    {LeadsRepository? leads}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    if (leads != null) leadsRepositoryProvider.overrideWithValue(leads),
    socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Dolap montajı');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Offer _sampleOffer({
  required int offerId,
  required String name,
  required int priceTl,
  String handle = 'emre.marangoz',
  int leadId = 1,
  int? proUserId,
}) {
  final int kurus = priceTl * 100;
  return Offer(
    offerId: offerId,
    leadId: leadId,
    proUserId: proUserId ?? offerId,
    subMerchantId: 'sm_$offerId',
    proDisplayName: name,
    proHandle: handle,
    category: 'Mobilya Montaj',
    priceKurus: kurus,
    estimatedDuration: '2 saat',
    warrantyLabel: 'Ek garanti yok',
    proposalNote: 'İşçilik ve ulaşım dahil',
    state: 'PENDING',
    leadTitle: 'Dolap montajı',
    leadState: 'OPEN_FOR_OFFERS',
    proRating: 4.9,
    proRatingCount: 40,
    proVerified: true,
    proCompletedJobs: 96,
    quote: OfferQuote(
      version: 1,
      status: 'CURRENT',
      validUntil: 4102444800,
      kind: 'FINAL',
      laborKurus: kurus - 15000,
      materialKurus: 0,
      travelKurus: 15000,
      taxKurus: 0,
      totalKurus: kurus,
      exclusions: 'Malzeme müşteriden · Ek ücret yok',
    ),
  );
}

class _TwoOfferRepo extends DemoOffersRepository {
  @override
  Future<List<Offer>> offersFor(int leadId) async => <Offer>[
        _sampleOffer(
            offerId: 501,
            name: 'Emre Yılmaz',
            priceTl: 2500,
            handle: 'emre.marangoz'),
        _sampleOffer(
            offerId: 502,
            name: 'Burak Kaya',
            priceTl: 2750,
            handle: 'burak.mobilya'),
      ];
}

class _FixedLeadsRepo extends DemoLeadsRepository {
  _FixedLeadsRepo(this._items);
  final List<Lead> _items;

  @override
  Future<List<Lead>> myLeads() async => _items;
}

class _FixedOffersRepo extends DemoOffersRepository {
  _FixedOffersRepo(this._items);
  final List<Offer> _items;

  @override
  Future<List<Offer>> offersFor(int leadId) async => _items;
}

class _SyntheticSocialRepo extends DemoSocialRepository {
  _SyntheticSocialRepo(this._profiles);
  final Map<String, ProProfile> _profiles;

  @override
  Future<ProProfile> profile(String handle) async {
    final String clean = handle.trim().replaceFirst('@', '').toLowerCase();
    final ProProfile? found = _profiles[clean];
    if (found == null) throw ApiException('Uzman bulunamadı.');
    return found;
  }
}

class _SyntheticFeedRepo extends FeedRepository {
  _SyntheticFeedRepo(super.api, this._items);
  final List<FeedVideo> _items;

  @override
  Future<FeedPage> fetchPage(
          {FeedScope scope = FeedScope.forYou,
          String? cursor,
          String? tag}) async =>
      FeedPage(scope == FeedScope.forYou ? _items : const <FeedVideo>[]);
}

Future<ProviderContainer> _signedInRouterContainer({
  required SocialRepository social,
  required List<FeedVideo> feedItems,
  bool localSample = false,
}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    socialRepositoryProvider.overrideWithValue(social),
    feedRepositoryProvider.overrideWith(
      (Ref ref) => _SyntheticFeedRepo(ref.watch(apiClientProvider), feedItems),
    ),
    localSampleMediaProvider.overrideWithValue(localSample),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

void main() {
  testWidgets('041-042 Bağlantılar: sekmeler, bilgi notu ve Profile dön',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(c.dispose);

    final GoRouter router = GoRouter(
      initialLocation: '/pro/emre.marangoz',
      routes: <RouteBase>[
        GoRoute(
          path: '/pro/:handle',
          builder: (_, GoRouterState s) =>
              ProProfileScreen(handle: s.pathParameters['handle']!),
        ),
        GoRoute(
          path: kFollowListPath,
          builder: (_, GoRouterState st) => FollowListScreen(
            initial: st.uri.queryParameters['tab'] == 'followers'
                ? FollowListKind.followers
                : FollowListKind.following,
            proHandle: st.uri.queryParameters['pro'],
            proName: st.uri.queryParameters['name'],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Takipçi'));
    await tester.pumpAndSettle();
    expect(find.text('Bağlantılar'), findsOneWidget);
    expect(find.text('Takip edilenler'), findsOneWidget);
    expect(find.text('Takipçiler'), findsOneWidget);
    expect(find.text('Emre Yılmaz’ı takip edenler'), findsOneWidget);
    expect(find.text('Burak Kaya'), findsOneWidget);

    await tester.tap(find.text('Takip edilenler'));
    await tester.pumpAndSettle();
    expect(find.text('Ustanın takip ettiği hesaplar'), findsOneWidget);
    expect(find.text('Ayşe Demir'), findsOneWidget);

    await tester.tap(find.byKey(const Key('follow-list-back-profile')));
    await tester.pumpAndSettle();
    expect(find.text('@emre.marangoz'), findsOneWidget);
  });

  testWidgets('043 özel talep: yalnız hedef usta görür, başka ustaya açılmaz',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final DemoLeadsRepository repo = DemoLeadsRepository();
    final ProviderContainer cust =
        (await tester.runAsync(() => _signedIn('5321234567', leads: repo)))!;
    addTearDown(cust.dispose);

    Lead? created;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: cust,
      child: MaterialApp(
        home: RequestFormScreen(
          initialTitle: 'Dolap montajı',
          initialCategory: 'Mobilya Montaj',
          initialCity: 'Konya',
          targetProUserId: 101,
          targetProHandle: 'emre.marangoz',
          targetProName: 'Emre Yılmaz',
          onCreated: (Lead l) => created = l,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Emre’den teklif al'), findsOneWidget);
    expect(
        find.text('Bu talebi yalnız Emre Yılmaz görebilir.'), findsOneWidget);
    expect(find.text('Talebi yayınla'), findsNothing);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byKey(const Key('direct-service-row')), findsOneWidget);
    expect(find.byKey(const Key('direct-area-row')), findsOneWidget);
    expect(find.byKey(const Key('direct-photos-row')), findsOneWidget);
    expect(find.byKey(const Key('direct-submit-cta')), findsOneWidget);
    expect(find.text('Talebi gönder'), findsOneWidget);

    await tester.tap(find.byKey(const Key('direct-service-row')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Ayrıntılar'),
      'Mutfak dolabının kapakları değişecek.',
    );
    await tester.tap(find.byKey(const Key('sheet-service-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('direct-area-row')));
    await tester.pumpAndSettle();
    await fillSchedule(tester, 'Selçuklu');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('direct-submit-cta')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(created, isNotNull);
    expect(created!.targetProUserId, 101);
    expect(created!.isTargetedTo(101), isTrue);
    expect(created!.isTargetedTo(kDemoProUserId), isFalse);

    // Other verified pro (#2) MUST NOT receive Emre's (#101) private request.
    final List<Lead> otherProLeads = (await tester.runAsync(repo.proLeads))!;
    expect(
      otherProLeads.any((Lead l) => l.leadId == created!.leadId),
      isFalse,
      reason: '043 private request must never be opened to another pro',
    );
  });

  testWidgets('044→046→045→047→048 talep akışı ve özel talep koruması',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: RequestFormScreen(
            initialTitle: 'Dolap montajı',
            initialCategory: 'Mobilya Montaj',
            initialCity: 'Konya',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hizmet talebi oluştur'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byKey(const Key('general-service-tile')), findsOneWidget);
    expect(find.byKey(const Key('general-area-tile')), findsOneWidget);
    expect(find.byKey(const Key('general-schedule-tile')), findsOneWidget);
    expect(find.byKey(const Key('general-details-tile')), findsOneWidget);
    expect(find.byKey(const Key('general-photos-tile')), findsOneWidget);
    expect(find.byKey(const Key('general-budget-tile')), findsOneWidget);

    // 044 -> 046 Tarih ve saat
    await tester.tap(find.byKey(const Key('general-schedule-tile')));
    await tester.pumpAndSettle();
    expect(find.text('Tarih ve saat'), findsOneWidget);
    await tester.tap(find.byKey(const Key('schedule-confirm')));
    await tester.pumpAndSettle();

    // 044 -> 045 İşin fotoğrafları
    await tester.tap(find.byKey(const Key('general-photos-tile')));
    await tester.pumpAndSettle();
    expect(find.text('İşin fotoğrafları'), findsWidgets);
    await tester.tap(find.byKey(const Key('photos-done')));
    await tester.pumpAndSettle();

    // Eksik ayrıntı/bölge varken incelemeye geçiş doğrulanır (validasyon korunur)
    await tester.tap(find.byKey(const Key('request-review-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Talebini kontrol et'), findsNothing);

    await tester.tap(find.byKey(const Key('general-area-tile')));
    await tester.pumpAndSettle();
    await fillSchedule(tester, 'Selçuklu');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('general-details-tile')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Ayrıntılar'),
      'Mutfak dolap kapaklarının montajı yapılacak.',
    );
    await tester.tap(find.byKey(const Key('sheet-details-save')));
    await tester.pumpAndSettle();

    // 044 -> 047 Talebini kontrol et -> 048 Yanıt bekleniyor
    await tester.tap(find.byKey(const Key('request-review-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Talebini kontrol et'), findsOneWidget);
    expect(find.text('0 TL'), findsOneWidget);
    await tester.tap(find.byKey(const Key('request-review-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Yanıt bekleniyor'), findsOneWidget);
    expect(find.byKey(const Key('waiting-view-request')), findsOneWidget);
  });

  testWidgets(
      'T1H 043 demo kapalı: sabit Emre/101, Marangoz, Kimlik doğrulandı, dolap ve örnek iş sızmaz',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localSampleMediaProvider.overrideWithValue(false)],
        child: const MaterialApp(
          home: RequestFormScreen(targetProUserId: 101),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Emre'), findsNothing);
    expect(find.textContaining('Kimlik doğrulandı'), findsNothing);
    expect(find.textContaining('Marangoz'), findsNothing);
    expect(find.textContaining('Dolap'), findsNothing);
    expect(find.textContaining('Mutfak'), findsNothing);
    expect(find.textContaining('Selçuklu'), findsNothing);
    expect(find.textContaining('İki fotoğraf eklendi'), findsNothing);
    expect(find.byType(PosterImage), findsNothing);

    expect(find.text('Teklif al'), findsOneWidget);
    expect(find.text('Seçilen usta'), findsOneWidget);
    expect(find.text('Bu talebi yalnız seçtiğiniz usta görebilir.'),
        findsOneWidget);
    expect(find.text('Hizmet ve ayrıntılar'), findsOneWidget);
    expect(find.text('Hizmet bölgesi'), findsOneWidget);
    expect(find.text('Fotoğraf ekle'), findsOneWidget);
    expect(find.text('Talebi gönder'), findsOneWidget);
  });

  testWidgets(
      'T1I 043 router + profil: hedef kimlik eşleşirse rozet gösterilir; hedef değişmiş, doğrulamasız veya veri yoksa URL verified=1 ile bile gizlenir',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final Uri u = Uri.parse(
      const QuoteTarget(
        title: 'Boya',
        category: 'Boya & Badana',
        city: 'Ankara',
        proUserId: 205,
        handle: 'veli.boya',
        proName: 'Veli Ak',
      ).location,
    );
    expect(u.queryParameters.containsKey('verified'), isFalse);

    final ProviderContainer c = (await tester.runAsync(
      () => _signedInRouterContainer(
        social: _SyntheticSocialRepo(<String, ProProfile>{
          'veli.boya': const ProProfile(
            userId: 205,
            handle: 'veli.boya',
            displayName: 'Veli Ak',
            professionTitle: 'Boya & Badana',
            city: 'Ankara',
            isVerifiedPro: true,
            followersCount: 12,
            postsCount: 1,
            likesTotal: 10,
            isFollowing: false,
            isMe: false,
            posts: <FeedVideo>[],
          ),
          'unverified.usta': const ProProfile(
            userId: 206,
            handle: 'unverified.usta',
            displayName: 'Murat Demir',
            professionTitle: 'Tesisat',
            city: 'Konya',
            isVerifiedPro: false,
            followersCount: 4,
            postsCount: 0,
            likesTotal: 0,
            isFollowing: false,
            isMe: false,
            posts: <FeedVideo>[],
          ),
        }),
        feedItems: const <FeedVideo>[],
      ),
    ))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: Consumer(
          builder: (_, WidgetRef ref, __) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pump();

    // 1) Eşleşen güvenilir profil (URL'de verified yokken rozet gösterilir)
    c.read(routerProvider).go(u.toString());
    await tester.pumpAndSettle();
    expect(find.text('Veli’den teklif al'), findsOneWidget);
    expect(find.text('Veli Ak'), findsOneWidget);
    expect(find.text('Boya & Badana · Kimlik doğrulandı'), findsOneWidget);

    // 2) Hedef kimliği değişti / çelişti (proUserId=999 + handle=veli.boya + verified=1)
    c.read(routerProvider).go(
        '/requests/new?proUserId=999&handle=veli.boya&category=Boya+%26+Badana&verified=1');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kimlik doğrulandı'), findsNothing);
    expect(find.text('Veli Ak'), findsNothing);

    // 3) Güvenilir profil doğrulamasız (isVerifiedPro: false, URL verified=1)
    c.read(routerProvider).go(
        '/requests/new?proUserId=206&handle=unverified.usta&category=Tesisat&verified=1');
    await tester.pumpAndSettle();
    expect(find.text('Murat Demir'), findsOneWidget);
    expect(find.textContaining('Kimlik doğrulandı'), findsNothing);

    // 4) Hiç güvenilir veri yok (URL verified=1 tek başına rozet açmaz)
    c
        .read(routerProvider)
        .go('/requests/new?proUserId=888&handle=bilinmeyen.usta&verified=1');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kimlik doğrulandı'), findsNothing);
    expect(find.textContaining('Emre'), findsNothing);
  });

  testWidgets(
      'T1I 043 router + akış: gönderi/usta kimliği akışla eşleşirse rozet gösterilir, hedef değişirse gizlenir',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ProviderContainer c = (await tester.runAsync(
      () => _signedInRouterContainer(
        social: _SyntheticSocialRepo(const <String, ProProfile>{}),
        feedItems: const <FeedVideo>[
          FeedVideo(
            id: '55',
            videoUrl: '',
            proName: 'Can Usta',
            handle: 'can.usta',
            category: 'Elektrik',
            caption: 'Pano yenileme',
            city: 'Konya',
            rating: 4.9,
            likesCount: 25,
            verifiedKyc: true,
            proUserId: 305,
          ),
        ],
      ),
    ))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: Consumer(
          builder: (_, WidgetRef ref, __) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pump();

    // 1) Aynı usta kimliği + gönderi akışta doğrulanmış -> rozet gösterilir
    c.read(routerProvider).go(
        '/requests/new?proUserId=305&handle=can.usta&postId=55&category=Elektrik');
    await tester.pumpAndSettle();
    expect(find.text('Can Usta'), findsOneWidget);
    expect(find.text('Elektrik · Kimlik doğrulandı'), findsOneWidget);

    // 2) Gönderi aynı (postId=55) fakat hedef usta değişti (proUserId=404 + verified=1) -> gizlenir
    c.read(routerProvider).go(
        '/requests/new?proUserId=404&handle=can.usta&postId=55&category=Elektrik&verified=1');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kimlik doğrulandı'), findsNothing);
    expect(find.text('Can Usta'), findsNothing);
  });

  testWidgets(
      'T1H 044 demo kapalı: örnek iş, dolap, zaman ve bütçe sızmaz; eksik bilgi nötr boş alan',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localSampleMediaProvider.overrideWithValue(false)],
        child: const MaterialApp(home: RequestFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Dolap'), findsNothing);
    expect(find.textContaining('dolap'), findsNothing);
    expect(find.textContaining('Selçuklu'), findsNothing);
    expect(find.textContaining('Yarın'), findsNothing);
    expect(find.textContaining('2.000'), findsNothing);
    expect(find.textContaining('3.000'), findsNothing);
    expect(find.textContaining('Marangoz'), findsNothing);

    expect(find.text('Hizmet'), findsOneWidget);
    expect(find.text('Hizmet bölgesi'), findsOneWidget);
    expect(find.text('Ne zaman?'), findsOneWidget);
    expect(find.text('İşin ayrıntısı'), findsOneWidget);
    expect(find.text('İşin fotoğrafları'), findsOneWidget);
    expect(find.text('Bütçe · isteğe bağlı'), findsOneWidget);
  });

  testWidgets(
      'T1H 043–044 demo açıkken örnek Emre/dolap/bütçe/iş yalnız demoda gösterilir',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localSampleMediaProvider.overrideWithValue(true)],
        child: const MaterialApp(
          home: RequestFormScreen(
            targetProUserId: 101,
            targetProHandle: 'emre.marangoz',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Emre’den teklif al'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('Marangoz · Kimlik doğrulandı'), findsOneWidget);
    expect(find.text('Dolap montajı'), findsOneWidget);
    expect(find.text('Mutfak dolabının kapakları değişecek'), findsOneWidget);
    expect(find.text('Selçuklu, Konya'), findsOneWidget);
    expect(find.text('İki fotoğraf eklendi'), findsOneWidget);
    expect(find.byType(PosterImage), findsWidgets);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localSampleMediaProvider.overrideWithValue(true)],
        child: const MaterialApp(
          home: RequestFormScreen(
            initialTitle: 'Dolap montajı',
            initialCategory: 'Mobilya Montaj',
            initialCity: 'Konya',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hizmet talebi oluştur'), findsOneWidget);
    expect(find.text('Dolap montajı'), findsOneWidget);
    expect(find.text('Selçuklu, Konya'), findsOneWidget);
    expect(find.text('Yarın, 10.00 – 14.00'), findsOneWidget);
    expect(find.text('Üç dolap kapağı takılacak.'), findsOneWidget);
    expect(find.text('2 fotoğraf'), findsOneWidget);
    expect(find.text('2.000 – 3.000 TL'), findsOneWidget);
  });

  testWidgets(
      '049→051→053 ve 052→049 dönüşünde seçili teklif kimliği, usta ve tutar korunur; Onay boş açılır ve vazgeçilebilir',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offersRepositoryProvider.overrideWithValue(_TwoOfferRepo()),
        ],
        child: const MaterialApp(
          home: OffersScreen(leadId: 1, leadTitle: 'Dolap montajı'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    // T1J/T1K 049: başlık Teklifler, fazla sıralama şeridi filtreye taşındı, kart altındaki çift eylem kaldırıldı, altta yalnız Teklifi incele (doğrudan kabul yok).
    expect(find.text('Teklifler'), findsOneWidget);
    expect(find.byType(SegmentedButton<OfferSort>), findsNothing);
    expect(find.text('Ayrıntıyı incele'), findsNothing);
    expect(find.text('Profili ve işleri gör'), findsNothing);
    expect(find.text('Teklifi kabul et'), findsNothing);
    expect(find.byKey(const Key('offer-accept')), findsNothing);
    expect(find.byKey(const Key('offer-inspect')), findsOneWidget);

    // T1K: Fiyat sağ üstte isimle aynı satırda ve kartlar filtre menüsünden sıralanabilir.
    final Offset emreNamePos =
        tester.getTopLeft(find.text('Emre Yılmaz').first);
    final Offset emrePricePos =
        tester.getTopLeft(find.byKey(const Key('offer-card-price-501')));
    expect((emreNamePos.dy - emrePricePos.dy).abs(), lessThan(8.0));
    expect(emrePricePos.dx, greaterThan(emreNamePos.dx));

    await tester.tap(find.byKey(const Key('offers-filter-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sort-option-warranty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('sort-option-warranty')));
    await tester.pumpAndSettle();

    // T1K: Kart üzerindeki profil erişimi (avatar) ve ayrıntı erişimi korunur.
    expect(find.byKey(const Key('offer-card-profile-501')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Ayrıntıyı incele')),
      findsWidgets,
    );

    // Select alternative offer 502 (Burak Kaya, 2.750 TL) via 052 -> 049 return.
    await tester.scrollUntilVisible(
      find.byKey(const Key('offer-card-inspect-502')),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('offer-card-inspect-502')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offer-card-profile-502')), findsOneWidget);
    await tester.tap(find.byKey(const Key('offer-card-inspect-502')));
    await tester.pumpAndSettle();
    expect(find.text('Burak’ın teklifi'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('offer-detail-amount'))).data,
      '2.750 TL',
    );

    await tester.tap(find.byKey(const Key('offer-detail-return')));
    await tester.pumpAndSettle();

    // Back in 049: selected offer must remain Burak Kaya (2.750 TL).
    expect(find.textContaining('Burak Kaya'), findsWidgets);
    expect(
      tester.widget<Text>(find.byKey(const Key('accept-bar-price'))).data,
      contains('2.750,00'),
    );

    // 049 -> 051 preserves Burak Kaya & 2.750 TL.
    await tester.tap(find.byKey(const Key('offer-inspect')));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('offer-detail-amount'))).data,
      '2.750 TL',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('offer-detail-pro'))).data,
      contains('Burak Kaya'),
    );

    // 051 -> 053 Ödeme onayı: referans yüksekliğe yakın, ayrıntılar erişilebilir, boş açılır ve vazgeçilebilir.
    await tester.tap(find.byKey(const Key('offer-detail-checkout')));
    await tester.pumpAndSettle();
    expect(find.text('Ödeme onayı'), findsOneWidget);
    expect(find.textContaining('Burak Kaya'), findsWidgets);
    expect(find.textContaining('2.750,00'), findsWidgets);
    expect(find.text('Uzmana aktarılacak (%88)'), findsOneWidget);
    expect(find.text('Ustanomi hizmet bedeli (%12)'), findsOneWidget);
    final Size sheetSize =
        tester.getSize(find.byKey(const Key('checkout-consent-sheet')));
    expect(sheetSize.height, lessThanOrEqualTo(844 * 0.72),
        reason: '053 panel height stays close to ~68% reference proportion');

    final Checkbox cb1 =
        tester.widget<Checkbox>(find.byKey(const Key('consent-pre-info')));
    final Checkbox cb2 =
        tester.widget<Checkbox>(find.byKey(const Key('consent-contract')));
    expect(cb1.value, isFalse);
    expect(cb2.value, isFalse);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('checkout-confirm')))
          .onPressed,
      isNull,
    );

    await tester.ensureVisible(find.text('Vazgeç'));
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
  });

  testWidgets('050 Özel teklif → 051 Teklif ayrıntısı → 053 Onay korunumu',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final Offer special = _sampleOffer(
      offerId: 701,
      name: 'Emre Yılmaz',
      priceTl: 2500,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: OfferDetailScreen(
            offer: special,
            mode: OfferDetailMode.specialOffer,
            leadTitle: 'Dolap montajı',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Özel teklif'), findsOneWidget);
    expect(find.text('2.500 TL'), findsOneWidget);

    // 050 -> 051
    await tester.tap(find.byKey(const Key('special-offer-inspect')));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
    expect(find.textContaining('Emre Yılmaz'), findsWidgets);
    expect(find.text('2.500 TL'), findsOneWidget);

    // 051 -> 053 (empty initially, cancelable)
    await tester.tap(find.byKey(const Key('offer-detail-checkout')));
    await tester.pumpAndSettle();
    expect(find.text('Ödeme onayı'), findsOneWidget);
    expect(find.textContaining('Emre Yılmaz'), findsWidgets);
    expect(find.textContaining('2.500,00'), findsWidgets);
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('consent-pre-info'))).value,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('checkout-confirm')))
          .onPressed,
      isNull,
    );
    await tester.ensureVisible(find.text('Vazgeç'));
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
  });

  group('UST150 T1F: gerçek OffersScreen 050 özel teklif eşleştirmesi', () {
    const Lead targetedLead = Lead(
      leadId: 2,
      serviceTitle: 'Dolap montajı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Mutfak dolap kapakları',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      targetProUserId: 101,
      targetProHandle: 'emre.marangoz',
    );

    testWidgets(
        'ters sırada gelen listede yalnız hedef ustayı (Emre Yılmaz, 501, 2.500 TL) açar ve 051→053 korur',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final Offer foreignPro = _sampleOffer(
        offerId: 901,
        name: 'Burak Kaya',
        priceTl: 2750,
        handle: 'burak.mobilya',
        leadId: 2,
        proUserId: 105,
      );
      final Offer targetPro = _sampleOffer(
        offerId: 501,
        name: 'Emre Yılmaz',
        priceTl: 2500,
        handle: 'emre.marangoz',
        leadId: 2,
        proUserId: 101,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            leadsRepositoryProvider
                .overrideWithValue(_FixedLeadsRepo(<Lead>[targetedLead])),
            offersRepositoryProvider.overrideWithValue(
                _FixedOffersRepo(<Offer>[foreignPro, targetPro])),
          ],
          child: const MaterialApp(
            home: OffersScreen(leadId: 2, specialOnly: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT pick first element (Burak Kaya 2.750 TL).
      expect(find.text('Özel teklif'), findsOneWidget);
      expect(find.textContaining('Emre Yılmaz'), findsWidgets);
      expect(find.text('2.500 TL'), findsOneWidget);
      expect(find.textContaining('Burak Kaya'), findsNothing);
      expect(find.text('2.750 TL'), findsNothing);

      // 050 -> 051 -> 053 preserve offerId=501, pro & amount
      await tester.tap(find.byKey(const Key('special-offer-inspect')));
      await tester.pumpAndSettle();
      expect(find.text('Teklif ayrıntısı'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('offer-detail-pro'))).data,
        contains('Emre Yılmaz'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('offer-detail-amount'))).data,
        '2.500 TL',
      );

      await tester.tap(find.byKey(const Key('offer-detail-checkout')));
      await tester.pumpAndSettle();
      expect(find.text('Ödeme onayı'), findsOneWidget);
      expect(find.textContaining('Emre Yılmaz'), findsWidgets);
      expect(find.textContaining('2.500,00'), findsWidgets);
    });

    testWidgets(
        'yabancı usta veya yabancı talep teklifinde başka teklif göstermez; 051 ve 053 kapalı kalır',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final Offer wrongPro = _sampleOffer(
        offerId: 901,
        name: 'Burak Kaya',
        priceTl: 2750,
        handle: 'burak.mobilya',
        leadId: 2,
        proUserId: 105,
      );
      final Offer wrongLead = _sampleOffer(
        offerId: 902,
        name: 'Emre Yılmaz',
        priceTl: 2500,
        handle: 'emre.marangoz',
        leadId: 999,
        proUserId: 101,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            leadsRepositoryProvider
                .overrideWithValue(_FixedLeadsRepo(<Lead>[targetedLead])),
            offersRepositoryProvider.overrideWithValue(
                _FixedOffersRepo(<Offer>[wrongPro, wrongLead])),
          ],
          child: const MaterialApp(
            home: OffersScreen(leadId: 2, specialOnly: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Özel teklif bulunamadı'), findsOneWidget);
      expect(find.textContaining('Burak Kaya'), findsNothing);
      expect(find.text('2.750 TL'), findsNothing);
      expect(find.byKey(const Key('special-offer-inspect')), findsNothing);
      expect(find.byKey(const Key('offer-detail-checkout')), findsNothing);
      expect(find.byKey(const Key('offer-inspect')), findsNothing);
      expect(find.byKey(const Key('offer-accept')), findsNothing);
    });

    testWidgets(
        'hedef eksik (targetProUserId yok) ve URL specialOnly=true olsa bile teklif açmaz; 051/053 kapalı kalır',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const Lead openLeadWithoutTarget = Lead(
        leadId: 1,
        serviceTitle: 'Dolap montajı',
        category: 'Mobilya Montaj',
        city: 'Konya',
        details: 'Genel talep',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        targetProUserId: null,
      );
      final Offer offer1 = _sampleOffer(
        offerId: 501,
        name: 'Emre Yılmaz',
        priceTl: 2500,
        leadId: 1,
        proUserId: 101,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            leadsRepositoryProvider.overrideWithValue(
                _FixedLeadsRepo(<Lead>[openLeadWithoutTarget])),
            offersRepositoryProvider
                .overrideWithValue(_FixedOffersRepo(<Offer>[offer1])),
          ],
          child: const MaterialApp(
            home: OffersScreen(leadId: 1, specialOnly: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Özel teklif bulunamadı'), findsOneWidget);
      expect(find.textContaining('Emre Yılmaz'), findsNothing);
      expect(find.byKey(const Key('special-offer-inspect')), findsNothing);
      expect(find.byKey(const Key('offer-detail-checkout')), findsNothing);
      expect(find.byKey(const Key('offer-inspect')), findsNothing);
      expect(find.byKey(const Key('offer-accept')), findsNothing);
    });

    testWidgets(
        'aynı hedef için belirsiz çoklu teklif geldiğinde 050/051/053 açmaz',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final Offer dupA = _sampleOffer(
        offerId: 501,
        name: 'Emre Yılmaz',
        priceTl: 2500,
        leadId: 2,
        proUserId: 101,
      );
      final Offer dupB = _sampleOffer(
        offerId: 502,
        name: 'Emre Yılmaz',
        priceTl: 2600,
        leadId: 2,
        proUserId: 101,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            leadsRepositoryProvider
                .overrideWithValue(_FixedLeadsRepo(<Lead>[targetedLead])),
            offersRepositoryProvider
                .overrideWithValue(_FixedOffersRepo(<Offer>[dupA, dupB])),
          ],
          child: const MaterialApp(
            home: OffersScreen(leadId: 2, specialOnly: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Özel teklif bulunamadı'), findsOneWidget);
      expect(find.byKey(const Key('special-offer-inspect')), findsNothing);
      expect(find.byKey(const Key('offer-detail-checkout')), findsNothing);
    });
  });
}
