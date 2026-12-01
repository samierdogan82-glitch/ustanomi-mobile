import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';

/// Scripted server: hands out CSRF tokens and accepts only the newest one,
/// the way PHP does after its session was renewed.
class _Server implements HttpClientAdapter {
  int tokenNo = 0;
  int posts = 0;
  int csrfGets = 0;
  final List<String?> seenTokens = <String?>[];
  bool otherForbidden = false;
  bool rejectAllCsrf = false;
  bool sessionGone = false;
  DioExceptionType? failWith;

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? _, Future<void>? __) async {
    if (o.path.endsWith('/api/csrf.php')) {
      csrfGets++;
      tokenNo++;
      return _json(200, <String, Object?>{
        'success': true,
        'csrf_token': 't$tokenNo',
      });
    }
    if (failWith != null) {
      throw DioException(requestOptions: o, type: failWith!);
    }
    if (sessionGone) {
      return _json(401, <String, Object?>{
        'success': false,
        'error': 'UNAUTHORIZED',
        'message': 'Bu işlem için oturum açmanız gerekiyor.',
      });
    }
    posts++;
    final String? sent = o.headers['X-CSRF-Token'] as String?;
    seenTokens.add(sent);
    if (otherForbidden) {
      return _json(403, <String, Object?>{
        'success': false,
        'error': 'FORBIDDEN',
        'message': 'Yetkin yok.',
      });
    }
    if (rejectAllCsrf || sent != 't$tokenNo') {
      return _json(403, <String, Object?>{
        'success': false,
        'error': 'CSRF_VALIDATION_FAILED',
        'message': 'Güvenlik doğrulaması (CSRF Token) başarısız.',
      });
    }
    return _json(200, <String, Object?>{
      'success': true,
      'data': <String, Object?>{'ok': true},
    });
  }

  ResponseBody _json(int code, Map<String, Object?> body) =>
      ResponseBody.fromString(jsonEncode(body), code,
          headers: <String, List<String>>{
            'content-type': <String>['application/json'],
          });

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late ApiClient client;
  late SessionInterceptor session;

  setUp(() {
    server = _Server();
    session = SessionInterceptor();
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://x.test'));
    dio.httpClientAdapter = server;
    client = ApiClient(dio, session: session);
  });

  test('first POST fetches a token once and succeeds', () async {
    expect(await client.post('/api/a.php', <String, Object?>{}),
        <String, Object?>{'ok': true});
    expect(server.csrfGets, 1);
    expect(server.posts, 1);
    expect(session.csrfToken, 't1');
  });

  test('a renewed server session: fresh token, one retry, caller sees success',
      () async {
    await client.post('/api/a.php', <String, Object?>{}); // holds t1
    server.tokenNo = 5; // server rotated its token behind our back
    expect(await client.post('/api/b.php', <String, Object?>{}),
        <String, Object?>{'ok': true});
    expect(server.seenTokens, <String?>['t1', 't1', 't6']);
    expect(server.csrfGets, 2);
    expect(session.csrfToken, 't6', reason: 'kept for the next write');
  });

  test('other 403s are not retried', () async {
    server.otherForbidden = true;
    await expectLater(
        client.post('/api/a.php', <String, Object?>{}),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.statusCode, 'status', 403)));
    expect(server.posts, 1);
    expect(server.csrfGets, 1);
  });

  test('a token that keeps failing fails after exactly one retry', () async {
    await client.post('/api/a.php', <String, Object?>{});
    server.rejectAllCsrf = true; // even a fresh token is refused
    await expectLater(
        client.post('/api/b.php', <String, Object?>{}),
        throwsA(isA<ApiException>().having((ApiException e) => e.errorCode,
            'code', 'CSRF_VALIDATION_FAILED')));
    expect(server.posts, 3,
        reason: 'first call + original + one retry, no loop');
    expect(server.csrfGets, 2);
  });
  test('401 with a session cookie: session dropped, listener told once',
      () async {
    session.restore(<String, String>{'PHPSESSID': 'dead'}, 'tok');
    final List<ApiException> expired = <ApiException>[];
    client.onSessionExpired = expired.add;
    server.sessionGone = true;
    await expectLater(client.get('/api/me.php'), throwsA(isA<ApiException>()));
    expect(expired, hasLength(1));
    expect(session.hasSession, isFalse);
    // A guest hitting 401 is not an "expiry".
    await expectLater(client.get('/api/me.php'), throwsA(isA<ApiException>()));
    expect(expired, hasLength(1));
  });

  test('transport errors get their own words', () async {
    server.failWith = DioExceptionType.receiveTimeout;
    await expectLater(
        client.get('/api/a.php'),
        throwsA(isA<ApiException>().having((ApiException e) => e.message,
            'message', contains('zaman aşımı'))));
    server.failWith = DioExceptionType.connectionError;
    await expectLater(
        client.get('/api/a.php'),
        throwsA(isA<ApiException>().having((ApiException e) => e.message,
            'message', contains('İnternet bağlantısı'))));
  });
}
