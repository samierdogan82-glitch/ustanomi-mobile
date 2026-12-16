import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';

Future<ProviderContainer> _signedIn(WidgetTester tester, String phone) async {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    jobsRepositoryProvider.overrideWithValue(DemoJobsRepository()),
  ]);
  addTearDown(c.dispose);
  await tester.runAsync(() async {
    final AuthController a = c.read(authControllerProvider.notifier);
    await a.requestCode(rawPhone: phone);
    await a.verify(kDemoOtp, ageConfirmed: true);
  });
  await tester.pumpWidget(UncontrolledProviderScope(
      container: c, child: const MaterialApp(home: ProfileScreen())));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  return c;
}

String _subtitleOf(WidgetTester tester, Key key) =>
    tester.widget<ShortcutTile>(find.byKey(key)).subtitle ?? '';

void main() {
  testWidgets('customer: requests with waiting offers, money held in jobs',
      (WidgetTester tester) async {
    await _signedIn(tester, '5321234567');
    expect(_subtitleOf(tester, const Key('profile-requests')),
        '1 açık · 3 teklif');
    expect(
        tester
            .widget<ShortcutTile>(find.byKey(const Key('profile-requests')))
            .badge,
        3);
    // Demo: two active jobs, 1.650 + 2.400 TL in the pool.
    expect(_subtitleOf(tester, const Key('profile-jobs')),
        '2 aktif · 4.050,00 ₺ PayTR\'de bekliyor');
    expect(find.text('Yeni talep oluştur'), findsOneWidget);
    expect(find.text('Kazancım'), findsNothing);
  });

  testWidgets('pro: net earnings waiting in the pool, no customer shortcuts',
      (WidgetTester tester) async {
    await _signedIn(tester, '5551234567');
    expect(find.text('Kazancım'), findsOneWidget);
    expect(find.text('Bekleyen ödeme'), findsOneWidget);
    // 88% of 4.050 TL is still held; nothing released yet.
    expect(
        find.descendant(
            of: find.byKey(const Key('earn-pending')),
            matching: find.text('3.564,00 ₺')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('earn-released')),
            matching: find.text('0,00 ₺')),
        findsOneWidget);
    expect(_subtitleOf(tester, const Key('profile-jobs')), '2 aktif iş');
    expect(find.byKey(const Key('profile-leads')), findsOneWidget);
    expect(find.text('Yeni talep oluştur'), findsNothing);
  });
}
