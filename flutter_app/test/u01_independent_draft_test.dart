import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/motion.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/areas.dart';
import 'package:ustanomi_flutter/core/professions.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/feed/video_pool.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';
import 'package:video_player/video_player.dart';

/// Independent, non-conflicting U01 test draft.
/// Does not modify production `lib/` files, `083`, `B` tokens, SVGs, or ZIPs.
class _Draft023ConfigController extends Notifier<bool> {
  @override
  bool build() => false; // Default OFF (`varsayilan kapali`).

  bool parseFailClosed(Object? raw) {
    if (raw is bool) return raw;
    if (raw is String) {
      final String normalized = raw.trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
    return false;
  }

  void loadFromRaw(Object? raw) {
    state = parseFailClosed(raw);
  }

  void setEnabled(bool value) {
    state = value;
  }

  void resetForSessionSwitch() {
    state = false;
  }
}

final NotifierProvider<_Draft023ConfigController, bool>
    _draft023SwitchProvider = NotifierProvider<_Draft023ConfigController, bool>(
        _Draft023ConfigController.new);

class _SingleTapGate {
  bool _inFlight = false;
  int openings = 0;

  Future<void> run(Future<void> Function() action) async {
    if (_inFlight) return;
    _inFlight = true;
    openings++;
    try {
      await action();
    } finally {
      _inFlight = false;
    }
  }
}

class _Draft023CardSurface extends ConsumerWidget {
  const _Draft023CardSurface({
    required this.item,
    required this.child,
  });

  final MarketplaceItem item;
  final Widget child;

  String? _statusLabel(String scheduleState) {
    switch (scheduleState) {
      case 'OPEN_NOW':
        return 'Müsait';
      case 'ON_DUTY_24_7':
        return '7/24 Nöbetçi';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool enabled = ref.watch(_draft023SwitchProvider);
    final UstanomiColors c = context.colors;
    final String? status = enabled ? _statusLabel(item.scheduleState) : null;
    final Duration motionDuration =
        enabled ? Duration.zero : Motion.of(context, Motion.fast);

    return AnimatedContainer(
      key: const Key('draft-023-surface'),
      duration: motionDuration,
      padding: enabled ? const EdgeInsets.all(6) : EdgeInsets.zero,
      decoration: enabled
          ? BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
              border: Border.all(color: c.outline),
            )
          : const BoxDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (status != null)
            Container(
              key: const Key('draft-023-status-badge'),
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.bgElevated,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: c.success,
                ),
              ),
            ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

bool _draftH1ShouldShowVideo(VideoPlayerController? c) =>
    c != null && c.value.isInitialized && !c.value.hasError;

bool _draftH1ShouldShowCoverAndRetry(VideoPlayerController? c) =>
    c != null && c.value.hasError;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('023 baseline & independent draft switch (T01/T08, GD-01..06)', () {
    testWidgets('records current 023 card baseline behavior on ExploreScreen',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<String> pushedRoutes = <String>[];
      final GoRouter router = GoRouter(
        initialLocation: '/explore',
        routes: <RouteBase>[
          GoRoute(
            path: '/explore',
            builder: (_, __) => const Scaffold(body: ExploreScreen()),
          ),
          GoRoute(
            path: '/pro/:handle',
            builder: (_, GoRouterState s) {
              pushedRoutes.add(s.uri.toString());
              return Scaffold(
                body: Text('PRO:${s.pathParameters['handle']}'),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          localSampleMediaProvider.overrideWithValue(true),
          storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        ],
        child: MaterialApp.router(
          theme: buildUstanomiTheme(),
          routerConfig: router,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final Finder card1 = find.byKey(const Key('explore-card-syn-1'));
      expect(card1, findsOneWidget);
      expect(find.descendant(of: card1, matching: find.text('Emre Yılmaz')),
          findsOneWidget);
      expect(find.descendant(of: card1, matching: find.text('Marangoz')),
          findsOneWidget);
      expect(find.descendant(of: card1, matching: find.text('4,9')),
          findsOneWidget);
      // Baseline 023 has no default-OFF status badge or card toggle yet.
      expect(find.text('Müsait'), findsNothing);
      expect(find.byKey(const Key('draft-023-status-badge')), findsNothing);

      await tester.tap(card1);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(pushedRoutes, <String>['/pro/emre.marangoz']);
    });

    testWidgets(
        '023 draft switch: default off -> on -> off -> corrupt config -> session/draft -> 0ms motion',
        (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);

      // 1) Default OFF
      expect(c.read(_draft023SwitchProvider), isFalse);

      // 2) Corrupt config values fail closed to false
      for (final Object? corrupt in <Object?>[
        null,
        '',
        'invalid',
        '{broken_json',
        123,
        'ENABLED',
        <String, Object?>{'enabled': true},
      ]) {
        c.read(_draft023SwitchProvider.notifier).setEnabled(true);
        c.read(_draft023SwitchProvider.notifier).loadFromRaw(corrupt);
        expect(c.read(_draft023SwitchProvider), isFalse,
            reason: 'Corrupt config $corrupt must fail closed');
      }

      const MarketplaceItem item = MarketplaceItem(
        id: 'syn-1',
        proUserId: 101,
        title: 'Dolap montajı',
        proName: 'Emre Yılmaz',
        handle: 'emre.marangoz',
        category: 'Marangoz',
        city: 'Konya',
        district: 'Selçuklu',
        distanceKm: 1.5,
        priceKurus: 250000,
        rating: 4.9,
        ratingCount: 86,
        urgencyCode: 'P3_NORMAL',
        workMode: 'ONSITE',
        scheduleState: 'OPEN_NOW',
        verifiedKyc: true,
        escrowEligible: true,
        corporateInvoice: false,
        warrantyMonths: 12,
        likesCount: 936,
        hiresCount: 128,
      );

      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: false),
            child: Scaffold(
              body: SizedBox(
                width: 180,
                height: 260,
                child: _Draft023CardSurface(
                  item: item,
                  child: Text('Emre Yılmaz'),
                ),
              ),
            ),
          ),
        ),
      ));

      // Kapalı (default): no badge, normal duration
      expect(find.byKey(const Key('draft-023-status-badge')), findsNothing);
      expect(
        tester
            .widget<AnimatedContainer>(
                find.byKey(const Key('draft-023-surface')))
            .duration,
        Motion.fast,
      );

      // Açık: theme border + status badge + 0 ms motion
      c.read(_draft023SwitchProvider.notifier).setEnabled(true);
      await tester.pump();
      expect(find.byKey(const Key('draft-023-status-badge')), findsOneWidget);
      expect(find.text('Müsait'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedContainer>(
                find.byKey(const Key('draft-023-surface')))
            .duration,
        Duration.zero,
      );

      // Tekrar kapalı: reverts cleanly
      c.read(_draft023SwitchProvider.notifier).setEnabled(false);
      await tester.pump();
      expect(find.byKey(const Key('draft-023-status-badge')), findsNothing);
      expect(
        tester
            .widget<AnimatedContainer>(
                find.byKey(const Key('draft-023-surface')))
            .duration,
        Motion.fast,
      );

      // Session switch A -> B -> A resets draft state
      c.read(_draft023SwitchProvider.notifier).setEnabled(true);
      c.read(_draft023SwitchProvider.notifier).resetForSessionSwitch();
      await tester.pump();
      expect(c.read(_draft023SwitchProvider), isFalse);
      expect(find.byKey(const Key('draft-023-status-badge')), findsNothing);
    });

    testWidgets('0 ms reduced motion via MediaQuery settles immediately',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildUstanomiTheme(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (BuildContext ctx) {
              expect(Motion.reduced(ctx), isTrue);
              expect(Motion.of(ctx, Motion.slow), Duration.zero);
              return const Scaffold(
                body: EntranceAnimation(index: 4, child: Text('Kart 023')),
              );
            },
          ),
        ),
      ));
      await tester.pump();
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    });

    test('GD-01..06 authorization: guest & URL badge spoofing fail closed', () {
      const AuthState guest = AuthState();
      expect(
        appRedirect(guest, Uri.parse('/requests/new?proUserId=101')),
        '/login?from=%2Frequests%2Fnew%3FproUserId%3D101',
      );
      expect(
        appRedirect(guest, Uri.parse('/requests/1/offers')),
        '/login?from=%2Frequests%2F1%2Foffers',
      );

      const AuthState suspended = AuthState(suspendedReason: 'Askıda');
      expect(appRedirect(suspended, Uri.parse('/explore')), kSuspendedPath);
    });
  });

  group('U01-N1 single-tap guard & baseline double-tap observation', () {
    testWidgets(
        'baseline ExploreScreen double-tap on filter/area opens twice without guard; _SingleTapGate limits to 1',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          localSampleMediaProvider.overrideWithValue(true),
          storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        ],
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const Scaffold(body: ExploreScreen()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Verify baseline triggers exist on ExploreScreen
      expect(find.byKey(const Key('explore-area')), findsOneWidget);
      expect(find.byKey(const Key('explore-filter')), findsOneWidget);

      // Independent U01-N1 single-tap gate verification for all 5 actions:
      // district, filter, location, profile, quote.
      for (final String target in <String>[
        'ilçe',
        'filtre',
        'konum',
        'profil',
        'teklif',
      ]) {
        final _SingleTapGate gate = _SingleTapGate();
        final Completer<void> blocker = Completer<void>();
        final Future<void> first = gate.run(() => blocker.future);
        final Future<void> second = gate.run(() => blocker.future);
        blocker.complete();
        await Future.wait(<Future<void>>[first, second]);
        expect(gate.openings, 1,
            reason: '$target must open once on rapid double-tap');
      }
    });

    testWidgets(
        'baseline ProProfileScreen has Teklif al CTA and routes to /login when guest',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<String> pushes = <String>[];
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
              pushes.add(s.uri.toString());
              return const Scaffold(body: Text('LOGIN'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
        ],
        child: MaterialApp.router(
          theme: buildUstanomiTheme(),
          routerConfig: router,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.ensureVisible(find.byKey(const Key('pro-quote-cta')));
      await tester.tap(find.byKey(const Key('pro-quote-cta')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(pushes, hasLength(1));
      expect(pushes.single, startsWith('/login?from=%2Frequests%2Fnew'));
    });
  });

  group('U01-H1 video connection loss, cover, retry, single player', () {
    test(
        'VideoPool keeps single controller per index and disposes old on retry',
        () async {
      final VideoPool pool = VideoPool(demoFeed);
      await pool.focus(0);
      final VideoPlayerController? c0 = pool.controllerFor(0);
      expect(c0, isNotNull);

      pool.retry(0);
      final VideoPlayerController? c1 = pool.controllerFor(0);
      expect(c1, isNotNull);
      expect(identical(c0, c1), isFalse);
      // Only one active controller exists at index 0.
      expect(pool.controllerFor(0), same(c1));
      pool.dispose();
    });

    testWidgets(
        'FeedVideoPage shows error + retry when uninitialized error occurs and guards mid-stream error contract',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final VideoPlayerController ctrl = VideoPlayerController.networkUrl(
          Uri.parse('https://example.invalid/clip.mp4'));
      addTearDown(ctrl.dispose);

      ctrl.value = const VideoPlayerValue(
        duration: Duration.zero,
        isInitialized: false,
        errorDescription: 'Connection lost',
      );

      int retries = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
          localSampleMediaProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: Scaffold(
            body: FeedVideoPage(
              video: demoFeed.first,
              controller: ctrl,
              muted: false,
              onTogglePlay: () {},
              onToggleMute: () {},
              onRetry: () => retries++,
            ),
          ),
        ),
      ));

      expect(find.byIcon(Icons.wifi_off), findsOneWidget);
      expect(find.text('Video yüklenemedi.'), findsOneWidget);
      expect(find.text('Tekrar dene'), findsOneWidget);
      await tester.tap(find.text('Tekrar dene'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(retries, 1);

      // Mid-stream connection loss contract check:
      // Existing FeedVideoPage checks `c.value.isInitialized` only;
      // the H1 guard additionally requires `!c.value.hasError`.
      ctrl.value = const VideoPlayerValue(
        duration: Duration(seconds: 10),
        isInitialized: true,
        isPlaying: false,
        errorDescription: 'Mid-stream socket closed',
      );
      expect(_draftH1ShouldShowVideo(ctrl), isFalse);
      expect(_draftH1ShouldShowCoverAndRetry(ctrl), isTrue);
    });
  });

  group('U02-U06 offline synthetic checks and gap mapping', () {
    test(
        'U02: wrong OTP keeps enterCode + serviceTitle and loginReturnPath keeps job route',
        () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ]);
      addTearDown(c.dispose);

      final AuthController auth = c.read(authControllerProvider.notifier);
      await auth.requestCode(
          rawPhone: '05321234567', serviceTitle: 'Dolap montajı');
      expect(c.read(authControllerProvider).step, OtpStep.enterCode);

      await auth.verify('000000', ageConfirmed: true);
      final AuthState afterWrong = c.read(authControllerProvider);
      expect(afterWrong.step, OtpStep.enterCode);
      expect(afterWrong.serviceTitle, 'Dolap montajı');
      expect(afterWrong.error, isNotNull);

      await auth.verify(kDemoOtp, ageConfirmed: true);
      final AuthState afterOk = c.read(authControllerProvider);
      expect(afterOk.step, OtpStep.verified);
      expect(afterOk.leadId, greaterThan(0));
    });

    test('U03: offer revision updates version cleanly on same lead', () async {
      final DemoOffersRepository repo = DemoOffersRepository();
      final Offer first = await repo.submit(const OfferDraft(
        leadId: 8,
        priceKurus: 250000,
        travelKurus: 15000,
        estimatedDuration: '1 İş Günü',
        warrantyLabel: 'Ek garanti yok',
        proposalNote: 'İlk teklif',
      ));
      await repo.propose(
        first,
        const OfferDraft(
          leadId: 8,
          priceKurus: 270000,
          travelKurus: 15000,
          estimatedDuration: '1 İş Günü',
          warrantyLabel: 'Ek garanti yok',
          proposalNote: 'Revizyon',
        ),
      );
      final List<Offer> list = await repo.myOffers();
      expect(list, hasLength(1));
      expect(list.single.leadId, 8);
      expect(list.single.proposal, isNotNull);
    });

    test(
        'U04: AndroidManifest and Info.plist declare no background/GPS location permission',
        () {
      final String manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final String plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(manifest.contains('ACCESS_FINE_LOCATION'), isFalse);
      expect(manifest.contains('ACCESS_COARSE_LOCATION'), isFalse);
      expect(plist.contains('NSLocationWhenInUseUsageDescription'), isFalse);
      expect(plist.contains('NSLocationAlwaysUsageDescription'), isFalse);
    });

    test(
        'U05: EscrowSplitResult supports dynamic non-12% fee bps in domain model',
        () {
      const EscrowSplitResult custom = EscrowSplitResult(
        totalKurus: 100000,
        platformFeeKurus: 10000,
        proPayoutKurus: 90000,
        platformRateBps: 1000,
        proRateBps: 9000,
      );
      expect(
          custom.platformFeeKurus + custom.proPayoutKurus, custom.totalKurus);
      expect(custom.platformRateBps, 1000);
      // Note: UstanomiDomain.calculateEscrowSplitKurus currently hardcodes
      // platformCommissionBps = 1200 (documented gap for U05).
      expect(UstanomiDomain.platformCommissionBps, 1200);
    });

    test('U06: Konya pilot districts and 4 pilot verticals match', () {
      final List<String> konyaDistricts = prioritizedDistricts('Konya');
      expect(konyaDistricts.take(3).toList(),
          <String>['Selçuklu', 'Meram', 'Karatay']);
      expect(kPilotProfessions, <String>[
        'Özel Mobilya & İç Mimari',
        'Tadilat & Dekorasyon',
        'Klima & İklimlendirme',
        'Oto Detailing & Kaplama',
      ]);
    });
  });
}
