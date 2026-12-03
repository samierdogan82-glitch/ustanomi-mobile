import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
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
}) async {
  tester.view.physicalSize = Size(width, 844);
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
          onTogglePlay: () {},
          onToggleMute: () {},
        ),
      ),
    ),
  ));
  await tester.pump();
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
