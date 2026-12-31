import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/feed/saved_screen.dart';
import 'package:ustanomi_flutter/features/gifts/post_gifts.dart';
import 'package:ustanomi_flutter/features/messages/inbox_badges.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

/// One feed page at [width] logical pixels, no native player.
Future<void> _pumpPage(
  WidgetTester tester, {
  double width = 390,
  bool muted = false,
  VoidCallback? onToggleMute,
  ThemeData? theme,
  FeedVideo? video,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ],
    child: MaterialApp(
      theme: theme,
      home: Scaffold(
        body: FeedVideoPage(
          video: video ?? demoFeed.first,
          controller: null,
          muted: muted,
          onTogglePlay: () {},
          onToggleMute: onToggleMute ?? () {},
        ),
      ),
    ),
  ));
  await tester.pump();
}

/// Not pumpAndSettle: the "loading video" spinner never settles.
Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

class _NoFeed extends FeedRepository {
  _NoFeed() : super(ApiClient(Dio()));

  @override
  Future<FeedPage> fetchPage(
          {FeedScope scope = FeedScope.forYou,
          String? cursor,
          String? tag}) async =>
      const FeedPage(<FeedVideo>[]);
}

void main() {
  testWidgets('UST-150 012 following tab shows Profili incele CTA',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: FeedVideoPage(
            video: demoFeed.first,
            controller: null,
            muted: false,
            isFollowingTab: true,
            onTogglePlay: () {},
            onToggleMute: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Profili incele'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsNothing);
  });

  group('feed rail', () {
    testWidgets('keeps the four main actions and one "more" button',
        (WidgetTester tester) async {
      await _pumpPage(tester);
      for (final IconData icon in <IconData>[
        Icons.favorite_border,
        Icons.mode_comment_outlined,
        Icons.star_border_rounded,
        Icons.reply,
        Icons.more_horiz,
      ]) {
        expect(find.byIcon(icon), findsOneWidget, reason: '$icon');
      }
      // Touch target of the new button.
      final Size more = tester.getSize(find.ancestor(
          of: find.byIcon(Icons.more_horiz),
          matching: find.byType(InkResponse)));
      expect(more.width, greaterThanOrEqualTo(48));
      expect(more.height, greaterThanOrEqualTo(48));

      // Moved into the sheet: gift, sound, report.
      expect(find.byIcon(Icons.card_giftcard_outlined), findsNothing);
      expect(find.byIcon(Icons.card_giftcard_rounded), findsNothing);
      expect(find.byIcon(Icons.volume_up), findsNothing);
      expect(find.byIcon(Icons.flag_outlined), findsNothing);
      expect(find.text('Ses'), findsNothing);
      expect(find.text('Şikâyet'), findsNothing);
    });

    testWidgets('"more" gates gifts and keeps sound and report',
        (WidgetTester tester) async {
      await _pumpPage(tester);
      await _openMore(tester);
      expect(find.text('Diğer işlemler'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Kaydet'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Paylaş'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'İlgilenmiyorum'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Kapat'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Hediye'),
          kGiftsEnabled ? findsOneWidget : findsNothing);
      expect(find.widgetWithText(ListTile, 'Sesi kapat'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Gönderiyi bildir'), findsOneWidget);
      // Someone else's post: no edit / delete.
      expect(find.widgetWithText(ListTile, 'Düzenle'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Sil'), findsNothing);
    });

    testWidgets('sound entry toggles mute and closes the sheet',
        (WidgetTester tester) async {
      int toggles = 0;
      await _pumpPage(tester, muted: true, onToggleMute: () => toggles++);
      await _openMore(tester);
      expect(find.widgetWithText(ListTile, 'Sesi aç'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Sesi aç'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(toggles, 1);
      expect(find.widgetWithText(ListTile, 'Sesi aç'), findsNothing);
    });

    testWidgets('report entry opens the report sheet',
        (WidgetTester tester) async {
      await _pumpPage(tester);
      await _openMore(tester);
      await tester
          .ensureVisible(find.widgetWithText(ListTile, 'Gönderiyi bildir'));
      await tester.tap(find.widgetWithText(ListTile, 'Gönderiyi bildir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.widgetWithText(FilledButton, 'Şikâyet et'), findsOneWidget);
    });
  });

  testWidgets('own post: "more" offers edit and delete, no report, no quote',
      (WidgetTester tester) async {
    // A not yet uploaded clip is always the viewer's own.
    await _pumpPage(tester,
        video: const FeedVideo(
            id: 'local_1',
            videoUrl: 'file:///clip.mp4',
            proName: 'Ben',
            handle: 'ben',
            category: 'Elektrik',
            caption: 'Deneme',
            city: 'İstanbul',
            rating: 0,
            likesCount: 0,
            verifiedKyc: false));
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsNothing);
    await _openMore(tester);
    expect(find.widgetWithText(ListTile, 'Düzenle'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Sil'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Sesi kapat'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Gönderiyi bildir'), findsNothing);

    await tester.tap(find.widgetWithText(ListTile, 'Sil'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Paylaşım silinsin mi?'), findsOneWidget);
  });

  group('"Teklif al"', () {
    for (final double width in <double>[320, 390]) {
      testWidgets('spans the text column at $width px, at least 48 high',
          (WidgetTester tester) async {
        await _pumpPage(tester, width: width);
        expect(tester.takeException(), isNull);
        final Size button =
            tester.getSize(find.widgetWithText(FilledButton, 'Teklif al'));
        expect(button.height, greaterThanOrEqualTo(48));
        // Screen minus the side padding and the rail: well past a pill.
        expect(button.width, greaterThan(width - 120));
      });
    }

    for (final Brightness brightness in Brightness.values) {
      testWidgets('renders in the ${brightness.name} theme',
          (WidgetTester tester) async {
        await _pumpPage(tester,
            theme: buildUstanomiTheme(brightness: brightness));
        await _openMore(tester);
        expect(tester.takeException(), isNull);
        expect(find.widgetWithText(ListTile, 'Sesi kapat'), findsOneWidget);
      });
    }
  });

  group('feed top bar', () {
    Future<void> pumpFeed(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GoRouter router = GoRouter(
        initialLocation: '/feed',
        routes: <RouteBase>[
          GoRoute(path: '/feed', builder: (_, __) => const FeedScreen()),
          GoRoute(
              path: '/explore', builder: (_, __) => const Text('explore-page')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        retry: (int retryCount, Object error) => null,
        overrides: [feedRepositoryProvider.overrideWithValue(_NoFeed())],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pump();
    }

    for (final double width in <double>[320, 390]) {
      testWidgets('search replaces the inbox badges at $width px',
          (WidgetTester tester) async {
        await pumpFeed(tester, width);
        expect(tester.takeException(), isNull);
        expect(find.byType(InboxBadges), findsNothing);
        final Finder search = find.byTooltip('Ara');
        expect(search, findsOneWidget);
        final Size size =
            tester.getSize(find.widgetWithIcon(IconButton, Icons.search));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        // Does not sit on top of the scope tabs. Only at 390: the test font
        // is a third wider than the real one, so 320 cannot tell.
        if (width >= 390) {
          expect(
              tester.getRect(search).left,
              greaterThanOrEqualTo(
                  tester.getRect(find.text('Senin için')).right));
        }
      });
    }

    testWidgets('search opens Keşfet', (WidgetTester tester) async {
      await pumpFeed(tester, 390);
      await tester.tap(find.byTooltip('Ara'));
      await tester.pumpAndSettle();
      expect(find.text('explore-page'), findsOneWidget);
    });
  });

  testWidgets('unverified video hides Teklif al and zero rating',
      (WidgetTester tester) async {
    await _pumpPage(
      tester,
      video: const FeedVideo(
        id: '99',
        videoUrl: 'https://x.test/v.mp4',
        proName: 'Yeni Uzman',
        handle: 'yeni_uzman',
        category: 'Tesisat',
        caption: 'Deneme videosu',
        city: 'Konya',
        rating: 0,
        likesCount: 0,
        verifiedKyc: false,
        proUserId: 99,
      ),
    );
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsNothing);
    expect(find.text('0.0'), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });

  testWidgets(
      'UST-150 011 localSampleMediaProvider renders local carpenter art',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
        localSampleMediaProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: FeedVideoPage(
            video: demoFeed.first,
            controller: null,
            muted: false,
            onTogglePlay: () {},
            onToggleMute: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('feed-local-sample-media')), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsOneWidget);
  });

  testWidgets('UST-150 019 grid viewer mode shows Ustayı gör CTA',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: FeedVideoPage(
            video: demoFeed.first,
            controller: null,
            muted: false,
            isGridViewer: true,
            onTogglePlay: () {},
            onToggleMute: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Ustayı gör'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('UST-150 020 Paylaş opens safe Gönderiyi paylaş sheet',
      (WidgetTester tester) async {
    await _pumpPage(tester);
    await tester.tap(find.byIcon(Icons.reply));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Gönderiyi paylaş'), findsOneWidget);
    expect(find.text('Bağlantıyı kopyala'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Vazgeç'), findsOneWidget);
  });

  testWidgets('UST-150 021 SavedScreen renders Kaydettiklerim and CTA',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        feedRepositoryProvider.overrideWithValue(_NoFeed()),
        localSampleMediaProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.light),
        home: const SavedScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Kaydettiklerim'), findsOneWidget);
    expect(find.text('İlham aldığın işleri daha sonra karşılaştır.'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Keşfetmeye dön'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('UST-150 012 Takip tab shows synthetic filled pro state',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        feedRepositoryProvider.overrideWithValue(_NoFeed()),
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
        localSampleMediaProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.light),
        home: const Scaffold(body: FeedScreen()),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Takip'));
    await tester.pump();
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Profili incele'), findsOneWidget);
    expect(find.byKey(const Key('feed-local-sample-media')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
