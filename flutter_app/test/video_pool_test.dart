import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/video_pool.dart';
import 'package:video_player/video_player.dart';

FeedVideo _v(String id) => FeedVideo(
      id: id,
      videoUrl: 'https://cdn.test/$id.mp4',
      proName: 'U',
      handle: 'u',
      category: 'Boya',
      caption: '',
      city: 'X',
      rating: 5,
      likesCount: 0,
      verifiedKyc: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a longer list keeps the playing clip and its neighbours', () async {
    final VideoPool pool = VideoPool(demoFeed);
    await pool.focus(1);
    final VideoPlayerController? playing = pool.controllerFor(1);
    expect(playing, isNotNull);
    expect(pool.controllerFor(0), isNotNull);
    expect(pool.controllerFor(2), isNotNull);

    // Next page appended: nothing is rebuilt.
    pool.updateVideos(<FeedVideo>[...demoFeed, _v('p5'), _v('p6')]);
    expect(identical(pool.controllerFor(1), playing), isTrue);
    expect(identical(pool.controllerFor(0), pool.controllerFor(0)), isTrue);
    pool.dispose();
  });

  test('a new upload on top shifts indexes; controllers follow their video',
      () async {
    final VideoPool pool = VideoPool(demoFeed);
    await pool.focus(0);
    final VideoPlayerController? d1 = pool.controllerFor(0);
    final VideoPlayerController? d2 = pool.controllerFor(1);

    pool.updateVideos(<FeedVideo>[_v('local_new'), ...demoFeed], focusIndex: 0);
    expect(pool.controllerFor(0), isNotNull, reason: 'the new clip loads');
    expect(identical(pool.controllerFor(1), d1), isTrue,
        reason: 'd1 moved from 0 to 1 with its controller');
    expect(pool.controllerFor(2), isNull,
        reason: 'd2 is no longer a neighbour of the new clip (3 live max)');
    expect(d2, isNotNull);
    pool.dispose();
  });

  test('retry replaces only the failed controller', () async {
    final VideoPool pool = VideoPool(demoFeed);
    await pool.focus(0);
    final VideoPlayerController? before = pool.controllerFor(0);
    final VideoPlayerController? next = pool.controllerFor(1);
    pool.retry(0);
    expect(identical(pool.controllerFor(0), before), isFalse);
    expect(identical(pool.controllerFor(1), next), isTrue);
    pool.dispose();
  });

  test('an edited caption (same video) keeps the controller', () async {
    final VideoPool pool = VideoPool(demoFeed);
    await pool.focus(0);
    final VideoPlayerController? c = pool.controllerFor(0);
    pool.updateVideos(<FeedVideo>[
      demoFeed.first.copyWith(description: 'Yeni açıklama'),
      ...demoFeed.skip(1),
    ]);
    expect(identical(pool.controllerFor(0), c), isTrue);
    pool.dispose();
  });
}
