import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/apple_sign_in.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';

class _FakeAppleRepo implements AppleAuthRepository {
  ApiException? failWith;
  AppleCredential? lastCredential;
  bool? lastAgeConfirmed;
  int nonceCalls = 0;

  @override
  Future<String> requestNonce() async {
    nonceCalls++;
    return 'server-nonce';
  }

  @override
  Future<AuthUser> signIn(
      {required AppleCredential credential,
      required bool ageConfirmed,
      String termsVersion = ''}) async {
    final ApiException? f = failWith;
    if (f != null) throw f;
    lastCredential = credential;
    lastAgeConfirmed = ageConfirmed;
    return const AuthUser(id: 7, displayName: 'Ayşe Yılmaz', role: 'CUSTOMER');
  }
}

class _FakeGateway implements AppleSignInGateway {
  _FakeGateway({this.cancel = false, this.crash = false});
  final bool cancel;
  final bool crash;
  String? lastHashedNonce;
  int calls = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AppleCredential?> signIn({required String hashedNonce}) async {
    calls++;
    lastHashedNonce = hashedNonce;
    if (crash) throw StateError('platform failure');
    if (cancel) return null;
    return const AppleCredential(
        identityToken: 'id.tok.en', givenName: 'Ayşe', familyName: 'Yılmaz');
  }
}

void main() {
  test('appleHashedNonce is hex SHA-256', () {
    expect(appleHashedNonce('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });

  group('AuthController.signInWithApple', () {
    late _FakeAppleRepo repo;
    late MemorySessionStore store;

    ProviderContainer make(_FakeGateway gateway) {
      repo = _FakeAppleRepo();
      store = MemorySessionStore();
      final ProviderContainer c = ProviderContainer(overrides: [
        appleAuthRepositoryProvider.overrideWithValue(repo),
        appleSignInGatewayProvider.overrideWithValue(gateway),
        sessionStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('without the 18+ consent nothing is sent', () async {
      final _FakeGateway g = _FakeGateway();
      final ProviderContainer c = make(g);
      await c
          .read(authControllerProvider.notifier)
          .signInWithApple(ageConfirmed: false);
      expect(c.read(authControllerProvider).error, kConsentAgeMessage);
      expect(g.calls, 0);
      expect(repo.nonceCalls, 0);
      expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    });

    test('success signs in with the server nonce hashed for Apple', () async {
      final _FakeGateway g = _FakeGateway();
      final ProviderContainer c = make(g);
      await c
          .read(authControllerProvider.notifier)
          .signInWithApple(ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isTrue);
      expect(s.displayName, 'Ayşe Yılmaz');
      expect(s.error, isNull);
      expect(g.lastHashedNonce, appleHashedNonce('server-nonce'));
      expect(repo.lastCredential?.identityToken, 'id.tok.en');
      expect(repo.lastCredential?.givenName, 'Ayşe');
      expect(repo.lastAgeConfirmed, isTrue);
      expect(await store.read('auth.user'), isNotNull);
    });

    test('cancelling the Apple sheet is not an error', () async {
      final ProviderContainer c = make(_FakeGateway(cancel: true));
      await c
          .read(authControllerProvider.notifier)
          .signInWithApple(ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isFalse);
      expect(s.error, isNull);
      expect(s.busy, isFalse);
      expect(repo.lastCredential, isNull);
    });

    test('server refusal shows its message', () async {
      final ProviderContainer c = make(_FakeGateway());
      repo.failWith = ApiException('Apple ile giriş doğrulanamadı.',
          statusCode: 401, errorCode: 'APPLE_TOKEN_INVALID');
      await c
          .read(authControllerProvider.notifier)
          .signInWithApple(ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isFalse);
      expect(s.error, 'Apple ile giriş doğrulanamadı.');
      expect(s.busy, isFalse);
    });

    test('a platform failure becomes a plain message', () async {
      final ProviderContainer c = make(_FakeGateway(crash: true));
      await c
          .read(authControllerProvider.notifier)
          .signInWithApple(ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isFalse);
      expect(s.error, kAppleSignInFailedMessage);
      expect(s.busy, isFalse);
    });
  });

  group('login screen', () {
    Widget app({_FakeAppleRepo? repo, _FakeGateway? gateway}) => ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            if (repo != null && gateway != null) ...[
              appleSignInVisibleProvider.overrideWith((Ref ref) async => true),
              appleAuthRepositoryProvider.overrideWithValue(repo),
              appleSignInGatewayProvider.overrideWithValue(gateway),
            ],
          ],
          child: const MaterialApp(home: OtpLoginScreen()),
        );

    testWidgets('no Apple button unless enabled', (WidgetTester tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text(kAppleButtonLabel), findsNothing);
    });

    testWidgets('Apple button asks for consent, then signs in',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final _FakeAppleRepo repo = _FakeAppleRepo();
      final _FakeGateway g = _FakeGateway();
      await tester.pumpWidget(app(repo: repo, gateway: g));
      await tester.pumpAndSettle();

      await tester.tap(find.text(kAppleButtonLabel));
      await tester.pumpAndSettle();

      // "Devam" stays disabled until the 18+ / terms box is ticked.
      await tester.tap(find.text('Devam'));
      await tester.pumpAndSettle();
      expect(g.calls, 0);

      await tester.tap(find.byKey(const Key('consent-checkbox')));
      await tester.pump();
      await tester.tap(find.text('Devam'));
      await tester.pumpAndSettle();

      expect(g.calls, 1);
      expect(repo.lastAgeConfirmed, isTrue);
    });
  });
}
