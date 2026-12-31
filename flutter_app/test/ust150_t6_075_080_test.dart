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

const AuthUser _customer =
    AuthUser(id: 1, displayName: 'Elif Kaya', role: 'CUSTOMER');
const AuthUser _assignedPro = AuthUser(
    id: 2,
    displayName: 'Emre Yılmaz',
    role: 'MASTER',
    handle: '@emre.marangoz',
    isVerifiedMaster: true);
const AuthUser _otherUser =
    AuthUser(id: 99, displayName: 'Yabancı', role: 'CUSTOMER');

EscrowJob _syntheticJob({String status = 'WORK_IN_PROGRESS'}) => EscrowJob(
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
      paymentReference: 'US-2048',
      proName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
      customerName: 'Elif Kaya',
    );

Widget _wrap(
  Widget child, {
  AuthUser? user,
  required _RecordingJobsRepository repo,
  bool localSample = false,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: <dynamic>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      authControllerProvider.overrideWith(() => _FixedAuthController(user)),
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
  test(
      '077 partial refund requires provider verification and splits strictly from remaining',
      () {
    final PartialRefundCalculation unverified = calculatePartialRefund077(
      250000,
      50000,
      providerVerified: false,
    );
    expect(unverified.providerVerified, isFalse);
    expect(unverified.confirmedRefundKurus, 0);
    expect(unverified.remainingKurus, 250000);

    final PartialRefundCalculation verified = calculatePartialRefund077(
      250000,
      50000,
      providerVerified: true,
    );
    expect(verified.providerVerified, isTrue);
    expect(verified.confirmedRefundKurus, 50000);
    expect(verified.remainingKurus, 200000);
    // Shares on remaining 2.000 TL (200000 kuruş): 12% = 240 TL, 88% = 1.760 TL
    expect(verified.remainingSplit.platformFeeKurus, 24000);
    expect(verified.remainingSplit.proPayoutKurus, 176000);
  });

  test(
      '078 and 079/080 pure guards enforce single-review and bank-match constraints',
      () {
    final EscrowJob released =
        _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED');
    final EscrowJob working = _syntheticJob(status: 'WORK_IN_PROGRESS');

    expect(
      canSubmitReview078(released, viewerUserId: 1, alreadyReviewed: false),
      isTrue,
    );
    expect(
      canSubmitReview078(released, viewerUserId: 1, alreadyReviewed: true),
      isFalse,
    );
    expect(
      canSubmitReview078(released, viewerUserId: 2, alreadyReviewed: false),
      isFalse,
    );
    expect(
      canSubmitReview078(released, viewerUserId: 99, alreadyReviewed: false),
      isFalse,
    );
    expect(
      canSubmitReview078(working, viewerUserId: 1, alreadyReviewed: false),
      isFalse,
    );

    const BankTransferMatch validMatch = BankTransferMatch(
      status: BankPayoutMatchStatus.matched,
      requestCode: 'US-2048',
      payoutAmountKurus: 220000,
      matchedProId: 2,
      bankRecordCode: 'BN-82',
    );
    expect(isBankPayoutMatched080(released, validMatch), isTrue);
    expect(isBankPayoutMatched080(released, null), isFalse);
    expect(isBankPayoutMatched080(working, validMatch), isFalse);
    expect(
      isBankPayoutMatched080(
        released,
        const BankTransferMatch(
          status: BankPayoutMatchStatus.pending,
          requestCode: 'US-2048',
          payoutAmountKurus: 220000,
          matchedProId: 2,
          bankRecordCode: 'BN-82',
        ),
      ),
      isFalse,
    );
    expect(
      isBankPayoutMatched080(
        released,
        const BankTransferMatch(
          status: BankPayoutMatchStatus.matched,
          requestCode: 'US-2048',
          payoutAmountKurus: 200000, // wrong amount
          matchedProId: 2,
          bankRecordCode: 'BN-82',
        ),
      ),
      isFalse,
    );
    expect(
      isBankPayoutMatched080(
        released,
        const BankTransferMatch(
          status: BankPayoutMatchStatus.matched,
          requestCode: 'US-9999', // wrong code
          payoutAmountKurus: 220000,
          matchedProId: 2,
          bankRecordCode: 'BN-82',
        ),
      ),
      isFalse,
    );
  });

  testWidgets(
      '075->076->077->068 holds payout in review on dispute, enforces provider refund check, computes remaining shares, returns to 068 with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    // Non-customer cannot open dispute on 075
    await tester.pumpWidget(
      _wrap(
        DisputePreview075Screen(
          args: SettlementPreviewArgs(job: _syntheticJob()),
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('dispute-075-submit-cta')))
          .onPressed,
      isNull,
    );

    // Unverified partial refund on 077 shows provider guard
    await tester.pumpWidget(
      _wrap(
        PartialRefund077Screen(
          args: SettlementPreviewArgs(
            job: _syntheticJob(status: 'DISPUTED'),
            providerRefundVerified: false,
          ),
        ),
        user: _customer,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sağlayıcı teyidi bekleniyor'), findsOneWidget);
    expect(find.text('2.500 TL'), findsWidgets);

    // Customer flow 075 -> 076 -> 077 -> 068
    await tester.pumpWidget(
      _wrap(
        DisputePreview075Screen(
          args: SettlementPreviewArgs(
            job: _syntheticJob(status: 'WORK_IN_PROGRESS'),
            providerRefundVerified: true,
          ),
        ),
        user: _customer,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Uyuşmazlık merkezi'), findsOneWidget);
    expect(find.text('US-2048 · İçeriği yalnız yetkililer inceler.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('dispute-075-submit-cta')));
    await tester.pumpAndSettle();

    // 076 İtiraz takibi: hakediş incelemede ("İlgili aktarım bekliyor")
    expect(find.text('İtiraz takibi'), findsOneWidget);
    expect(find.text('Dosya DS-082 · 500 TL talep'), findsOneWidget);
    expect(find.text('İlgili aktarım bekliyor'), findsOneWidget);
    expect(repo.calls, isEmpty);

    await tester.tap(find.byKey(const Key('dispute-076-decision-cta')));
    await tester.pumpAndSettle();

    // 077 Kısmi iade -> paylar kalandan (2.000 TL -> 1.760 TL / 240 TL)
    expect(find.text('Kısmi iade'), findsOneWidget);
    expect(find.text('500 TL'), findsWidgets);
    expect(find.text('2.000 TL'), findsOneWidget);
    expect(find.textContaining('1.760 TL'), findsOneWidget);
    expect(find.textContaining('240 TL'), findsOneWidget);
    expect(repo.calls, isEmpty);

    await tester.tap(find.byKey(const Key('refund-077-back-cta')));
    await tester.pumpAndSettle();

    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      '078->037 allows completed job customer once, blocks repeat and non-customer/uncompleted jobs with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    // Incomplete job blocked
    await tester.pumpWidget(
      _wrap(
        RateService078Screen(
          args: SettlementPreviewArgs(
              job: _syntheticJob(status: 'WORK_IN_PROGRESS')),
        ),
        user: _customer,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('rate-078-submit-cta')))
          .onPressed,
      isNull,
    );

    // Other user blocked on completed job
    await tester.pumpWidget(
      _wrap(
        RateService078Screen(
          args: SettlementPreviewArgs(
              job: _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED')),
        ),
        user: _otherUser,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('rate-078-submit-cta')))
          .onPressed,
      isNull,
    );

    // Customer submits once -> lands on synthetic 037; back navigation shows second submit disabled
    await tester.pumpWidget(
      _wrap(
        RateService078Screen(
          args: SettlementPreviewArgs(
              job: _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED')),
        ),
        user: _customer,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('rate-078-submit-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Değerlendirmeler'), findsOneWidget);
    expect(find.text('Emre Yılmaz · Dolap montajı (5/5)'), findsOneWidget);
    expect(find.text('Zamanında geldi, temiz çalıştı.'), findsOneWidget);
    expect(repo.calls, isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('rate-078-submit-cta')))
          .onPressed,
      isNull,
    );
    expect(find.byKey(const Key('rate-078-guard-note')), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      '079->080->057 blocks settlement unless bank result matches, settles 2.200 TL when matched with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    // Unmatched bank transfer stays locked
    await tester.pumpWidget(
      _wrap(
        ProPayouts079Screen(
          args: SettlementPreviewArgs(
            job: _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED'),
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.pending,
              requestCode: 'US-2048',
              payoutAmountKurus: 220000,
              matchedProId: 2,
              bankRecordCode: '',
            ),
          ),
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.text(
            '2.200 TL hesaplanan paydır. Banka sonucu henüz gelmemiştir.'),
        findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('payout-079-result-cta')))
          .onPressed,
      isNull,
    );
    expect(find.byKey(const Key('payout-079-mismatch-guard')), findsOneWidget);

    // Direct 080 with mismatched bank result refuses paid state
    await tester.pumpWidget(
      _wrap(
        PayoutCompleted080Screen(
          args: SettlementPreviewArgs(
            job: _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED'),
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.matched,
              requestCode: 'US-2048',
              payoutAmountKurus: 190000,
              matchedProId: 2,
              bankRecordCode: 'BN-82',
            ),
          ),
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Banka sonucu eşleşmedi.'), findsOneWidget);
    expect(find.text('Ödeme tamamlandı'), findsNothing);
    expect(find.text('Banka sonucu doğrulandı'), findsNothing);

    // Matched 079 -> 080 -> 057 callback
    bool returnedToPanel = false;
    await tester.pumpWidget(
      _wrap(
        ProPayouts079Screen(
          args: SettlementPreviewArgs(
            job: _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED'),
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.matched,
              requestCode: 'US-2048',
              payoutAmountKurus: 220000,
              matchedProId: 2,
              bankRecordCode: 'BN-82',
            ),
          ),
          onMatchedTransition: (SettlementPreviewArgs matched) {
            Navigator.of(tester
                    .element(find.byKey(const Key('payout-079-result-cta'))))
                .push(
              MaterialPageRoute<void>(
                builder: (_) => PayoutCompleted080Screen(
                  args: matched,
                  onReturnPanel: () => returnedToPanel = true,
                ),
              ),
            );
          },
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2.500 TL'), findsOneWidget);
    expect(find.text('300 TL'), findsOneWidget);
    expect(find.text('2.200 TL'), findsOneWidget);

    await tester.tap(find.byKey(const Key('payout-079-result-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme tamamlandı'), findsOneWidget);
    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(find.text('2.200 TL'), findsOneWidget);
    expect(find.text('Banka sonucu doğrulandı'), findsOneWidget);
    expect(find.text('Örnek kayıt BN-82'), findsOneWidget);

    await tester.tap(find.byKey(const Key('payout-080-panel-cta')));
    await tester.pumpAndSettle();
    expect(returnedToPanel, isTrue);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: bare 075-080 without localSample never leak demo records',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    for (final Widget w in const <Widget>[
      DisputePreview075Screen(),
      DisputeTrackingPreview076Screen(),
      PartialRefund077Screen(),
      RateService078Screen(),
      ProPayouts079Screen(),
      PayoutCompleted080Screen(),
    ]) {
      await tester.pumpWidget(
        _wrap(w, user: _customer, repo: repo, localSample: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('Önizleme verisi bulunamadı.'), findsOneWidget);
      expect(find.textContaining('US-2048'), findsNothing);
      expect(find.textContaining('Emre Yılmaz'), findsNothing);
      expect(repo.calls, isEmpty);
    }
  });
}
