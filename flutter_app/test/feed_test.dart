import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';

/// Server double for talent_feed.php: one canned status + body per instance.
class _FeedServer implements HttpClientAdapter {
  _FeedServer(this.status, this.body);
  final int status;
  final Object? body;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls++;
    return ResponseBody.fromString(jsonEncode(body), status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

/// Records each request's query; answers with pages keyed by cursor.
class _PagedServer implements HttpClientAdapter {
  _PagedServer(this.pages);
  final Map<String?, Map<String, Object?>> pages;
  final List<Map<String, dynamic>> queries = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    queries.add(options.queryParameters);
    return ResponseBody.fromString(
        jsonEncode(pages[options.queryParameters['cursor'] as String?]), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _page(List<int> ids, {String? next}) => <String, Object?>{
      'status': 'ok',
      'talents': <Object?>[
        for (final int id in ids)
          <String, Object?>{'id': id, 'videoUrl': 'https://cdn/$id.mp4'},
      ],
      'nextCursor': next,
    };

FeedRepository _configured(HttpClientAdapter server) => FeedRepository(
    ApiClient(Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = server));

/// Serves [remote] for every scope and page.
class _FakeFeedRepository extends FeedRepository {
  _FakeFeedRepository(this.remote) : super(ApiClient(Dio()));
  final Future<List<FeedVideo>> Function() remote;

  @override
  Future<FeedPage> fetchPage(
          {FeedScope scope = FeedScope.forYou,
          String? cursor,
          String? tag}) async =>
      FeedPage(await remote());
}

Future<void> _pumpFeed(
    WidgetTester tester, Future<List<FeedVideo>> Function() remote) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(ProviderScope(
    // No automatic retry: the test wants the error state, not a pending timer.
    retry: (int retryCount, Object error) => null,
    overrides: [
      feedRepositoryProvider.overrideWithValue(_FakeFeedRepository(remote)),
    ],
    child: const MaterialApp(home: FeedScreen()),
  ));
}

void main() {
  group('formatCompactCount', () {
    test('keeps small numbers', () => expect(formatCompactCount(980), '980'));
    test('thousands use B with comma',
        () => expect(formatCompactCount(1240), '1,2B'));
    test('drops trailing ,0', () => expect(formatCompactCount(3000), '3B'));
    test('millions use M', () => expect(formatCompactCount(2300000), '2,3M'));
  });

  group('FeedVideo.fromJson', () {
    test('reads snake_case backend keys', () {
      final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
        'id': 7,
        'video_url': 'https://x/y.mp4',
        'pro_name': 'Usta Can',
        'likes_count': '42',
        'rating': 4.5,
        'verified_kyc': 1,
      });
      expect(v.id, '7');
      expect(v.videoUrl, 'https://x/y.mp4');
      expect(v.proName, 'Usta Can');
      expect(v.likesCount, 42);
      expect(v.rating, 4.5);
      expect(v.verifiedKyc, isTrue);
    });

    test('falls back on missing fields', () {
      final FeedVideo v = FeedVideo.fromJson(<String, Object?>{});
      expect(v.proName, 'Uzman');
      expect(v.likesCount, 0);
      expect(v.verifiedKyc, isFalse);
      expect(v.posterUrl, isNull, reason: 'empty poster is null, not ""');
    });

    test('reads the poster url', () {
      final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
        'videoUrl': 'https://x/y.mp4',
        'posterUrl': 'https://x/p.jpg',
      });
      expect(v.posterUrl, 'https://x/p.jpg');
    });
  });

  group('ApiClient.unwrapEnvelope', () {
    test('returns data of success envelope', () {
      expect(
        ApiClient.unwrapEnvelope(<String, Object?>{
          'status': 'success',
          'data': <int>[1]
        }, 200),
        <int>[1],
      );
    });

    test('returns legacy body without data key', () {
      final Object? r = ApiClient.unwrapEnvelope(
          <String, Object?>{'status': 'ok', 'talents': <int>[]}, 200);
      expect(r, isA<Map<Object?, Object?>>());
    });

    test('throws on error envelope', () {
      expect(
        () => ApiClient.unwrapEnvelope(
            <String, Object?>{'status': 'error', 'message': 'yok'}, 404),
        throwsA(isA<ApiException>()),
      );
    });
  });

  test('FeedVideo.fromJson reads talent_feed.php camelCase shape', () {
    final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
      'id': 9,
      'proHandle': '@ali_tesisat',
      'clusterCode': 'HOME_TECH',
      'skillTitle': 'Kombi bakımı',
      'description': '',
      'likesCount': 12,
      'videoUrl': 'https://cdn/x.mp4',
    });
    expect(v.handle, 'ali_tesisat');
    expect(v.proName, 'ali_tesisat');
    expect(v.category, 'Ev');
    expect(v.caption, 'Kombi bakımı');
    expect(v.likesCount, 12);
  });

  group('FeedRepository.fetchFeed', () {
    test('unconfigured client serves the demo feed', () async {
      final FeedRepository repo = FeedRepository(ApiClient(Dio()));
      expect(await repo.fetchFeed(), demoFeed);
    });

    test('configured client surfaces a server error, no demo fallback',
        () async {
      final _FeedServer server = _FeedServer(500, <String, Object?>{
        'status': 'error',
        'message': 'Veritabanı hatası',
      });
      await expectLater(
          _configured(server).fetchFeed(), throwsA(isA<ApiException>()));
      expect(server.calls, 1);
    });

    test('configured client keeps an empty server list empty', () async {
      final _FeedServer server = _FeedServer(200, <String, Object?>{
        'status': 'ok',
        'talents': <Object?>[],
      });
      expect(await _configured(server).fetchFeed(), isEmpty);
    });

    test('configured client rejects an unexpected shape', () async {
      final _FeedServer server =
          _FeedServer(200, <String, Object?>{'status': 'ok', 'talents': 'x'});
      await expectLater(
          _configured(server).fetchFeed(), throwsA(isA<ApiException>()));
    });

    test('configured client parses items and drops ones without video',
        () async {
      final _FeedServer server = _FeedServer(200, <String, Object?>{
        'status': 'ok',
        'data': <String, Object?>{
          'items': <Object?>[
            <String, Object?>{'id': 1, 'videoUrl': 'https://cdn/a.mp4'},
            <String, Object?>{'id': 2, 'videoUrl': ''},
          ],
        },
      });
      final List<FeedVideo> videos = await _configured(server).fetchFeed();
      expect(videos.map((FeedVideo v) => v.id), <String>['1']);
    });
  });

  group('FeedRepository.fetchPage', () {
    test('first "Senin için" page sends no scope or cursor', () async {
      final _PagedServer server = _PagedServer(<String?, Map<String, Object?>>{
        null: _page(<int>[1])
      });
      final FeedPage p = await _configured(server).fetchPage();
      expect(server.queries.single, isEmpty);
      expect(p.items.map((FeedVideo v) => v.id), <String>['1']);
      expect(p.hasMore, isFalse);
    });

    test('"Takip" sends scope=following and passes the cursor', () async {
      final _PagedServer server = _PagedServer(<String?, Map<String, Object?>>{
        '20': _page(<int>[5], next: '40'),
      });
      final FeedPage p = await _configured(server)
          .fetchPage(scope: FeedScope.following, cursor: '20');
      expect(server.queries.single,
          <String, dynamic>{'scope': 'following', 'cursor': '20'});
      expect(p.nextCursor, '40');
    });

    test('demo has no follow graph: "Takip" is empty', () async {
      final FeedRepository repo = FeedRepository(ApiClient(Dio()));
      expect((await repo.fetchPage(scope: FeedScope.following)).items, isEmpty);
      expect((await repo.fetchPage()).items, demoFeed);
    });
  });

  group('FeedController.loadMore', () {
    ProviderContainer container(_PagedServer server) {
      final ProviderContainer c = ProviderContainer(overrides: [
        feedRepositoryProvider.overrideWithValue(_configured(server)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('appends the next page, skips repeats, stops at the last page',
        () async {
      final _PagedServer server = _PagedServer(<String?, Map<String, Object?>>{
        null: _page(<int>[1, 2], next: '2'),
        // Trending moved: 2 shows up again on the next page.
        '2': _page(<int>[2, 3]),
      });
      final ProviderContainer c = container(server);
      final FeedController ctl =
          c.read(remoteFeedProvider(FeedScope.forYou).notifier);
      await c.read(remoteFeedProvider(FeedScope.forYou).future);

      await ctl.loadMore();
      final FeedPage p = c.read(remoteFeedProvider(FeedScope.forYou)).value!;
      expect(p.items.map((FeedVideo v) => v.id), <String>['1', '2', '3']);
      expect(p.hasMore, isFalse);

      await ctl.loadMore();
      expect(server.queries.length, 2, reason: 'no request after last page');
    });

    test('concurrent calls fetch a page once', () async {
      final _PagedServer server = _PagedServer(<String?, Map<String, Object?>>{
        null: _page(<int>[1], next: '1'),
        '1': _page(<int>[2], next: '2'),
      });
      final ProviderContainer c = container(server);
      await c.read(remoteFeedProvider(FeedScope.forYou).future);
      final FeedController ctl =
          c.read(remoteFeedProvider(FeedScope.forYou).notifier);
      await Future.wait(<Future<void>>[ctl.loadMore(), ctl.loadMore()]);
      expect(server.queries.length, 2);
    });
  });

  group('FeedScreen tabs', () {
    testWidgets('shows "Takip" and "Senin için"', (WidgetTester tester) async {
      await _pumpFeed(tester, () async => <FeedVideo>[]);
      await tester.pump();
      expect(find.text('Takip'), findsOneWidget);
      expect(find.text('Senin için'), findsOneWidget);
    });

    testWidgets('"Takip" asks a signed-out user to sign in',
        (WidgetTester tester) async {
      await _pumpFeed(tester, () async => <FeedVideo>[]);
      await tester.pump();
      await tester.tap(find.text('Takip'));
      await tester.pump();
      expect(find.text('Giriş yap'), findsOneWidget);
      expect(find.text('Henüz video yok.'), findsNothing);
    });
  });

  group('FeedScreen states', () {
    testWidgets('error shows "Akış yüklenemedi" with retry',
        (WidgetTester tester) async {
      await _pumpFeed(tester, () async => throw ApiException('Sunucu hatası'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Akış yüklenemedi.'), findsOneWidget);
      expect(find.text('Tekrar dene'), findsOneWidget);
      expect(find.text('@${demoFeed.first.handle}'), findsNothing,
          reason: 'a failed live feed must not show demo pros');
    });

    testWidgets('empty server list shows the empty state',
        (WidgetTester tester) async {
      await _pumpFeed(tester, () async => <FeedVideo>[]);
      await tester.pump();
      expect(find.text('Henüz video yok.'), findsOneWidget);
      expect(find.text('Tekrar dene'), findsNothing);
    });
  });
}
