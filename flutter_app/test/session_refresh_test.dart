import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/saved_accounts.dart';

/// Server double for api/session_refresh.php semantics: a PHP session that
/// can die, and a rotating refresh token.
class _Server implements HttpClientAdapter {
  String? liveSession = 'S1';
  String? liveToken = 'T1';
  int sessionSeq = 1;
  int tokenSeq = 1;
  int refreshCalls = 0;
  bool refreshOffline = false;
  final List<String> log = <String>[];
  Map<String, Object?>? lastLogoutBody;

  ResponseBody _json(int code, Map<String, Object?> body,
          {String? setCookie}) =>
      ResponseBody.fromString(jsonEncode(body), code,
          headers: <String, List<String>>{
            'content-type': <String>['application/json'],
            if (setCookie != null) 'set-cookie': <String>[setCookie],
          });

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final String cookie = '${o.headers['Cookie'] ?? ''}';
    final bool signedIn = liveSession != null && cookie == 'sid=$liveSession';
    log.add('${o.method} ${o.path}');
    if (o.path == '/api/session_refresh.php') {
      refreshCalls++;
      if (refreshOffline) {
        throw DioException.connectionError(
            requestOptions: o, reason: 'offline');
      }
      final Object? sent = (o.data as Map<Object?, Object?>)['refreshToken'];
      if (liveToken == null || sent != liveToken) {
        return _json(401, <String, Object?>{
          'status': 'error',
          'errorCode': 'SESSION_EXPIRED'
        });
      }
      liveSession = 'S${++sessionSeq}';
      liveToken = 'T${++tokenSeq}';
      return _json(
          200, <String, Object?>{'status': 'ok', 'refreshToken': liveToken},
          setCookie: 'sid=$liveSession; Path=/; HttpOnly');
    }
    if (o.path == '/api/csrf.php') {
      return _json(200,
          <String, Object?>{'success': true, 'csrf_token': 'C-$liveSession'});
    }
    if (!signedIn) {
      return o.method == 'GET'
          ? _json(401, <String, Object?>{
              'success': false,
              'error': 'UNAUTHORIZED',
              'message': 'Oturum yok'
            })
          : _json(403, <String, Object?>{
              'success': false,
              'error': 'CSRF_VALIDATION_FAILED',
              'message': 'CSRF'
            });
    }
    if (o.method != 'GET' && o.headers['X-CSRF-Token'] != 'C-$liveSession') {
      return _json(403, <String, Object?>{
        'success': false,
        'error': 'CSRF_VALIDATION_FAILED',
        'message': 'CSRF'
      });
    }
    if (o.path == '/api/me.php' && o.method == 'POST') {
      lastLogoutBody =
          (o.data as Map<Object?, Object?>).cast<String, Object?>();
    }
    return _json(200, <String, Object?>{'status': 'ok', 'value': 42});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late MemorySessionStore store;
  late ApiClient api;

  ApiClient client() {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = server;
    return ApiClient(dio, store: store);
  }

  setUp(() async {
    server = _Server();
    store = MemorySessionStore();
    api = client();
    await api
        .useSession(<String, String>{'sid': 'S1'}, 'C-S1', refreshToken: 'T1');
  });

  test('a live session needs no refresh', () async {
    expect(await api.get('/api/jobs.php'), containsPair('value', 42));
    expect(server.refreshCalls, 0);
  });

  test('GET on a dead session refreshes once and retries', () async {
    server.liveSession = null; // PHP session expired on the server
    expect(await api.get('/api/jobs.php'), containsPair('value', 42));
    expect(server.refreshCalls, 1);
    expect(api.refreshToken, 'T2'); // rotated
    expect(api.sessionCookies['sid'], 'S2');
    expect(api.csrfToken, 'C-S2'); // refetched for the new session
  });

  test('POST on a dead session (CSRF failure) refreshes and retries', () async {
    server.liveSession = null;
    expect(await api.post('/api/checkout.php', <String, Object?>{'a': 1}),
        containsPair('value', 42));
    expect(server.refreshCalls, 1);
  });

  test('rotated token and cookie are persisted', () async {
    server.liveSession = null;
    await api.get('/api/jobs.php');
    await Future<void>.delayed(Duration.zero);
    expect(await store.read('session.refresh'), 'T2');
    final ApiClient restarted = client();
    await restarted.restoreSession();
    expect(restarted.refreshToken, 'T2');
    expect(restarted.sessionCookies['sid'], 'S2');
  });

  test('parallel requests share one refresh', () async {
    server.liveSession = null;
    final List<Object?> r = await Future.wait(<Future<Object?>>[
      api.get('/api/a.php'),
      api.get('/api/b.php'),
      api.get('/api/c.php'),
    ]);
    expect(r, hasLength(3));
    expect(server.refreshCalls, 1);
  });

  test('revoked token: original 401 surfaces and the session is dropped',
      () async {
    server
      ..liveSession = null
      ..liveToken = null;
    await expectLater(
        api.get('/api/jobs.php'),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.statusCode, 'statusCode', 401)));
    expect(server.refreshCalls, 1);
    expect(api.refreshToken, isNull);
    expect(api.hasSession, isFalse);
    // No token left: the next 401 does not try again.
    await expectLater(api.get('/api/jobs.php'), throwsA(isA<ApiException>()));
    expect(server.refreshCalls, 1);
  });

  test('offline during refresh keeps the token for later', () async {
    server
      ..liveSession = null
      ..refreshOffline = true;
    await expectLater(api.get('/api/jobs.php'), throwsA(isA<ApiException>()));
    expect(api.refreshToken, 'T1');
    server.refreshOffline = false;
    expect(await api.get('/api/jobs.php'), containsPair('value', 42));
  });

  test('without a refresh token a 401 is not retried', () async {
    await api.useSession(<String, String>{'sid': 'dead'}, null);
    server.liveSession = null;
    await expectLater(api.get('/api/jobs.php'), throwsA(isA<ApiException>()));
    expect(server.refreshCalls, 0);
  });

  test('start-up with only the refresh token left restores the session',
      () async {
    final MemorySessionStore cold = MemorySessionStore();
    await cold.write('session.refresh', 'T1');
    store = cold;
    server.liveSession = null;
    final ApiClient fresh = client();
    await fresh.restoreSession();
    expect(fresh.refreshToken, 'T1');
    expect(await fresh.get('/api/me.php'), containsPair('value', 42));
  });

  test('sign-in response token is captured and persisted', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = _SignIn();
    final MemorySessionStore s = MemorySessionStore();
    final ApiClient a = ApiClient(dio, store: s);
    await a.get('/api/verify_otp.php');
    await Future<void>.delayed(Duration.zero);
    expect(a.refreshToken, 'NEW');
    expect(await s.read('session.refresh'), 'NEW');
  });

  test('logout sends this device token and forgets it', () async {
    await ApiAuthRepository(api).signOut();
    expect(server.lastLogoutBody,
        <String, Object?>{'action': 'logout', 'refreshToken': 'T1'});
    expect(api.refreshToken, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(await store.read('session.refresh'), isNull);
  });

  test('saved accounts keep their refresh token', () {
    const SavedAccount a = SavedAccount(
        user: AuthUser(id: 1, displayName: 'A', role: 'CUSTOMER'),
        cookies: <String, String>{'sid': 'x'},
        csrfToken: 'c',
        refreshToken: 'T9');
    final SavedAccount b = SavedAccount.fromJson(
        (jsonDecode(jsonEncode(a.toJson())) as Map<Object?, Object?>)
            .cast<String, Object?>());
    expect(b.refreshToken, 'T9');
    // Accounts saved before this feature have none.
    expect(
        SavedAccount.fromJson(<String, Object?>{
          'user': a.user.toJson(),
        }).refreshToken,
        isNull);
  });
}

class _SignIn implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body,
          Future<void>? cancel) async =>
      ResponseBody.fromString(
          jsonEncode(
              <String, Object?>{'verified': true, 'refreshToken': 'NEW'}),
          200,
          headers: <String, List<String>>{
            'content-type': <String>['application/json'],
            'set-cookie': <String>['sid=S9; Path=/'],
          });

  @override
  void close({bool force = false}) {}
}
