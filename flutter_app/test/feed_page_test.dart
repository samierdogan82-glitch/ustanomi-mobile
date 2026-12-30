import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/feed/like_burst.dart';
import 'package:ustanomi_flutter/features/social/social_controller.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

void main() {
  testWidgets('double tap likes the video and plays the burst',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(overrides: [
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: FeedVideoPage(
            video: demoFeed.first,
            controller: null, // no native player in tests
            muted: false,
            onTogglePlay: () {},
            onToggleMute: () {},
          ),
        ),
      ),
    ));

    final Offset centre = tester.getCenter(find.byType(FeedVideoPage));
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(centre);
    await tester.pump(); // double-tap recognised, burst starts
    await tester.pump(const Duration(milliseconds: 150));

    expect(c.read(likedPostsProvider), contains(demoFeed.first.id));
    expect(find.byIcon(Icons.favorite),
        findsAtLeastNWidgets(LikeBurst.particles + 1),
        reason: 'burst hearts plus the filled rail heart');

    // Not pumpAndSettle: the "loading video" spinner never settles here.
    await tester.pump(const Duration(seconds: 2));
    // Burst gone, rail heart stays filled.
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });
}
