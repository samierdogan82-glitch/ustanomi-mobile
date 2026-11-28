import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_screen.dart';

Future<ProviderContainer> _signedIn(String phone) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

void main() {
  test('EscrowJob.fromJson reads escrow_jobs.php snake_case rows', () {
    final EscrowJob j = EscrowJob.fromJson(<String, Object?>{
      'id': 4,
      'request_code': 'JOB-5-9',
      'customer_id': 7,
      'master_id': 12,
      'category': 'Elektrik',
      'city': 'İstanbul',
      'district': '',
      'title': 'Pano',
      'description': 'd',
      'agreed_amount_cents': 165000,
      'escrow_status': 'FUNDS_HELD_IN_POOL',
      'created_at': '2026-11-28 10:00:00',
    });
    expect(j.amountKurus, 165000);
    expect(j.masterId, 12);
    expect(j.statusLabel, 'Güvenli havuzda');
    expect(j.isFinal, isFalse);
    expect(j.withStatus('REFUNDED').isFinal, isTrue);
  });

  test('actions mirror the server ownership rules', () {
    expect(jobActionsFor('FUNDS_HELD_IN_POOL', isPro: true),
        <JobAction>[JobAction.start]);
    expect(jobActionsFor('WORK_IN_PROGRESS', isPro: true), isEmpty);
    expect(jobActionsFor('WORK_IN_PROGRESS', isPro: false),
        <JobAction>[JobAction.approve, JobAction.dispute]);
    expect(jobActionsFor('DISPUTED', isPro: false),
        <JobAction>[JobAction.approve]);
    expect(jobActionsFor('CUSTOMER_APPROVED_RELEASED', isPro: false), isEmpty);
  });

  test('demo repository enforces the escrow state machine', () async {
    final DemoJobsRepository repo = DemoJobsRepository();
    expect(await repo.transition(2, 'WORK_IN_PROGRESS'), 'WORK_IN_PROGRESS');
    await expectLater(
        repo.transition(2, 'FUNDS_HELD_IN_POOL'), throwsA(isA<ApiException>()));
    expect(await repo.transition(2, 'CUSTOMER_APPROVED_RELEASED'),
        'CUSTOMER_APPROVED_RELEASED');
    await expectLater(
        repo.transition(2, 'DISPUTED'), throwsA(isA<ApiException>()));
    expect((await repo.myJobs()).firstWhere((EscrowJob j) => j.id == 2).isFinal,
        isTrue);
  });

  testWidgets('customer approves work and the money is released',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: JobsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('İş devam ediyor'), findsOneWidget);
    expect(find.text('İşe başla'), findsNothing, reason: 'customer view');

    await tester.tap(find.text('İşi onayla, ödemeyi serbest bırak'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ustaya (%88)'), findsOneWidget);
    expect(find.text('1.452,00 ₺'), findsOneWidget, reason: '88% of 1650');

    await tester.tap(find.text('Onayla ve öde'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Ödeme serbest bırakıldı'), findsOneWidget);
    expect(find.text('1.452,00 ₺ ustaya aktarıldı.'), findsOneWidget);
    expect(find.text('İşi onayla, ödemeyi serbest bırak'), findsNothing);
  });

  testWidgets('pro starts a job held in the pool', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: JobsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('İşe başla'), findsOneWidget);
    expect(find.text('Sorun bildir'), findsNothing);

    await tester.tap(find.text('İşe başla'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('İş başlatıldı.'), findsOneWidget);
    expect(find.text('İş devam ediyor'), findsNWidgets(2));
  });
}
