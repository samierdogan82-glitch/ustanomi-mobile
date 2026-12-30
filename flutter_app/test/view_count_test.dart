import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';

/// Records POST bodies; answers 200, or [status] when set.
class _Server implements HttpClientAdapter {
  _Server({this.status = 200});
  final int status;
  final List<Map<String, Object?>> posts = <Map<String, Object?>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method == 'POST') {
      posts
          .add((options.data as Map<Object?, Object?>).cast<String, Object?>());
    }
    final Object body = status == 200
        ? <String, Object?>{'status': 'ok', 'csrfToken': 't', 'counted': true}
        : <String, Object?>{'status': 'error', 'message': 'Çok fazla istek'};
    return ResponseBody.fromString(jsonEncode(body), status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

FeedRepository _repo(_Server s) => FeedRepository(ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = s));

void main() {
  group('FeedVideo.viewsCount', () {
    test('reads viewsCount / views_count', () {
      expect(
          FeedVideo.fromJson(<String, Object?>{'viewsCount': 1530}).viewsCount,
          1530);
      expect(
          FeedVideo.fromJson(<String, Object?>{'views_count': '7'}).viewsCount,
          7);
    });
    test('defaults to 0', () {
      expect(FeedVideo.fromJson(<String, Object?>{}).viewsCount, 0);
    });
  });

  group('ViewRecorder', () {
    test('posts record_view with the numeric id', () async {
      final _Server s = _Server();
      expect(await ViewRecorder(_repo(s)).record('42'), isTrue);
      expect(s.posts.single['action'], 'record_view');
      expect(s.posts.single['talentPostId'], 42);
    });

    test('sends each video once per session', () async {
      final _Server s = _Server();
      final ViewRecorder r = ViewRecorder(_repo(s));
      await r.record('42');
      expect(await r.record('42'), isFalse);
      await r.record('43');
      expect(s.posts.map((Map<String, Object?> p) => p['talentPostId']),
          <int>[42, 43]);
    });

    test('skips demo and local ids', () async {
      final _Server s = _Server();
      final ViewRecorder r = ViewRecorder(_repo(s));
      expect(await r.record('d1'), isFalse);
      expect(await r.record('local_123'), isFalse);
      expect(await r.record('0'), isFalse);
      expect(s.posts, isEmpty);
    });

    test('a server error is swallowed and not retried', () async {
      final _Server s = _Server(status: 429);
      final ViewRecorder r = ViewRecorder(_repo(s));
      expect(await r.record('42'), isTrue);
      expect(await r.record('42'), isFalse);
    });

    test('demo client sends nothing', () async {
      final ViewRecorder r = ViewRecorder(FeedRepository(ApiClient(Dio())));
      expect(await r.record('42'), isTrue);
    });
  });

  group('ViewWatch', () {
    testWidgets('counts a video after it stays on screen',
        (WidgetTester t) async {
      final List<String> seen = <String>[];
      final ViewWatch w = ViewWatch(seen.add)..show('1');
      await t.pump(kViewThreshold - const Duration(milliseconds: 1));
      expect(seen, isEmpty);
      await t.pump(const Duration(milliseconds: 1));
      expect(seen, <String>['1']);
      w.dispose();
    });

    testWidgets('a quick swipe does not count', (WidgetTester t) async {
      final List<String> seen = <String>[];
      final ViewWatch w = ViewWatch(seen.add)..show('1');
      await t.pump(const Duration(milliseconds: 500));
      w.show('2');
      await t.pump(kViewThreshold);
      expect(seen, <String>['2']);
      w.dispose();
    });

    testWidgets('hiding pauses; showing again restarts the wait',
        (WidgetTester t) async {
      final List<String> seen = <String>[];
      final ViewWatch w = ViewWatch(seen.add)..show('1');
      await t.pump(const Duration(milliseconds: 1500));
      w.setVisible(false);
      await t.pump(kViewThreshold * 2);
      expect(seen, isEmpty);
      w.setVisible(true);
      await t.pump(kViewThreshold);
      expect(seen, <String>['1']);
      w.dispose();
    });

    testWidgets('no video, no view; dispose cancels', (WidgetTester t) async {
      final List<String> seen = <String>[];
      final ViewWatch w = ViewWatch(seen.add)..show(null);
      await t.pump(kViewThreshold);
      w.show('3');
      w.dispose();
      await t.pump(kViewThreshold);
      expect(seen, isEmpty);
    });
  });

  group('watch time', () {
    test('recorder posts record_watch in milliseconds', () async {
      final _Server s = _Server();
      final ViewRecorder r = ViewRecorder(_repo(s));
      expect(await r.recordWatch('42', const Duration(milliseconds: 7300)),
          isTrue);
      expect(s.posts.single['action'], 'record_watch');
      expect(s.posts.single['talentPostId'], 42);
      expect(s.posts.single['watchedMs'], 7300);
    });

    test('demo ids and swipes are not sent; a longer watch is sent again',
        () async {
      final _Server s = _Server();
      final ViewRecorder r = ViewRecorder(_repo(s));
      expect(await r.recordWatch('d1', const Duration(seconds: 9)), isFalse);
      expect(
          await r.recordWatch('local_3', const Duration(seconds: 9)), isFalse);
      expect(await r.recordWatch('42', const Duration(milliseconds: 600)),
          isFalse);
      expect(s.posts, isEmpty);
      await r.recordWatch('42', const Duration(seconds: 3));
      await r.recordWatch('42', const Duration(seconds: 8));
      expect(s.posts.map((Map<String, Object?> p) => p['watchedMs']),
          <int>[3000, 8000]);
    });

    test('a refused report is dropped quietly', () async {
      final ViewRecorder r = ViewRecorder(_repo(_Server(status: 429)));
      expect(await r.recordWatch('42', const Duration(seconds: 5)), isTrue);
    });

    test('time on screen is reported when the video is left', () {
      DateTime now = DateTime(2026, 12, 3, 10);
      final List<(String, Duration)> out = <(String, Duration)>[];
      final ViewWatch w = ViewWatch((_) {},
          onWatched: (String id, Duration d) => out.add((id, d)),
          now: () => now)
        ..show('1');
      now = now.add(const Duration(seconds: 6));
      w.show('2');
      expect(out, <(String, Duration)>[('1', const Duration(seconds: 6))]);
      now = now.add(const Duration(seconds: 2));
      w.dispose();
      expect(out.last, ('2', const Duration(seconds: 2)));
    });

    test('hidden time does not count; each report is the total so far', () {
      DateTime now = DateTime(2026, 12, 3, 10);
      final List<(String, Duration)> out = <(String, Duration)>[];
      final ViewWatch w = ViewWatch((_) {},
          onWatched: (String id, Duration d) => out.add((id, d)),
          now: () => now)
        ..show('1');
      now = now.add(const Duration(seconds: 4));
      w.setVisible(false); // app hidden: report now, it may never come back
      expect(out, <(String, Duration)>[('1', const Duration(seconds: 4))]);
      now = now.add(const Duration(minutes: 5)); // in the background
      w.setVisible(true);
      now = now.add(const Duration(seconds: 3));
      w.show(null);
      expect(out.last, ('1', const Duration(seconds: 7)));
      w.dispose();
      expect(out, hasLength(2)); // nothing on screen: nothing more to report
    });

    test('showing the same video again keeps its running total', () {
      DateTime now = DateTime(2026, 12, 3, 10);
      final List<(String, Duration)> out = <(String, Duration)>[];
      final ViewWatch w = ViewWatch((_) {},
          onWatched: (String id, Duration d) => out.add((id, d)),
          now: () => now)
        ..show('1');
      now = now.add(const Duration(seconds: 2));
      w.show('1');
      expect(out, isEmpty);
      now = now.add(const Duration(seconds: 2));
      w.dispose();
      expect(out.single, ('1', const Duration(seconds: 4)));
    });
  });
}
