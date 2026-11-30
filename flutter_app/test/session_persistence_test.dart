import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';

/// Server double: remembers whether the cookie it issued is still valid.
class _FakeServer implements AuthRepository {
  bool sessionValid = true;
  int meCalls = 0;
  int signOuts = 0;

  @override
  Future<String> sendOtp(
          {required String phone,
          required String serviceTitle,
          String? category}) async =>
      'ok';

  @override
  Future<OtpVerification> verifyOtp(
          {required String phone,
          required String code,
          String? serviceTitle,
          required bool ageConfirmed,
          String termsVersion = kLegalVersion,
          String? birthDate}) async =>
      const OtpVerification(
          leadId: 5,
          message: 'ok',
          user: AuthUser(
              id: 9, displayName: 'Ali Usta', role: 'MASTER', handle: '@ali'));

  @override
  Future<AuthUser?> currentUser() async {
    meCalls++;
    return sessionValid
        ? const AuthUser(
            id: 9, displayName: 'Ali Usta', role: 'MASTER', handle: '@ali')
        : null;
  }

  @override
  Future<AuthUser> updateProfile(ProfileUpdate update) async =>
      AuthUser(id: 9, displayName: update.fullName, role: 'MASTER');

  @override
  Future<AuthUser> becomePro(ProApplication application) async =>
      AuthUser(id: 9, displayName: application.fullName, role: 'MASTER');

  @override
  Future<AuthUser> acceptTerms({String termsVersion = kLegalVersion}) async =>
      const AuthUser(id: 9, displayName: 'Ali Usta', role: 'MASTER');

  @override
  Future<void> signOut() async => signOuts++;
}

ProviderContainer _container(SessionStore store, AuthRepository repo,
    {bool configured = false}) {
  return ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(store),
    authRepositoryProvider.overrideWithValue(repo),
    if (configured)
      apiClientProvider.overrideWithValue(ApiClient(
          Dio(BaseOptions(baseUrl: 'https://example.invalid')),
          store: store)),
  ]);
}

void main() {
  test('signing in persists the account; a new container restores it',
      () async {
    final MemorySessionStore store = MemorySessionStore();
    final _FakeServer server = _FakeServer();

    final ProviderContainer first = _container(store, server);
    addTearDown(first.dispose);
    final AuthController c1 = first.read(authControllerProvider.notifier);
    await c1.requestCode(rawPhone: '5321234567', serviceTitle: 'Pano');
    await c1.verify('123456', ageConfirmed: true);
    expect(first.read(authControllerProvider).isPro, isTrue);

    // "App restart": fresh container, same storage.
    final ProviderContainer second = _container(store, server);
    addTearDown(second.dispose);
    expect(second.read(authControllerProvider).isLoggedIn, isFalse);
    await second.read(authControllerProvider.notifier).restore();
    final AuthState s = second.read(authControllerProvider);
    expect(s.isLoggedIn, isTrue);
    expect(s.user?.displayName, 'Ali Usta');
    expect(s.phone, '+905321234567');
    expect(s.leadId, 5);
    expect(s.restoring, isFalse);
  });

  test('with a server, an expired cookie signs the user out on restore',
      () async {
    final MemorySessionStore store = MemorySessionStore();
    final _FakeServer server = _FakeServer();
    final ProviderContainer a = _container(store, server, configured: true);
    addTearDown(a.dispose);
    final AuthController ca = a.read(authControllerProvider.notifier);
    await ca.requestCode(rawPhone: '5321234567', serviceTitle: 'Pano');
    await ca.verify('123456', ageConfirmed: true);

    server.sessionValid = false;
    final ProviderContainer b = _container(store, server, configured: true);
    addTearDown(b.dispose);
    await b.read(authControllerProvider.notifier).restore();
    expect(server.meCalls, 1);
    expect(b.read(authControllerProvider).isLoggedIn, isFalse);
    expect(await store.read('auth.user'), isNull,
        reason: 'stale account removed');
  });

  test('logout clears storage and tells the server', () async {
    final MemorySessionStore store = MemorySessionStore();
    final _FakeServer server = _FakeServer();
    final ProviderContainer c = _container(store, server);
    addTearDown(c.dispose);
    final AuthController ctl = c.read(authControllerProvider.notifier);
    await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Pano');
    await ctl.verify('123456', ageConfirmed: true);
    await ctl.logout();
    expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    expect(await store.read('auth.user'), isNull);
    expect(server.signOuts, 1);
  });

  test('ApiClient persists cookies and restores them into the interceptor',
      () async {
    final MemorySessionStore store = MemorySessionStore();
    final SessionInterceptor s1 = SessionInterceptor();
    final ApiClient api1 = ApiClient(Dio(BaseOptions(baseUrl: 'https://x')),
        session: s1, store: store);
    expect(api1.hasSession, isFalse);
    s1.storeSetCookies(<String>['PHPSESSID=abc; path=/; HttpOnly']);
    s1.onChanged!(); // what _capture does after a response
    await Future<void>.delayed(Duration.zero);
    expect(await store.read('session.cookies'), contains('PHPSESSID'));

    final SessionInterceptor s2 = SessionInterceptor();
    final ApiClient api2 = ApiClient(Dio(BaseOptions(baseUrl: 'https://x')),
        session: s2, store: store);
    await api2.restoreSession();
    expect(api2.hasSession, isTrue);
    expect(s2.cookies, <String, String>{'PHPSESSID': 'abc'});

    api2.resetSession();
    await Future<void>.delayed(Duration.zero);
    expect(await store.read('session.cookies'), isNull);
  });
}
