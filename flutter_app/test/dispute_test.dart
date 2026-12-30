import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/jobs/dispute_screen.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_screen.dart';
import 'package:ustanomi_flutter/features/messages/notifications_screen.dart';

const String kLongText = 'Pano kapağı takılmadı, kablolar açıkta kaldı.';

/// Signed-in demo container; [repo] is shared so the customer and the pro
/// see the same jobs, [picker] fakes the gallery.
Future<ProviderContainer> _signedIn(String phone,
    {JobsRepository? repo, List<String> picked = const <String>[]}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    if (repo != null) jobsRepositoryProvider.overrideWithValue(repo),
    disputePhotoPickerProvider.overrideWithValue(
        (int remaining) async => picked.take(remaining).toList()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester, [int ms = 400]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

class _StaticJobsController extends JobsController {
  _StaticJobsController(this._jobs);
  final List<EscrowJob> _jobs;

  @override
  Future<List<EscrowJob>> build() async => _jobs;
}

void main() {
  group('validators mirror includes/escrow-jobs.php', () {
    test('reason and 20+ chars required', () {
      expect(disputeDraftErrors(reasonCode: 'DAMAGE', description: kLongText),
          isEmpty);
      expect(disputeDraftErrors(reasonCode: null, description: kLongText),
          containsPair('reasonCode', 'Lütfen itiraz nedenini seçin.'));
      expect(disputeDraftErrors(reasonCode: 'LATE', description: kLongText),
          containsPair('reasonCode', 'Geçersiz itiraz nedeni.'));
      expect(disputeDraftErrors(reasonCode: 'DAMAGE', description: '  kısa '),
          containsPair('description', 'Sorunu en az 20 karakterle açıklayın.'));
      expect(disputeDraftErrors(reasonCode: 'DAMAGE', description: 'ş' * 20),
          isEmpty,
          reason: 'unicode counted per char');
      expect(disputeDraftErrors(reasonCode: 'DAMAGE', description: 'a' * 2001),
          contains('description'));
      expect(
          disputeDraftErrors(reasonCode: null, description: ''), hasLength(2));
    });

    test('reply rules and reason labels', () {
      expect(disputeReplyError('   '), 'Yanıt boş olamaz.');
      expect(disputeReplyError('Teslim ettim.'), isNull);
      expect(disputeReplyError('b' * 2001), isNotNull);
      expect(DisputeReason.byCode('OVERCHARGE')?.label, 'Fazla ücret istendi');
      expect(DisputeReason.byCode('X'), isNull);
      expect(DisputeReason.values.map((DisputeReason r) => r.code).toSet(),
          hasLength(6));
    });
  });

  test('DisputeDetail.fromJson reads action=dispute and builds the timeline',
      () {
    final DisputeDetail d = DisputeDetail.fromJson(<String, Object?>{
      'jobId': 7,
      'escrowStatus': 'DISPUTED',
      'case': <String, Object?>{
        'id': 3,
        'jobId': 7,
        'openedByUserId': 1,
        'reasonCode': 'DAMAGE',
        'description': 'Boru patladı.',
        'status': 'PRO_REPLIED',
        'proReply': 'Boru zaten çürüktü.',
        'repliedAt': '2026-11-30 12:00:00',
        'createdAt': '2026-11-30 10:00:00',
      },
      'evidence': <Object?>[
        <String, Object?>{
          'id': 11,
          'uploaderUserId': 1,
          'url': 'https://x.test/uploads/documents/a.jpg',
          'mime': 'image/jpeg',
          'createdAt': '2026-11-30 10:01:00',
        },
      ],
      'decision': <String, Object?>{
        'finalDecision': 'PARTIAL_SETTLEMENT',
        'refundKurus': 50000,
        'payoutKurus': 88000,
        'feeKurus': 12000,
        'reason': 'Her iki taraf da kusurlu.',
        'createdAt': '2026-12-01 09:00:00',
      },
    });
    expect(d.disputeCase?.reasonLabel, 'Hasar oluştu');
    expect(d.disputeCase?.hasReply, isTrue);
    expect(d.disputeCase?.canReply, isFalse);
    expect(d.disputeCase?.createdAt.isUtc, isFalse, reason: 'local time');
    expect(d.evidence.single.isRemote, isTrue);
    expect(d.decision?.payoutKurus, 88000);

    final List<DisputeTimelineEntry> tl = disputeTimeline(d);
    expect(tl.map((DisputeTimelineEntry e) => e.key),
        <String>['opened', 'pro_reply', 'decision']);
    expect(tl[0].body, 'Hasar oluştu · Boru patladı.');
    expect(tl[1].title, 'Uzman yanıtladı');
    expect(tl[1].body, 'Boru zaten çürüktü.');
    expect(tl[2].done, isTrue);
    expect(tl[2].body, startsWith('Kısmi uzlaşma'));
    expect(tl[2].body, endsWith('Her iki taraf da kusurlu.'));

    final DisputeDetail none = DisputeDetail.fromJson(<String, Object?>{
      'jobId': 7,
      'escrowStatus': 'WORK_IN_PROGRESS',
      'case': null,
      'evidence': <Object?>[],
      'decision': null,
    });
    expect(none.disputeCase, isNull);
    expect(disputeTimeline(none), isEmpty);
  });

  test('demo repository: dispute needs a reason, pro replies once', () async {
    final DemoJobsRepository repo = DemoJobsRepository();
    await expectLater(
        repo.transition(1, 'DISPUTED'), throwsA(isA<ApiException>()),
        reason: 'plain transition cannot dispute');
    await expectLater(
        repo.openDispute(1, reasonCode: 'DAMAGE', description: 'kısa'),
        throwsA(isA<ApiException>()));
    expect((await repo.dispute(1)).disputeCase, isNull);

    expect(
        await repo.openDispute(1,
            reasonCode: 'INCOMPLETE', description: kLongText),
        'DISPUTED');
    final DisputeDetail d = await repo.dispute(1);
    expect(d.escrowStatus, 'DISPUTED');
    expect(d.disputeCase?.status, 'OPEN');
    expect(d.disputeCase?.openedByUserId, 1);
    expect(disputeTimeline(d)[1].title, 'Uzman yanıtı bekleniyor');

    await expectLater(repo.disputeReply(1, ''), throwsA(isA<ApiException>()));
    await repo.disputeReply(1, 'Yarın tamamlıyorum.');
    final DisputeDetail replied = await repo.dispute(1);
    expect(replied.disputeCase?.status, 'PRO_REPLIED');
    expect(disputeTimeline(replied)[1].body, 'Yarın tamamlıyorum.');
    await expectLater(
        repo.disputeReply(1, 'Tekrar.'), throwsA(isA<ApiException>()),
        reason: 'only once');

    await repo.uploadEvidence(1, '/tmp/a.jpg');
    expect((await repo.dispute(1)).evidence, hasLength(1));
    await expectLater(repo.dispute(99), throwsA(isA<ApiException>()));
  });

  test('notification deep link to the dispute screen is accepted', () {
    expect(notificationRouteFor('/jobs/17/dispute'), '/jobs/17/dispute');
    expect(notificationRouteFor('/jobs/17/dispute/x'), isNull);
  });

  testWidgets(
      'customer opens a dispute with a reason; the job shows İtiraz açıldı and the pro reply lands in the timeline',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final DemoJobsRepository repo = DemoJobsRepository();
    final ProviderContainer customer = (await tester.runAsync(() => _signedIn(
        '5321234567',
        repo: repo,
        picked: <String>['/no/such/a.jpg', '/no/such/b.jpg'])))!;
    addTearDown(customer.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: customer, child: const MaterialApp(home: JobsScreen())));
    await _settle(tester, 300);
    // Started job first; the paid-but-not-started one can be disputed too (K15).
    expect(find.text('İtiraz et'), findsNWidgets(2));
    await tester.tap(find.text('İtiraz et').first);
    await _settle(tester);
    expect(find.text('Uyuşmazlık merkezi'), findsOneWidget);
    expect(find.text('İtiraz aç'), findsOneWidget);

    // Validation first: nothing chosen, nothing written.
    await tester.tap(find.text('İtiraz aç'));
    await tester.pump();
    expect(find.text('Lütfen itiraz nedenini seçin.'), findsOneWidget);
    expect(find.text('Sorunu en az 20 karakterle açıklayın.'), findsOneWidget);

    await tester.tap(find.text('Hasar oluştu'));
    await tester.pump();
    expect(find.text('Lütfen itiraz nedenini seçin.'), findsNothing);
    await tester.enterText(find.byType(TextField), kLongText);
    await tester.pump();

    // Two photos from the (fake) gallery.
    await tester.tap(find.bySemanticsLabel('Fotoğraf ekle'));
    await tester.pump();
    expect(find.text('Fotoğraflar (2/5)'), findsOneWidget);

    await tester.tap(find.text('İtiraz aç'));
    await _settle(tester, 400);
    await _settle(tester, 400);
    expect(find.text('İtiraz açıldı, 2 fotoğraf eklendi.'), findsOneWidget);
    // The form became the detail view.
    expect(find.text('Zaman çizelgesi'), findsOneWidget);
    expect(find.text('İtiraz açıldı'), findsOneWidget);
    expect(find.text('Hasar oluştu · $kLongText'), findsOneWidget);
    expect(find.text('Uzman yanıtı bekleniyor'), findsOneWidget);
    expect(find.text('Kanıtlar (2/5)'), findsOneWidget);
    expect(find.text('Yanıtı gönder'), findsNothing, reason: 'customer view');

    // Back on the list the job is disputed and links to the detail.
    await tester.pageBack();
    await _settle(tester, 600);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Zaman çizelgesi'), findsNothing, reason: 'popped');
    expect(find.text('İtiraz açıldı'), findsOneWidget);
    expect(find.text('İtiraz detayı'), findsOneWidget);
    // Only the not-started job still offers it.
    expect(find.text('İtiraz et'), findsOneWidget);

    // The pro answers from the same shared demo repository (fresh tree, so
    // the customer's snackbar queue is gone).
    await tester.pumpWidget(const SizedBox());
    final ProviderContainer pro =
        (await tester.runAsync(() => _signedIn('5551234567', repo: repo)))!;
    addTearDown(pro.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: pro,
        child: const MaterialApp(home: DisputeScreen(jobId: 1))));
    await _settle(tester, 300);
    expect(find.text('Uzman yanıtı bekleniyor'), findsOneWidget);
    expect(find.text('Yanıtı gönder'), findsOneWidget);

    await tester.tap(find.text('Yanıtı gönder'));
    await tester.pump();
    expect(find.text('Yanıt boş olamaz.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Kapağı yarın takıyorum.');
    await tester.tap(find.text('Yanıtı gönder'));
    await _settle(tester, 300);
    await _settle(tester, 300);
    expect(find.text('Yanıtın müşteriye iletildi.'), findsOneWidget);
    expect(find.text('Uzman yanıtladı'), findsOneWidget);
    expect(find.text('Kapağı yarın takıyorum.'), findsOneWidget);
    expect(find.text('Destek ekibi inceliyor'), findsOneWidget);
    expect(find.text('Yanıtı gönder'), findsNothing, reason: 'one reply only');
    expect(find.text('Karar bekleniyor'), findsOneWidget);
  });

  testWidgets(
      'paid but never started: the customer gets the form and can dispute',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final DemoJobsRepository repo = DemoJobsRepository();
    final ProviderContainer customer =
        (await tester.runAsync(() => _signedIn('5321234567', repo: repo)))!;
    addTearDown(customer.dispose);
    // Demo job 2 is paid (money in the pool) and the pro has not started.
    expect(
        (await tester.runAsync(repo.myJobs))!
            .firstWhere((EscrowJob j) => j.id == 2)
            .escrowStatus,
        'FUNDS_HELD_IN_POOL');

    await tester.pumpWidget(UncontrolledProviderScope(
        container: customer,
        child: const MaterialApp(home: DisputeScreen(jobId: 2))));
    await _settle(tester, 300);
    expect(find.text('Bu iş için açık bir itiraz yok.'), findsNothing);
    expect(find.text('İtiraz aç'), findsOneWidget);

    await tester.tap(find.text('İşe başlanmadı'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first,
        'Ödeme yaptım, usta bir haftadır işe başlamadı.');
    await tester.pump();
    await tester.ensureVisible(find.text('İtiraz aç'));
    await tester.tap(find.text('İtiraz aç'));
    // The demo repository answers on (fake) timers: the request, then the
    // reload of the job list and of the dispute.
    await _settle(tester);
    await _settle(tester);
    await _settle(tester);
    expect(find.text('İtiraz aç'), findsNothing, reason: 'the case is open');

    expect(
        (await tester.runAsync(repo.myJobs))!
            .firstWhere((EscrowJob j) => j.id == 2)
            .escrowStatus,
        'DISPUTED');
  });

  testWidgets('the pro of a paid, not started job gets no dispute form',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer pro =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(pro.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: pro,
        child: const MaterialApp(home: DisputeScreen(jobId: 2))));
    await _settle(tester, 300);
    expect(find.text('Bu iş için açık bir itiraz yok.'), findsOneWidget);
    expect(find.text('İtiraz aç'), findsNothing);
  });

  testWidgets('pro cannot open a dispute; no case shows a notice',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer pro =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(pro.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: pro,
        child: const MaterialApp(home: DisputeScreen(jobId: 1))));
    await _settle(tester, 300);
    expect(find.text('Bu iş için açık bir itiraz yok.'), findsOneWidget);
    expect(find.text('İtiraz aç'), findsNothing);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: pro,
        child: const MaterialApp(home: DisputeScreen(jobId: 99))));
    await _settle(tester, 300);
    // The screen now also asks the dispute endpoint for the job (one more
    // round trip) before giving up.
    await _settle(tester, 300);
    expect(find.text('İş kaydı bulunamadı.'), findsOneWidget);
  });

  test('disputeTimeline resolves without decision row using decisionNote', () {
    final DisputeDetail d = DisputeDetail.fromJson(<String, Object?>{
      'jobId': 9,
      'escrowStatus': 'CUSTOMER_APPROVED_RELEASED',
      'case': <String, Object?>{
        'id': 4,
        'jobId': 9,
        'openedByUserId': 1,
        'reasonCode': 'INCOMPLETE',
        'description': 'Eksik parça kaldı.',
        'status': 'RESOLVED_PRO',
        'decisionNote': 'Müşteri ödemeyi onayladı.',
        'resolvedAt': '2026-12-02 10:00:00',
        'createdAt': '2026-12-01 10:00:00',
      },
      'evidence': <Object?>[],
      'decision': null,
    });
    final List<DisputeTimelineEntry> tl = disputeTimeline(d);
    expect(tl[2].done, isTrue);
    expect(tl[2].title, 'Uzman lehine sonuçlandı');
    expect(tl[2].body, 'Müşteri ödemeyi onayladı.');
    expect(tl[2].at, isNotNull);
  });

  test('DisputeDetail parses per-party evidence quota independently of total',
      () {
    final DisputeDetail d = DisputeDetail.fromJson(<String, Object?>{
      'jobId': 7,
      'escrowStatus': 'DISPUTED',
      'myEvidenceCount': 0,
      'evidenceMax': 5,
      'evidenceRemaining': 5,
      'evidence': <Object?>[
        for (int i = 1; i <= 5; i++)
          <String, Object?>{
            'id': i,
            'uploaderUserId': 1,
            'url': 'https://x.test/uploads/documents/$i.jpg',
            'mime': 'image/jpeg',
            'createdAt': '2026-11-30 10:0$i:00',
          },
      ],
    });
    expect(d.evidence, hasLength(5));
    expect(d.myEvidenceCount, 0);
    expect(d.evidenceMax, 5);
    expect(d.evidenceRemaining, 5);
    expect(d.remainingSlots, 5);
  });

  testWidgets('K13: pro who ordered the job as customer sees the dispute form',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer proAsCustomer =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(proAsCustomer.dispose);
    final int myId = proAsCustomer.read(authControllerProvider).user!.id;
    final EscrowJob ownOrder = EscrowJob(
      id: 77,
      requestCode: 'UST-77',
      customerId: myId,
      masterId: 999,
      category: 'Tesisat',
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Kendi siparişim',
      description: 'Müşteri sıfatıyla verdiğim iş',
      amountKurus: 150000,
      escrowStatus: 'FUNDS_HELD_IN_POOL',
    );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: proAsCustomer,
      child: ProviderScope(
        overrides: [
          jobsProvider
              .overrideWith(() => _StaticJobsController(<EscrowJob>[ownOrder])),
          disputeProvider(77).overrideWith((Ref _) async => DisputeDetail(
                jobId: 77,
                escrowStatus: 'FUNDS_HELD_IN_POOL',
                job: ownOrder,
              )),
        ],
        child: const MaterialApp(home: DisputeScreen(jobId: 77)),
      ),
    ));
    await _settle(tester, 200);
    expect(find.text('Bu iş için açık bir itiraz yok.'), findsNothing);
    expect(find.text('İtiraz aç'), findsOneWidget);
  });

  testWidgets(
      'pro can still add evidence when customer already uploaded 5 photos',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer pro =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(pro.dispose);
    final EscrowJob job = EscrowJob(
      id: 88,
      requestCode: 'UST-88',
      customerId: 1,
      masterId: pro.read(authControllerProvider).user!.id,
      category: 'Elektrik',
      city: 'Konya',
      district: 'Karatay',
      title: 'Kanıt kotası testi',
      description: 'Müşteri 5 fotoğraf yükledi',
      amountKurus: 200000,
      escrowStatus: 'DISPUTED',
    );
    final DisputeDetail detail = DisputeDetail.fromJson(<String, Object?>{
      'jobId': 88,
      'escrowStatus': 'DISPUTED',
      'myEvidenceCount': 0,
      'evidenceMax': 5,
      'evidenceRemaining': 5,
      'case': <String, Object?>{
        'id': 8,
        'jobId': 88,
        'openedByUserId': 1,
        'reasonCode': 'DAMAGE',
        'description': 'Hasar oluştuğunu iddia ediyorum.',
        'status': 'OPEN',
        'createdAt': '2026-12-01 10:00:00',
      },
      'evidence': <Object?>[
        for (int i = 1; i <= 5; i++)
          <String, Object?>{
            'id': i,
            'uploaderUserId': 1,
            'url': '/no/such/$i.jpg',
            'mime': 'image/jpeg',
            'createdAt': '2026-12-01 10:0$i:00',
          },
      ],
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: pro,
      child: ProviderScope(
        overrides: [
          jobsProvider
              .overrideWith(() => _StaticJobsController(<EscrowJob>[job])),
          disputeProvider(88).overrideWith((Ref _) async => detail),
        ],
        child: const MaterialApp(home: DisputeScreen(jobId: 88)),
      ),
    ));
    await _settle(tester, 200);
    expect(find.text('Kanıtlar (5) · Senin eklediklerin 0/5'), findsOneWidget);
    expect(find.bySemanticsLabel('Fotoğraf ekle'), findsOneWidget);
  });
}
