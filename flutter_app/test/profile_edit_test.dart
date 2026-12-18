import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_edit_screen.dart';

Future<ProviderContainer> _signedIn(
    MemorySessionStore store, String phone) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(store),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

void main() {
  test('ProfileUpdate mirrors includes/profile.php', () {
    const ProfileUpdate bad = ProfileUpdate(fullName: 'A', handle: '@Ali.Can');
    expect(bad.validate(isPro: true).keys,
        containsAll(<String>['fullName', 'handle']));
    expect(bad.validate(isPro: false).keys,
        containsAll(<String>['fullName', 'handle']),
        reason: 'every account has a handle');
    const ProfileUpdate ok = ProfileUpdate(
        fullName: ' Ali Can ',
        city: 'İzmir',
        handle: '@Ali_Can',
        professionTitle: ' Tesisat ');
    expect(ok.validate(isPro: true), isEmpty);
    expect(ok.toJson(), <String, Object?>{
      'action': 'update_profile',
      'fullName': 'Ali Can',
      'city': 'İzmir',
      'handle': 'ali_can',
      'professionTitle': 'Tesisat',
    });
    expect(const ProfileUpdate(fullName: 'Ali Can').toJson().keys,
        <String>['action', 'fullName']);
    // Work mode and warranty (pros): validated like includes/profile.php.
    const ProfileUpdate wm = ProfileUpdate(
        fullName: 'Ali Can', workMode: 'HYBRID', warrantyMonths: 12);
    expect(wm.validate(isPro: true), isEmpty);
    expect(wm.toJson()['workMode'], 'HYBRID');
    expect(wm.toJson()['warrantyMonths'], 12);
    expect(
        const ProfileUpdate(fullName: 'Ali Can', workMode: 'MAGIC')
            .validate(isPro: true)
            .keys,
        <String>['workMode']);
    expect(
        const ProfileUpdate(fullName: 'Ali Can', warrantyMonths: 61)
            .validate(isPro: true)
            .keys,
        <String>['warrantyMonths']);
    expect(
        const ProfileUpdate(
                fullName: 'Ali Can',
                professionTitle: 'Rastgele Meslek')
            .validate(isPro: true)
            .keys,
        <String>['professionTitle']);
    expect(
        const ProfileUpdate(
                fullName: 'Ali Can',
                workMode: 'WORKSHOP',
                workshopAddress: '')
            .validate(isPro: true)
            .keys,
        <String>['workshopAddress']);
    expect(
        const ProfileUpdate(fullName: 'Ali Can', workMode: 'MAGIC')
            .validate(isPro: false),
        isEmpty,
        reason: 'customers have no work mode');
  });

  test('AuthUser round-trips the new fields through storage', () {
    const AuthUser u = AuthUser(
        id: 3,
        displayName: 'Ayşe',
        role: 'MASTER',
        handle: '@ayse',
        city: 'Bursa',
        professionTitle: 'Boya');
    final AuthUser back = AuthUser.fromJson(
        (jsonDecode(jsonEncode(u.toJson())) as Map).cast<String, Object?>());
    expect(back.city, 'Bursa');
    expect(back.professionTitle, 'Boya');
    expect(back.handle, '@ayse');
    expect(back.workMode, 'ONSITE', reason: 'default');
    expect(back.warrantyMonths, 0);
    final AuthUser withMode = AuthUser.fromJson(<String, Object?>{
      ...u.toJson(),
      'district': 'Nilüfer',
      'workMode': 'WORKSHOP',
      'warrantyMonths': '6',
    });
    expect(withMode.district, 'Nilüfer');
    expect(withMode.workMode, 'WORKSHOP');
    expect(withMode.warrantyMonths, 6);
  });

  test('updateProfile changes the signed-in user and persists it', () async {
    final MemorySessionStore store = MemorySessionStore();
    final ProviderContainer c = await _signedIn(store, '5551234567');
    addTearDown(c.dispose);
    await c.read(authControllerProvider.notifier).updateProfile(
        const ProfileUpdate(
            fullName: 'Mehmet Usta',
            city: 'Ankara',
            handle: 'mehmet_elektrik',
            professionTitle: 'Elektrik'));
    final AuthUser u = c.read(authControllerProvider).user!;
    expect(u.displayName, 'Mehmet Usta');
    expect(u.handle, '@mehmet_elektrik');
    expect(u.city, 'Ankara');
    expect(u.isPro, isTrue, reason: 'role is kept');
    final Map<String, Object?> saved =
        (jsonDecode((await store.read('auth.user'))!) as Map)
            .cast<String, Object?>();
    expect(saved['professionTitle'], 'Elektrik');
  });

  testWidgets('edit screen validates, saves and reports',
      (WidgetTester tester) async {
    // Tall enough that Kaydet stays on screen below the error texts.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final MemorySessionStore store = MemorySessionStore();
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn(store, '5321234567')))!;
    addTearDown(c.dispose);
    bool saved = false;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: ProfileEditScreen(onSaved: () => saved = true)),
    ));
    expect(find.text('Kullanıcı adı'), findsOneWidget,
        reason: 'every account has a handle');
    expect(find.text('Meslek başlığı'), findsNothing, reason: 'customer');

    await tester.enterText(find.widgetWithText(TextField, 'Ad soyad'), 'A');
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    expect(find.text('Ad soyad 2-150 karakter olmalı.'), findsOneWidget);
    expect(saved, isFalse);

    await tester.enterText(
        find.widgetWithText(TextField, 'Ad soyad'), 'Ayşe Yılmaz');
    await tester.enterText(find.byKey(const Key('profile-handle')), 'Ayse.Y');
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    expect(find.text('Kullanıcı adı 2-64 karakter; harf, rakam ve alt çizgi.'),
        findsOneWidget);
    expect(saved, isFalse);

    await tester.enterText(find.byKey(const Key('profile-handle')), 'Ayse_Y');
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(saved, isTrue);
    expect(find.text('Profil güncellendi.'), findsOneWidget);
    expect(c.read(authControllerProvider).user!.displayName, 'Ayşe Yılmaz');
    expect(c.read(authControllerProvider).user!.handle, '@ayse_y');
    expect(c.read(authControllerProvider).user!.isPro, isFalse,
        reason: 'a handle does not make a pro');
  });

  testWidgets('bio is edited and saved for any account',
      (WidgetTester tester) async {
    final ProviderContainer c = (await tester
        .runAsync(() => _signedIn(MemorySessionStore(), '5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: ProfileEditScreen(onSaved: () {})),
    ));
    await tester.enterText(
        find.widgetWithText(TextField, 'Ad soyad'), 'Ayşe Yılmaz');
    await tester.enterText(
        find.widgetWithText(TextField, 'Biyografi'), 'Düğün fotoğrafçısıyım.');
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(c.read(authControllerProvider).user!.bio, 'Düğün fotoğrafçısıyım.');
  });
}
