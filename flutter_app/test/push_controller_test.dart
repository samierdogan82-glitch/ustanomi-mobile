import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/push/push_controller.dart';
import 'package:ustanomi_flutter/features/push/push_transport.dart';

/// api/notifications.php register_device / unregister_device, recorded.
class _Server implements HttpClientAdapter {
  final List<Map<String, Object?>> posts = <Map<String, Object?>>[];
  bool offline = false;

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    if (offline) {
      throw DioException.connectionError(requestOptions: o, reason: 'offline');
    }
    if (o.path == '/api/csrf.php') {
      return ResponseBody.fromString(
          jsonEncode(<String, Object?>{'success': true, 'csrf_token': 'C'}),
          200,
          headers: <String, List<String>>{
            'content-type': <String>['application/json']
          });
    }
    posts.add((o.data as Map<Object?, Object?>).cast<String, Object?>());
    return ResponseBody.fromString(
        jsonEncode(<String, Object?>{'status': 'ok'}), 200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

class _FakeTransport implements PushTransport {
  bool granted = true;
  String? current = 'tok-1';
  int permissionAsks = 0;
  int deletes = 0;
  final StreamController<String> refreshes =
      StreamController<String>.broadcast();

  @override
  bool get available => true;
  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return granted;
  }

  @override
  Future<String?> token() async => current;
  @override
  Stream<String> get tokenRefreshes => refreshes.stream;
  @override
  Future<void> deleteToken() async {
    deletes++;
    current = null;
  }

  @override
  Future<String?> initialLink() async => null;
  @override
  Stream<String> get openedLinks => const Stream<String>.empty();
  @override
  Stream<void> get foregroundMessages => const Stream<void>.empty();
}

void main() {
  late _Server server;
  late _FakeTransport transport;
  late PushController push;

  ApiClient api({String base = 'https://example.invalid'}) {
    final Dio dio = Dio(BaseOptions(baseUrl: base))..httpClientAdapter = server;
    return ApiClient(dio);
  }

  setUp(() {
    server = _Server();
    transport = _FakeTransport();
    push =
        PushController(transport: transport, api: api(), platform: 'ANDROID');
  });

  test('sign-in registers the token with the platform', () async {
    await push.onSignedIn(7);
    expect(server.posts, <Map<String, Object?>>[
      <String, Object?>{
        'action': 'register_device',
        'platform': 'ANDROID',
        'token': 'tok-1'
      }
    ]);
    expect(push.registeredToken, 'tok-1');
  });

  test('same user, same token: registered once', () async {
    await push.onSignedIn(7);
    await push.onSignedIn(7);
    expect(server.posts, hasLength(1));
  });

  test('account switch re-registers the same token for the new user', () async {
    await push.onSignedIn(7);
    await push.onSignedIn(9);
    expect(server.posts, hasLength(2));
  });

  test('permission refused: nothing is sent', () async {
    transport.granted = false;
    await push.onSignedIn(7);
    expect(server.posts, isEmpty);
    expect(push.registeredToken, isNull);
  });

  test('a refreshed token is registered for the signed-in user', () async {
    await push.onSignedIn(7);
    transport.refreshes.add('tok-2');
    await pumpEventQueue();
    expect(server.posts.last['token'], 'tok-2');
    expect(push.registeredToken, 'tok-2');
  });

  test('sign-out tells the server, then deletes the token', () async {
    await push.onSignedIn(7);
    await push.beforeSignOut();
    expect(server.posts.last,
        <String, Object?>{'action': 'unregister_device', 'token': 'tok-1'});
    expect(transport.deletes, 1);
    expect(push.registeredToken, isNull);
  });

  test('sign-out offline still deletes the token', () async {
    await push.onSignedIn(7);
    server.offline = true;
    await push.beforeSignOut();
    expect(transport.deletes, 1);
  });

  test('lost session: token deleted without a server call', () async {
    await push.onSignedIn(7);
    final int before = server.posts.length;
    await push.afterSessionLost();
    expect(server.posts, hasLength(before));
    expect(transport.deletes, 1);
    await push.afterSessionLost();
    expect(transport.deletes, 1, reason: 'idempotent');
  });

  test('server failure during registration never throws', () async {
    server.offline = true;
    await push.onSignedIn(7);
    expect(push.registeredToken, isNull);
  });

  test('demo mode (no API) or no platform: push stays off', () async {
    final PushController demo = PushController(
        transport: transport, api: api(base: ''), platform: 'ANDROID');
    await demo.onSignedIn(7);
    expect(transport.permissionAsks, 0);
    final PushController noTransport = PushController(
        transport: const NoPushTransport(), api: api(), platform: 'ANDROID');
    await noTransport.onSignedIn(7);
    expect(server.posts, isEmpty);
  });

  test('only in-app paths are opened from a notification', () {
    expect(isSafeInAppLink('/messages/abc-123'), isTrue);
    expect(isSafeInAppLink('/jobs/12/dispute'), isTrue);
    expect(isSafeInAppLink('//evil.example/x'), isFalse);
    expect(isSafeInAppLink('https://evil.example'), isFalse);
    expect(isSafeInAppLink('/a/../b'), isFalse);
    expect(isSafeInAppLink(''), isFalse);
  });

  test('a build without Firebase config has no options', () {
    expect(fcmOptions(), isNull);
  });
}
