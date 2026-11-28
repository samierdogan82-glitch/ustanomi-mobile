import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';

void main() {
  test('zone-less server time is UTC, shown in local time', () {
    final DateTime t = parseServerTime('2026-01-10 12:00:00');
    expect(t.isUtc, isFalse);
    expect(t.toUtc(), DateTime.utc(2026, 1, 10, 12));
  });

  test('explicit Z and offsets are respected', () {
    expect(parseServerTime('2026-01-10T12:00:00Z').toUtc(),
        DateTime.utc(2026, 1, 10, 12));
    expect(parseServerTime('2026-01-10T15:00:00+03:00').toUtc(),
        DateTime.utc(2026, 1, 10, 12));
  });

  test('bad input does not throw', () {
    expect(parseServerTime(null), isA<DateTime>());
    expect(parseServerTime('not a date'), isA<DateTime>());
  });

  test('comments use the same UTC rule', () {
    final VideoComment c = VideoComment.fromJson(
        <String, Object?>{'id': 1, 'createdAt': '2026-01-10 12:00:00'});
    expect(c.createdAt.toUtc(), DateTime.utc(2026, 1, 10, 12));
  });
}
