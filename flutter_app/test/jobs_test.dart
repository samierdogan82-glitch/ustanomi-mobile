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
import 'package:ustanomi_flutter/features/jobs/visit_controls.dart';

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
    expect(j.statusLabel, 'İş onayı bekleniyor');
    expect(j.isFinal, isFalse);
    expect(j.withStatus('REFUNDED').isFinal, isTrue);
  });

  test('actions mirror the server ownership rules', () {
    expect(jobActionsFor('FUNDS_HELD_IN_POOL', isPro: true),
        <JobAction>[JobAction.start]);
    expect(jobActionsFor('WORK_IN_PROGRESS', isPro: true),
        <JobAction>[JobAction.markDone]);
    expect(jobActionsFor('WORK_IN_PROGRESS', isPro: true, workDone: true),
        isEmpty);
    expect(jobActionsFor('FUNDS_HELD_IN_POOL', isPro: false),
        <JobAction>[JobAction.dispute]);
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

  test('demo: işi bitirdim only on a started job; sets the review date',
      () async {
    final DemoJobsRepository repo = DemoJobsRepository();
    await expectLater(repo.markDone(2), throwsA(isA<ApiException>()),
        reason: 'not started yet');
    await repo.transition(2, 'WORK_IN_PROGRESS');
    await repo.markDone(2);
    final EscrowJob j =
        (await repo.myJobs()).firstWhere((EscrowJob j) => j.id == 2);
    expect(j.workDoneAt, isNotNull);
    expect(j.reviewDueAt!.difference(j.workDoneAt!).inDays, 7);
    expect(jobActionsFor(j.escrowStatus, isPro: true, workDone: true), isEmpty);
  });

  test('work_done_at is read as UTC', () {
    final EscrowJob j = EscrowJob.fromJson(<String, dynamic>{
      'id': 5,
      'escrow_status': 'WORK_IN_PROGRESS',
      'agreed_amount_cents': 1000,
      'work_done_at': '2026-12-01 10:00:00',
      'review_after_days': 9,
    });
    expect(j.workDoneAt, DateTime.utc(2026, 12, 1, 10).toLocal());
    expect(j.reviewAfterDays, 9);
    expect(j.reviewDueAt!.difference(j.workDoneAt!).inDays, 9);
  });

  testWidgets('early start needs a separate confirmation of the server text',
      (WidgetTester tester) async {
    final EscrowJob job = EscrowJob.fromJson(<String, Object?>{
      'id': 9,
      'title': 'Montaj',
      'visit': <String, Object?>{
        'early_prompt': <String, Object?>{
          'text': 'Bu işe özel metin',
          'version': 'v1'
        }
      },
    });
    expect(job.visit.blocked, isTrue);
    VisitAction? sent;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VisitControls(
                job: job,
                isPro: false,
                busy: false,
                onAction: (VisitAction action, DateTime? date) {
                  sent = action;
                }))));
    await tester.tap(find.text('Erken başlama onayı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bu işe özel metin'), findsOneWidget);
    expect(find.textContaining('v1'), findsOneWidget);
    expect(sent, isNull);
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(sent, VisitAction.earlyStart);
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
    expect(find.text('Uzmana (%88)'), findsOneWidget);
    expect(find.text('1.452,00 ₺'), findsOneWidget, reason: '88% of 1650');

    await tester.tap(find.text('Onayla ve öde'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Ödeme serbest bırakıldı'), findsOneWidget);
    expect(
        find.text(
            'Ödeme onaylandı. 1.452,00 ₺ uzmanın hak edişine eklendi; banka transferiyle ödenecek.'),
        findsOneWidget);
    expect(find.text('İşi onayla, ödemeyi serbest bırak'), findsNothing);
  });

  test('paid visit reads UTC time and protects an outstanding proposal', () {
    final EscrowJob job = EscrowJob.fromJson(<String, Object?>{
      'visit': <String, Object?>{
        'offer_by': 5,
        'offer_at': '2027-01-07T10:00:00Z',
        'revision': 3
      },
    });
    expect(job.visit.offerAt!.toUtc(), DateTime.utc(2027, 1, 7, 10));
    expect(job.visit.offerBy, 5);
    expect(job.visit.blocked, isTrue);
    expect(job.visit.refundPending, isFalse);
    expect(job.visit.revision, 3);
  });

  testWidgets(
      'customer can back out, then request a full refund without opening a dispute',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: JobsScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Usta gelmedi'), findsOneWidget);
    expect(find.text('Müşteriyi bulamadım'), findsNothing);
    await tester.tap(find.text('İşi iptal et'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kesintisiz iade'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İşi iptal et'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(find.text('İade bekleniyor'), findsOneWidget);
    expect(find.text('İade edildi'), findsNothing);
    expect(find.text('İşi iptal et'), findsNothing);
    expect(find.text('İtiraz et'), findsOneWidget,
        reason: 'Only the other job can be disputed');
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
    expect(find.text('Müşteriyi bulamadım'), findsOneWidget);
    expect(find.text('İşi iptal et'), findsNothing);
    expect(find.text('İtiraz et'), findsNothing);

    await tester.tap(find.text('İşe başla'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('İş başlatıldı.'), findsOneWidget);
    expect(find.text('İş devam ediyor'), findsNWidgets(2));
  });
}
