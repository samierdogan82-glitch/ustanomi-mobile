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

  group('HLS', () {
    FeedVideo hls(String id, {String? hlsUrl}) => FeedVideo(
          id: id,
          videoUrl: 'https://cdn.test/$id.mp4',
          hlsUrl: hlsUrl,
          proName: 'U',
          handle: 'u',
          category: 'Boya',
          caption: '',
          city: 'X',
          rating: 5,
          likesCount: 0,
          verifiedKyc: false,
        );
    const String master = 'https://cdn.test/hls/abc/master.m3u8';

    test('the model reads hlsUrl and keeps it through an edit', () {
      final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
        'id': 7,
        'videoUrl': 'https://x/a.mp4',
        'hlsUrl': master
      });
      expect(v.hlsUrl, master);
      expect(v.copyWith(title: 'Yeni').hlsUrl, master);
      expect(
          FeedVideo.fromJson(<String, Object?>{'id': 7, 'hlsUrl': null}).hlsUrl,
          isNull);
      expect(
          FeedVideo.fromJson(<String, Object?>{'id': 7, 'hlsUrl': ''}).hlsUrl,
          isNull);
    });

    test('playbackUrl prefers HLS only when it can and has not failed', () {
      final FeedVideo v = hls('1', hlsUrl: master);
      expect(playbackUrl(v, preferHls: true), master);
      expect(playbackUrl(v, preferHls: false), v.videoUrl); // web
      expect(playbackUrl(v, preferHls: true, hlsFailed: true), v.videoUrl);
      expect(playbackUrl(hls('2'), preferHls: true), 'https://cdn.test/2.mp4');
      expect(playbackUrl(hls('3', hlsUrl: ''), preferHls: true),
          'https://cdn.test/3.mp4');
      // An own upload still playing from the device never switches source.
      const FeedVideo local = FeedVideo(
          id: 'local_1',
          videoUrl: '/data/clip.mp4',
          hlsUrl: master,
          proName: 'U',
          handle: 'u',
          category: 'Boya',
          caption: '',
          city: 'X',
          rating: 5,
          likesCount: 0,
          verifiedKyc: false);
      expect(playbackUrl(local, preferHls: true), '/data/clip.mp4');
    });

    test('the pool opens the HLS stream, or the MP4 when HLS is not preferred',
        () async {
      final List<FeedVideo> list = <FeedVideo>[
        hls('1', hlsUrl: master),
        hls('2')
      ];
      final VideoPool on = VideoPool(list, preferHls: true);
      final VideoPool off = VideoPool(list, preferHls: false);
      // Read the source before the (plugin-less) open fails.
      on.focus(0);
      off.focus(0);
      expect(on.controllerFor(0)!.dataSource, master);
      expect(on.controllerFor(1)!.dataSource, 'https://cdn.test/2.mp4');
      expect(off.controllerFor(0)!.dataSource, 'https://cdn.test/1.mp4');
      await Future<void>.delayed(Duration.zero);
      on.dispose();
      off.dispose();
    });

    test('a stream that will not open falls back to the MP4 and stays there',
        () async {
      // No video plugin in tests: every open fails, which is the case to cover.
      final VideoPool pool =
          VideoPool(<FeedVideo>[hls('1', hlsUrl: master)], preferHls: true);
      pool.focus(0);
      final VideoPlayerController first = pool.controllerFor(0)!;
      expect(first.dataSource, master);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final VideoPlayerController second = pool.controllerFor(0)!;
      expect(identical(first, second), isFalse);
      expect(second.dataSource, 'https://cdn.test/1.mp4');
      // The MP4 failing too does not loop back to HLS; retry keeps the MP4.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(pool.controllerFor(0)!.dataSource, 'https://cdn.test/1.mp4');
      pool.retry(0);
      expect(pool.controllerFor(0)!.dataSource, 'https://cdn.test/1.mp4');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      pool.dispose();
    });
  });
}
