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
  group('feed rail', () {
    testWidgets('keeps the four main actions and one "more" button',
        (WidgetTester tester) async {
      await _pumpPage(tester);
      for (final IconData icon in <IconData>[
        Icons.favorite_border,
        Icons.mode_comment_outlined,
        Icons.bookmark_border,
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

    testWidgets('"more" lists gift, sound and report',
        (WidgetTester tester) async {
      await _pumpPage(tester);
      await _openMore(tester);
      expect(find.widgetWithText(ListTile, 'Hediye'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Sesi kapat'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Şikâyet et'), findsOneWidget);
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
      await tester.tap(find.widgetWithText(ListTile, 'Şikâyet et'));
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
    expect(find.widgetWithText(ListTile, 'Şikâyet et'), findsNothing);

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
}
