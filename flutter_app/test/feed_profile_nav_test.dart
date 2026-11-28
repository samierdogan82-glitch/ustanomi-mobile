import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

Widget _app() {
  final GoRouter router = GoRouter(routes: <RouteBase>[
    GoRoute(
      path: '/',
      builder: (_, __) => Scaffold(
        body: FeedVideoPage(
          video: demoFeed.first,
          controller: null,
          muted: false,
          onTogglePlay: () {},
          onToggleMute: () {},
        ),
      ),
    ),
    GoRoute(
      path: '/pro/:handle',
      builder: (_, GoRouterState s) =>
          Scaffold(body: Text('PROFILE ${s.pathParameters['handle']}')),
    ),
  ]);
  return ProviderScope(
    overrides: [
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  setUp(() {});

  for (final String what in <String>['avatar', 'handle']) {
    testWidgets('tapping the $what opens the pro profile',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app());
      await tester.pump();

      final Finder target = what == 'avatar'
          ? find.byType(CircleAvatar)
          : find.text('@${demoFeed.first.handle}');
      expect(target, findsOneWidget);
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('PROFILE ${demoFeed.first.handle}'), findsOneWidget);
    });
  }
}
