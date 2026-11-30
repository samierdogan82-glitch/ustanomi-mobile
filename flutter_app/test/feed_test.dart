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

FeedRepository _configured(_FeedServer server) => FeedRepository(ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = server));

Future<void> _pumpFeed(
    WidgetTester tester, Future<List<FeedVideo>> Function() remote) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(ProviderScope(
    // No automatic retry: the test wants the error state, not a pending timer.
    retry: (int retryCount, Object error) => null,
    overrides: [
      remoteFeedProvider.overrideWith((Ref ref) => remote()),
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
      expect(v.proName, 'Usta');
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
    expect(v.category, 'Teknik Servis');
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
