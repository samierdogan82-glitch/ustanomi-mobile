import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/profile/account_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/settings/settings_screen.dart';

class _BlockedAccountRepository implements AccountRepository {
  @override
  Future<String> deleteAccount() async =>
      throw ApiException('Bekleyen veya bloke edilmiş bir ödemeniz var.',
          statusCode: 409);
}

Future<ProviderContainer> _signedIn(
    WidgetTester tester, AccountRepository account,
    {Widget home = const SettingsScreen()}) async {
  // Tall phone: the profile list (saved grid + six legal rows + account
  // section) is lazy and must fit so the taps below land.
  tester.view.physicalSize = const Size(1080, 4400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    accountRepositoryProvider.overrideWithValue(account),
  ]);
  // Demo repository uses real timers; run them outside the fake-async zone.
  await tester.runAsync(() async {
    await c
        .read(authControllerProvider.notifier)
        .requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
    await c
        .read(authControllerProvider.notifier)
        .verify(kDemoOtp, ageConfirmed: true);
  });
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(home: home),
  ));
  await tester.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('guest sees sign-in, no delete option',
      (WidgetTester tester) async {
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ProfileScreen())));
    expect(find.text('Misafir'), findsOneWidget);
    expect(find.text('Hesabımı sil'), findsNothing);
  });

  testWidgets('profile shows the account name, not the phone',
      (WidgetTester tester) async {
    final ProviderContainer c = await _signedIn(tester, DemoAccountRepository(),
        home: const ProfileScreen());
    addTearDown(c.dispose);
    expect(find.text('Siz'), findsOneWidget);
  });

  // "Hesabımı sil" lives in Ayarlar ve gizlilik (☰ on the profile).
  testWidgets('delete requires confirmation and signs out',
      (WidgetTester tester) async {
    final ProviderContainer c =
        await _signedIn(tester, DemoAccountRepository());
    addTearDown(c.dispose);

    await tester.tap(find.text('Hesabımı sil'));
    await tester.pumpAndSettle();

    final Finder deleteBtn =
        find.widgetWithText(FilledButton, 'Kalıcı olarak sil');
    expect(tester.widget<FilledButton>(deleteBtn).onPressed, isNull);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(deleteBtn);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    expect(find.text('Hesabımı sil'), findsNothing); // guest view now
  });

  testWidgets('escrow block keeps user signed in and shows reason',
      (WidgetTester tester) async {
    final ProviderContainer c =
        await _signedIn(tester, _BlockedAccountRepository());
    addTearDown(c.dispose);

    await tester.tap(find.text('Hesabımı sil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Kalıcı olarak sil'));
    await tester.pumpAndSettle();

    expect(c.read(authControllerProvider).isLoggedIn, isTrue);
    expect(find.textContaining('Bekleyen veya bloke edilmiş'), findsOneWidget);
  });
}
