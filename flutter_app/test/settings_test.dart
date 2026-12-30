import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/features/gifts/post_gifts.dart';
import 'package:ustanomi_flutter/features/live/live_gifts.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/settings/settings_screen.dart';

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

Future<ProviderContainer> _container(WidgetTester tester,
    {required bool signedIn}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
  ]);
  addTearDown(c.dispose);
  if (signedIn) {
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
  }
  return c;
}

void main() {
  testWidgets('guest: legal texts reachable, no account actions',
      (WidgetTester tester) async {
    _tall(tester);
    final ProviderContainer c = await _container(tester, signedIn: false);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: SettingsScreen())));
    await tester.pumpAndSettle();

    expect(find.text(kSettingsTitle), findsOneWidget);
    for (final LegalDoc d in kLegalDocs) {
      expect(find.text(d.title), findsOneWidget, reason: d.slug);
    }
    expect(find.text('Hesabımı sil'), findsNothing);
    expect(find.text('Çıkış yap'), findsNothing);
    expect(find.text('Engellenen hesaplar'), findsNothing);
  });

  testWidgets('signed in: account, privacy, support and sign-in sections',
      (WidgetTester tester) async {
    _tall(tester);
    final ProviderContainer c = await _container(tester, signedIn: true);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: SettingsScreen())));
    await tester.pumpAndSettle();

    for (final String label in <String>[
      'Hesap',
      'Gizlilik',
      'Destek ve hakkında',
      'Giriş',
      'Profili düzenle',
      'Engellenen hesaplar',
      'Bildirimler',
      'Destek ekibine yaz',
      'Hesap değiştir',
      'Çıkış yap',
      'Hesabımı sil',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets(
      'signed in: gift settings entry and direct route follow kGiftsEnabled',
      (WidgetTester tester) async {
    _tall(tester);
    final ProviderContainer c = await _container(tester, signedIn: true);
    final router = c.read(routerProvider);
    addTearDown(router.dispose);
    router.go(kSettingsPath);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    expect(find.text('Bildirimler'), findsOneWidget);
    expect(find.text(kLiveGiftsTitle),
        kGiftsEnabled ? findsOneWidget : findsNothing);
    expect(router.configuration.findMatch(Uri.parse(kLiveGiftsPath)).isError,
        !kGiftsEnabled);
    router.go(kLiveGiftsPath);
    await tester.pumpAndSettle();
    expect(find.byType(LiveGiftCatalogScreen),
        kGiftsEnabled ? findsOneWidget : findsNothing);
  });

  testWidgets('profile: ☰ opens settings; account rows moved out',
      (WidgetTester tester) async {
    _tall(tester);
    final ProviderContainer c = await _container(tester, signedIn: true);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: ProfileScreen())));
    await tester.pumpAndSettle();

    expect(find.byTooltip(kSettingsTitle), findsOneWidget);
    expect(find.text('Hesabımı sil'), findsNothing);
    expect(find.text('Çıkış yap'), findsNothing);
  });
}
