import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/account_sheets.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/saved_accounts.dart';
import 'package:ustanomi_flutter/features/settings/settings_screen.dart';

Future<void> _signIn(AuthController a, String phone) async {
  await a.requestCode(rawPhone: phone);
  await a.verify(kDemoOtp, ageConfirmed: true);
}

void main() {
  test('SavedAccount survives a JSON round trip', () {
    const SavedAccount a = SavedAccount(
      user: AuthUser(id: 7, displayName: 'Ayşe', role: 'CUSTOMER'),
      phone: '+905321234567',
      cookies: <String, String>{'PHPSESSID': 'abc'},
      csrfToken: 'tok',
    );
    final SavedAccount b = SavedAccount.fromJson(a.toJson());
    expect(b.user.id, 7);
    expect(b.user.displayName, 'Ayşe');
    expect(b.phone, '+905321234567');
    expect(b.cookies, <String, String>{'PHPSESSID': 'abc'});
    expect(b.csrfToken, 'tok');
  });

  test('ApiClient.useSession swaps the cookie jar and persists it', () async {
    final MemorySessionStore store = MemorySessionStore();
    final ApiClient api =
        ApiClient(Dio(BaseOptions(baseUrl: 'https://x.invalid')), store: store);
    await api.useSession(<String, String>{'PHPSESSID': 'one'}, 'csrf1');
    expect(api.sessionCookies, <String, String>{'PHPSESSID': 'one'});
    expect(api.csrfToken, 'csrf1');
    expect(await store.read('session.cookies'), contains('one'));
    await api.useSession(<String, String>{'PHPSESSID': 'two'}, null);
    expect(api.sessionCookies, <String, String>{'PHPSESSID': 'two'});
  });

  group('AuthController accounts (demo)', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer(overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        ]));
    tearDown(() => c.dispose());

    AuthController ctl() => c.read(authControllerProvider.notifier);
    AuthState st() => c.read(authControllerProvider);
    Future<List<SavedAccount>> saved() => c.read(savedAccountsProvider.future);

    test('a sign-in is remembered on the device', () async {
      await _signIn(ctl(), '0532 123 45 67');
      final List<SavedAccount> list = await saved();
      expect(list.map((SavedAccount a) => a.user.id), <int>[1]);
    });

    test('add account keeps the first one, then both are listed', () async {
      await _signIn(ctl(), '0532 123 45 67'); // customer, id 1
      await ctl().addAccount();
      expect(st().isLoggedIn, isFalse);
      expect((await saved()).length, 1);

      await _signIn(ctl(), '0555 111 22 33'); // demo pro, id 2
      expect(st().user?.id, 2);
      expect((await saved()).map((SavedAccount a) => a.user.id).toSet(),
          <int>{1, 2});
    });

    test('switching brings back the other account', () async {
      await _signIn(ctl(), '0532 123 45 67');
      await ctl().addAccount();
      await _signIn(ctl(), '0555 111 22 33');

      await ctl().switchAccount(1);
      expect(st().isLoggedIn, isTrue);
      expect(st().user?.id, 1);
      expect(st().phone, '+905321234567');

      await ctl().switchAccount(2);
      expect(st().user?.id, 2);
    });

    test('logout forgets only the current account', () async {
      await _signIn(ctl(), '0532 123 45 67');
      await ctl().addAccount();
      await _signIn(ctl(), '0555 111 22 33');

      await ctl().logout();
      expect(st().isLoggedIn, isFalse);
      expect((await saved()).map((SavedAccount a) => a.user.id), <int>[1]);
    });
  });

  group('settings: logout confirmation', () {
    Future<ProviderContainer> signedInProfile(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ]);
      addTearDown(c.dispose);
      // The demo repository waits on real timers, which the widget test's
      // fake clock never advances.
      await tester.runAsync(() =>
          _signIn(c.read(authControllerProvider.notifier), '0532 123 45 67'));
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c, child: const MaterialApp(home: SettingsScreen())));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('"İptal" keeps the session', (WidgetTester tester) async {
      final ProviderContainer c = await signedInProfile(tester);
      await tester.scrollUntilVisible(find.text('Çıkış yap'), 200);
      await tester.tap(find.text('Çıkış yap'));
      await tester.pumpAndSettle();
      expect(find.text(kLogoutQuestion), findsOneWidget);
      expect(find.text('Hesap değiştir'), findsWidgets);
      await tester.tap(find.text('İptal'));
      await tester.pumpAndSettle();
      expect(c.read(authControllerProvider).isLoggedIn, isTrue);
    });

    testWidgets('"Çıkış yap" in the sheet signs out',
        (WidgetTester tester) async {
      final ProviderContainer c = await signedInProfile(tester);
      await tester.scrollUntilVisible(find.text('Çıkış yap'), 200);
      await tester.tap(find.text('Çıkış yap'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logout-confirm')));
      await tester.pumpAndSettle();
      expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    });

    testWidgets('account switcher lists the account and "Hesap ekle"',
        (WidgetTester tester) async {
      await signedInProfile(tester);
      await tester.scrollUntilVisible(find.text('Hesap değiştir'), 200);
      await tester.tap(find.text('Hesap değiştir').first);
      await tester.pumpAndSettle();
      expect(find.text('Hesap ekle'), findsOneWidget);
      expect(find.byKey(const Key('current-account')), findsOneWidget);
    });
  });
}
