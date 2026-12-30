import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/suspended_screen.dart';

const String _reason = 'Sahte ilan paylaşımı';

/// Server double: CSRF and send_otp succeed, everything else answers the
/// 403 envelope includes/suspension.php produces for a suspended account.
class _SuspendedServer implements HttpClientAdapter {
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    Map<String, Object?> body;
    int status = 200;
    if (options.path.contains('csrf')) {
      body = <String, Object?>{'status': 'ok', 'csrf_token': 'tok'};
    } else if (options.path.contains('send_otp')) {
      body = <String, Object?>{'status': 'ok', 'message': 'Kod gönderildi.'};
    } else if (options.path.contains('talent_feed')) {
      // The public feed is not a session call; it must not re-suspend.
      body = <String, Object?>{'status': 'ok', 'talents': <Object?>[]};
    } else if (options.path.contains('stories')) {
      // Public stories strip on the home screen: same rule.
      body = <String, Object?>{'status': 'ok', 'groups': <Object?>[]};
    } else {
      status = 403;
      body = <String, Object?>{
        'status': 'error',
        'success': false,
        'errorCode': 'ACCOUNT_SUSPENDED',
        'error': 'ACCOUNT_SUSPENDED',
        'message': _reason,
      };
    }
    return ResponseBody.fromString(jsonEncode(body), status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

ApiClient _api(_SuspendedServer server, SessionStore store) => ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = server,
    store: store);

void main() {
  group('ApiException.errorCode', () {
    test('unwrapEnvelope exposes the code and message', () {
      expect(
        () => ApiClient.unwrapEnvelope(<String, Object?>{
          'status': 'error',
          'errorCode': 'ACCOUNT_SUSPENDED',
          'message': _reason,
        }, 403),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.errorCode, 'errorCode',
                kErrorAccountSuspended)
            .having(
                (ApiException e) => e.isAccountSuspended, 'suspended', isTrue)
            .having((ApiException e) => e.message, 'message', _reason)
            .having((ApiException e) => e.statusCode, 'status', 403)),
      );
    });

    test('legacy {success:false, error} envelope yields the code too', () {
      expect(
        () => ApiClient.unwrapEnvelope(
            <String, Object?>{'success': false, 'error': 'UNAUTHORIZED'}, 401),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.errorCode, 'code', 'UNAUTHORIZED')
            .having((ApiException e) => e.isAccountSuspended, 'suspended',
                isFalse)),
      );
    });

    test('ok envelope has no error', () {
      expect(
          ApiClient.unwrapEnvelope(
              <String, Object?>{'status': 'ok', 'data': 1}, 200),
          1);
    });
  });

  group('AuthController on ACCOUNT_SUSPENDED', () {
    late MemorySessionStore store;
    late _SuspendedServer server;
    late ApiClient api;
    late ProviderContainer c;

    setUp(() {
      store = MemorySessionStore();
      server = _SuspendedServer();
      api = _api(server, store);
    });
    tearDown(() => c.dispose());

    test('a 403 from any call signs the user out and keeps the reason',
        () async {
      c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(api),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      await ctl.verify(kDemoOtp, ageConfirmed: true);
      expect(c.read(authControllerProvider).isLoggedIn, isTrue);
      expect(await store.read('auth.user'), isNotNull);

      await expectLater(
          api.get('/api/me.php'),
          throwsA(isA<ApiException>().having(
              (ApiException e) => e.isAccountSuspended, 'suspended', isTrue)));

      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isFalse);
      expect(s.user, isNull);
      expect(s.isSuspended, isTrue);
      expect(s.suspendedReason, _reason);
      expect(await store.read('auth.user'), isNull);
      expect(api.hasSession, isFalse);

      ctl.clearSuspension();
      expect(c.read(authControllerProvider).isSuspended, isFalse);
    });

    test('verify_otp refusing a suspended phone shows the reason', () async {
      c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(api),
        authRepositoryProvider.overrideWithValue(ApiAuthRepository(api)),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      expect(c.read(authControllerProvider).step, OtpStep.enterCode);

      await ctl.verify('123456', ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isFalse);
      expect(s.isSuspended, isTrue);
      expect(s.error, _reason);
      expect(server.paths.any((String p) => p.contains('verify_otp')), isTrue);
    });

    test('other errors do not trip the suspension', () async {
      c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(api),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.handleSuspended(ApiException('Oturum yok',
          statusCode: 401, errorCode: 'UNAUTHORIZED'));
      expect(c.read(authControllerProvider).isSuspended, isFalse);
    });
  });

  group('suspensionRedirect', () {
    test('sends a suspended account to /suspended from anywhere', () {
      const AuthState s = AuthState(suspendedReason: _reason);
      expect(suspensionRedirect(s, '/feed'), kSuspendedPath);
      expect(suspensionRedirect(s, '/login'), kSuspendedPath);
      expect(suspensionRedirect(s, kSuspendedPath), isNull);
    });
    test('leaves everyone else alone, bounces a cleared account to the feed',
        () {
      expect(suspensionRedirect(const AuthState(), '/feed'), isNull);
      expect(suspensionRedirect(const AuthState(), '/login'), isNull);
      expect(suspensionRedirect(const AuthState(), kSuspendedPath), '/feed');
    });
  });

  group('SuspendedScreen', () {
    testWidgets('shows the title, the reason and copies the support address',
        (WidgetTester tester) async {
      final List<MethodCall> calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (MethodCall call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(const ProviderScope(
          child: MaterialApp(home: SuspendedScreen(reason: _reason))));

      expect(find.text(SuspendedScreen.title), findsOneWidget);
      expect(find.text(_reason), findsOneWidget);
      expect(find.text(SuspendedScreen.supportEmail), findsOneWidget);
      expect(SuspendedScreen.supportEmail, isNot(contains('[')));
      expect(find.text('Destek'), findsOneWidget);

      await tester.tap(find.text('Destek'));
      await tester.pump();
      expect(
          calls.where((MethodCall m) =>
              m.method == 'Clipboard.setData' &&
              (m.arguments as Map<Object?, Object?>)['text'] ==
                  SuspendedScreen.supportEmail),
          hasLength(1));
      expect(find.textContaining('kopyalandı'), findsOneWidget);
    });

    testWidgets('falls back to the reason kept in AuthState',
        (WidgetTester tester) async {
      final MemorySessionStore store = MemorySessionStore();
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(_api(_SuspendedServer(), store)),
      ]);
      addTearDown(c.dispose);
      await c.read(authControllerProvider.notifier).handleSuspended(
          ApiException(_reason,
              statusCode: 403, errorCode: 'ACCOUNT_SUSPENDED'));
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c, child: const MaterialApp(home: SuspendedScreen())));
      expect(find.text(_reason), findsOneWidget);
    });
  });

  group('router', () {
    testWidgets('redirects to /suspended and back to the feed as a visitor',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      final MemorySessionStore store = MemorySessionStore();
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(_api(_SuspendedServer(), store)),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? _) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ));
      await tester.pump();
      final GoRouter router = c.read(routerProvider);
      expect(router.state.uri.path, '/feed');

      await c.read(authControllerProvider.notifier).handleSuspended(
          ApiException(_reason,
              statusCode: 403, errorCode: 'ACCOUNT_SUSPENDED'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(router.state.uri.path, kSuspendedPath);
      expect(find.text(SuspendedScreen.title), findsOneWidget);
      // Let the page transition finish so the shell is fully gone before it
      // is rebuilt for the feed.
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Ziyaretçi olarak devam et'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.read(authControllerProvider).isSuspended, isFalse);
      expect(router.state.uri.path, '/feed');
    });
  });
}
