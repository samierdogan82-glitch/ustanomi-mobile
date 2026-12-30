import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';
import 'package:ustanomi_flutter/features/jobs/settlement_preview_screens.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(this._user);
  final AuthUser? _user;

  @override
  AuthState build() => _user == null
      ? const AuthState()
      : AuthState(step: OtpStep.verified, user: _user);
}

class _RecordingJobsRepository implements JobsRepository {
  final List<String> calls = <String>[];

  @override
  Future<List<EscrowJob>> myJobs() async {
    calls.add('myJobs');
    return const <EscrowJob>[];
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

const AuthUser _assignedPro = AuthUser(
  id: 2,
  displayName: 'Emre Yılmaz',
  role: 'MASTER',
  handle: '@emre.marangoz',
  isVerifiedMaster: true,
);

EscrowJob _job({
  String status = 'CUSTOMER_APPROVED_RELEASED',
  PaidVisit visit = const PaidVisit(),
}) =>
    EscrowJob(
      id: 2048,
      requestCode: 'US-2048',
      customerId: 1,
      masterId: 2,
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Dolap montajı',
      description: 'Üç kapağın montajı.',
      amountKurus: 250000,
      escrowStatus: status,
      workDoneAt: DateTime(2026, 12, 27, 14, 0),
      visit: visit,
      paymentReference: 'US-2048',
      proName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
      customerName: 'Elif Kaya',
    );

const BankTransferMatch _matchedBank = BankTransferMatch(
  status: BankPayoutMatchStatus.matched,
  requestCode: 'US-2048',
  payoutAmountKurus: 220000,
  matchedProId: 2,
  bankRecordCode: 'BN-82',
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
      authControllerProvider
          .overrideWith(() => _FixedAuthController(_assignedPro)),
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

void _assertNoSuccessMarkers(WidgetTester tester) {
  expect(find.textContaining('Ödeme tamamlandı'), findsNothing);
  expect(find.textContaining('tamamlandı'), findsNothing);
  expect(find.textContaining('ödendi'), findsNothing);
  expect(find.textContaining('Banka sonucu doğrulandı'), findsNothing);
  expect(find.byIcon(Icons.check_rounded), findsNothing);
  expect(find.byIcon(Icons.verified_outlined), findsNothing);
}

void main() {
  testWidgets(
      '080 negative states (missing, pending, mismatched, payoutHeldInReview, refundPending) never show success title, checkmarks, or paid copy, with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    // 1. Missing / non-demo data branch
    await tester.pumpWidget(
      _wrap(const PayoutCompleted080Screen(), repo: repo, localSample: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aktarım durumu'), findsOneWidget);
    expect(find.text('Önizleme verisi bulunamadı.'), findsOneWidget);
    _assertNoSuccessMarkers(tester);

    // 2. Pending bank transfer
    await tester.pumpWidget(
      _wrap(
        PayoutCompleted080Screen(
          args: SettlementPreviewArgs(
            job: _job(),
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.pending,
              requestCode: 'US-2048',
              payoutAmountKurus: 220000,
              matchedProId: 2,
              bankRecordCode: '',
            ),
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aktarım beklemede'), findsOneWidget);
    expect(find.text('Banka sonucu henüz netleşmedi.'), findsOneWidget);
    _assertNoSuccessMarkers(tester);

    // 3. Mismatched bank amount
    await tester.pumpWidget(
      _wrap(
        PayoutCompleted080Screen(
          args: SettlementPreviewArgs(
            job: _job(),
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.matched,
              requestCode: 'US-2048',
              payoutAmountKurus: 200000,
              matchedProId: 2,
              bankRecordCode: 'BN-82',
            ),
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aktarım eşleşmedi'), findsOneWidget);
    expect(find.text('Banka sonucu eşleşmedi.'), findsOneWidget);
    _assertNoSuccessMarkers(tester);

    // 4. payoutHeldInReview == true EVEN with matched BankTransferMatch -> blocked on 079 & 080
    await tester.pumpWidget(
      _wrap(
        ProPayouts079Screen(
          args: SettlementPreviewArgs(
            job: _job(),
            payoutHeldInReview: true,
            bankMatch: _matchedBank,
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('payout-079-result-cta')))
          .onPressed,
      isNull,
    );

    await tester.pumpWidget(
      _wrap(
        PayoutCompleted080Screen(
          args: SettlementPreviewArgs(
            job: _job(),
            payoutHeldInReview: true,
            bankMatch: _matchedBank,
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aktarım beklemede'), findsOneWidget);
    expect(
        find.text('Aktarım incelemede veya iade sürecinde.'), findsOneWidget);
    _assertNoSuccessMarkers(tester);

    // 5. refundPending == true EVEN with matched BankTransferMatch -> blocked on 079 & 080
    await tester.pumpWidget(
      _wrap(
        ProPayouts079Screen(
          args: SettlementPreviewArgs(
            job: _job(visit: const PaidVisit(issue: 'CANCELLED')),
            bankMatch: _matchedBank,
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('payout-079-result-cta')))
          .onPressed,
      isNull,
    );

    await tester.pumpWidget(
      _wrap(
        PayoutCompleted080Screen(
          args: SettlementPreviewArgs(
            job: _job(visit: const PaidVisit(issue: 'CANCELLED')),
            bankMatch: _matchedBank,
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aktarım beklemede'), findsOneWidget);
    expect(
        find.text('Aktarım incelemede veya iade sürecinde.'), findsOneWidget);
    _assertNoSuccessMarkers(tester);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      '079->080 positive flow transitions ONLY on verified match and preserves job/amount/bank record with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        ProPayouts079Screen(
          args: SettlementPreviewArgs(
            job: _job(),
            payoutHeldInReview: false,
            bankMatch: _matchedBank,
          ),
        ),
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    final FilledButton cta079 = tester.widget<FilledButton>(
      find.byKey(const Key('payout-079-result-cta')),
    );
    expect(cta079.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('payout-079-result-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme tamamlandı'), findsOneWidget);
    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(find.text('2.200 TL'), findsOneWidget);
    expect(find.text('Banka sonucu doğrulandı'), findsOneWidget);
    expect(find.text('Örnek kayıt BN-82'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsWidgets);
    expect(repo.calls, isEmpty);
  });
}
