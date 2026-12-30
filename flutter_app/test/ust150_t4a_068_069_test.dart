import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_screen.dart';
import 'package:ustanomi_flutter/features/jobs/payment_preview_screens.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';

class _RecordingJobsRepository implements JobsRepository {
  final List<String> calls = <String>[];
  List<EscrowJob> liveJobs = const <EscrowJob>[];

  @override
  Future<List<EscrowJob>> myJobs() async {
    calls.add('myJobs');
    return liveJobs;
  }

  @override
  Future<String> transition(int jobId, String nextStatus) async {
    calls.add('transition:$jobId:$nextStatus');
    return nextStatus;
  }

  @override
  Future<void> changeVisit(EscrowJob job, VisitAction action,
      {required bool isPro, DateTime? date}) async {
    calls.add('changeVisit:${job.id}:${action.code}');
  }

  @override
  Future<void> markDone(int jobId) async {
    calls.add('markDone:$jobId');
  }

  @override
  Future<String> openDispute(int jobId,
      {required String reasonCode, required String description}) async {
    calls.add('openDispute:$jobId:$reasonCode');
    return 'DISPUTED';
  }

  @override
  Future<void> disputeReply(int jobId, String reply) async {
    calls.add('disputeReply:$jobId');
  }

  @override
  Future<DisputeDetail> dispute(int jobId) async {
    calls.add('dispute:$jobId');
    throw UnimplementedError();
  }

  @override
  Future<JobReceipt> receipt(int jobId) async {
    calls.add('receipt:$jobId');
    throw UnimplementedError();
  }

  @override
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
      {void Function(double progress)? onProgress}) async {
    calls.add('uploadEvidence:$jobId');
    throw UnimplementedError();
  }
}

const Offer _syntheticOffer = Offer(
  offerId: 502,
  leadId: 44,
  proUserId: 102,
  subMerchantId: 'sub_burak_102',
  proDisplayName: 'Burak Kaya',
  category: 'Elektrik',
  priceKurus: 275000,
  estimatedDuration: '2 saat',
  warrantyLabel: '30 gün işçilik',
  proposalNote: 'Sigorta panosu yenileme.',
  state: 'PENDING',
  proHandle: 'burak.usta',
);

EscrowJob _job({
  int id = 9001,
  String title = 'Pano yenileme',
  String status = 'FUNDS_HELD_IN_POOL',
  DateTime? workDoneAt,
}) =>
    EscrowJob(
      id: id,
      requestCode: 'US-$id',
      customerId: 1,
      masterId: 102,
      category: 'Elektrik',
      city: 'Konya',
      district: 'Meram',
      title: title,
      description: 'Test işi.',
      amountKurus: 275000,
      escrowStatus: status,
      workDoneAt: workDoneAt,
      paymentReference: 'TX-$id',
      proName: 'Burak Kaya',
      proHandle: 'burak.usta',
      customerName: 'Müşteri',
    );

Widget _wrap(
  Widget child, {
  required _RecordingJobsRepository repo,
  bool localSample = false,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: <dynamic>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      jobsRepositoryProvider.overrideWithValue(repo),
      localSampleMediaProvider.overrideWithValue(localSample),
    ].cast(),
    child: MaterialApp(
      key: UniqueKey(),
      theme: buildUstanomiTheme(),
      home: child,
    ),
  );
}

void main() {
  testWidgets(
      '068 _resolveJob never returns mismatched initialJob on empty or demo routes',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();
    final EscrowJob wrongJob = _job(id: 9001, title: 'YANLIS_IS_9001');

    // Non-synthetic route with mismatched initialJob fails closed
    await tester.pumpWidget(
      _wrap(
        JobTracking068Screen(jobId: 777, initialJob: wrongJob),
        repo: repo,
        localSample: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('İş kaydı bulunamadı.'), findsOneWidget);
    expect(find.textContaining('YANLIS_IS_9001'), findsNothing);

    // Demo id route with explicit mismatched initialJob must also fail closed
    await tester.pumpWidget(
      _wrap(
        JobTracking068Screen(jobId: 2048, initialJob: wrongJob),
        repo: repo,
        localSample: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('İş kaydı bulunamadı.'), findsOneWidget);
    expect(find.textContaining('YANLIS_IS_9001'), findsNothing);
    expect(find.textContaining('Dolap montajı'), findsNothing);
  });

  testWidgets(
      '068 _resolveJob resolves matching live job instead of mismatched initialJob',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository()
      ..liveJobs = <EscrowJob>[
        _job(id: 777, title: 'DOGRU_CANLI_IS_777'),
      ];
    final EscrowJob wrongJob = _job(id: 9001, title: 'YANLIS_IS_9001');

    await tester.pumpWidget(
      _wrap(
        JobTracking068Screen(jobId: 777, initialJob: wrongJob),
        repo: repo,
        localSample: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DOGRU_CANLI_IS_777 · US-777'), findsOneWidget);
    expect(find.textContaining('YANLIS_IS_9001'), findsNothing);
  });

  testWidgets(
      '068/069 delivered synthetic preview shows Teslimi incele and triggers ZERO repo/network calls on all actions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        const JobTracking068Screen(jobId: 2049, isSyntheticPreview: true),
        repo: repo,
        localSample: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(find.text('Usta teslimi bildirdi'), findsOneWidget);
    expect(find.text('Müşteri teslim onayı bekleniyor'), findsOneWidget);
    expect(repo.calls, isEmpty);

    // Open 069 İşlemler
    await tester.tap(find.byKey(const Key('job-068-actions-cta')));
    await tester.pumpAndSettle();

    // Matches 069 reference PNG items + height (~74% of 844)
    expect(
        find.byKey(const Key('job-069-action-visitInfo')), findsOneWidget);
    expect(find.byKey(const Key('job-069-action-inspectDelivery')),
        findsOneWidget);
    expect(find.byKey(const Key('job-069-action-receipt')), findsOneWidget);
    expect(find.byKey(const Key('job-069-action-reportIssue')),
        findsOneWidget);
    expect(find.byKey(const Key('job-069-action-support')), findsOneWidget);
    expect(find.byKey(const Key('job-069-action-cancelRefund')), findsNothing);
    expect(find.byKey(const Key('job-069-back-cta')), findsOneWidget);

    final double sheetTop =
        tester.getTopLeft(find.byType(BottomSheet)).dy;
    final double sheetHeightRatio = (844.0 - sheetTop) / 844.0;
    expect(sheetHeightRatio, greaterThanOrEqualTo(0.70));

    // Tap Teslimi incele -> must NOT open approval dialog or call apply()
    await tester.tap(find.byKey(const Key('job-069-action-inspectDelivery')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-synthetic-notice-inspectDelivery')),
        findsOneWidget);
    expect(find.text('İşi onayla, ödemeyi serbest bırak'), findsNothing);
    expect(repo.calls, isEmpty);

    // Tap every other action on 069 -> ZERO repo calls
    for (final Job069ActionKind kind in <Job069ActionKind>[
      Job069ActionKind.visitInfo,
      Job069ActionKind.receipt,
      Job069ActionKind.reportIssue,
      Job069ActionKind.support,
    ]) {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-068-actions-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('job-069-action-${kind.name}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('job-069-synthetic-notice-${kind.name}')),
          findsOneWidget);
      expect(repo.calls, isEmpty);
    }
  });

  testWidgets(
      '068/069 FUNDS_HELD_IN_POOL synthetic preview shows İşi iptal et and triggers ZERO repo calls when tapped',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        const JobTracking068Screen(jobId: 2048, isSyntheticPreview: true),
        repo: repo,
        localSample: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('job-068-actions-cta')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-action-cancelRefund')),
        findsOneWidget);
    expect(find.byKey(const Key('job-069-action-inspectDelivery')),
        findsNothing);

    await tester.tap(find.byKey(const Key('job-069-action-cancelRefund')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-synthetic-notice-cancelRefund')),
        findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      '066 confirmedPaid -> 068 -> 069 flow remains strictly synthetic with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        PaymentChecking066Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-4401',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.confirmedPaid,
            confirmedJob: _job(
              id: 4401,
              title: 'Pano yenileme',
              status: 'WORK_IN_PROGRESS',
              workDoneAt: DateTime(2026, 12, 27, 15, 0),
            ),
          ),
        ),
        repo: repo,
        localSample: false,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('checking-view-status-cta')));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await tester.tap(find.byKey(const Key('job-068-actions-cta')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('job-069-action-inspectDelivery')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-synthetic-notice-inspectDelivery')),
        findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: synthetic /jobs/2049 route without localSample never leaks demo records',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        const JobTracking068Screen(jobId: 2049, isSyntheticPreview: true),
        repo: repo,
        localSample: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('İş kaydı bulunamadı.'), findsOneWidget);
    expect(find.textContaining('Dolap montajı'), findsNothing);
    expect(repo.calls, isEmpty);
  });
}
