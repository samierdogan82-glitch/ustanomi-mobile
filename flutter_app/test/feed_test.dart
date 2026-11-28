import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';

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
}
