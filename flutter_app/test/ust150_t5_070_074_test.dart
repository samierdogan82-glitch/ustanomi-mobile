import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/delivery_preview_screens.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';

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
const AuthUser _otherPro = AuthUser(
    id: 99,
    displayName: 'Başka Usta',
    role: 'MASTER',
    handle: '@baska.usta',
    isVerifiedMaster: true);

EscrowJob _syntheticJob({
  String status = 'FUNDS_HELD_IN_POOL',
  DateTime? workDoneAt,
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
      description: 'Üç kapağın montajı ve menteşe ayarı.',
      amountKurus: 250000,
      escrowStatus: status,
      workDoneAt: workDoneAt,
      visit: visit,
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
      'canStartJob070, canSubmitDelivery071, canInspectDelivery072 enforce role and status rules',
      () {
    final EscrowJob held = _syntheticJob(status: 'FUNDS_HELD_IN_POOL');
    expect(canStartJob070(held, viewerUserId: 2), isTrue);
    expect(canStartJob070(held, viewerUserId: 1), isFalse);
    expect(canStartJob070(held, viewerUserId: 99), isFalse);
    expect(canStartJob070(held, viewerUserId: null), isFalse);
    expect(
      canStartJob070(_syntheticJob(status: 'PENDING_PAYMENT'), viewerUserId: 2),
      isFalse,
    );
    expect(
      canStartJob070(_syntheticJob(status: 'PAYMENT_FAILED'), viewerUserId: 2),
      isFalse,
    );
    expect(
      canStartJob070(
          _syntheticJob(
              status: 'FUNDS_HELD_IN_POOL',
              visit: const PaidVisit(issue: 'CANCELLED')),
          viewerUserId: 2),
      isFalse,
    );

    final EscrowJob working = _syntheticJob(status: 'WORK_IN_PROGRESS');
    expect(canSubmitDelivery071(working, viewerUserId: 2), isTrue);
    expect(canSubmitDelivery071(working, viewerUserId: 1), isFalse);
    expect(canSubmitDelivery071(working, viewerUserId: 99), isFalse);
    expect(canSubmitDelivery071(held, viewerUserId: 2), isFalse);

    final EscrowJob delivered = _syntheticJob(
        status: 'WORK_IN_PROGRESS', workDoneAt: DateTime(2026, 12, 27, 14, 0));
    expect(canInspectDelivery072(delivered, viewerUserId: 1), isTrue);
    expect(canInspectDelivery072(delivered, viewerUserId: 2), isFalse);
    expect(canInspectDelivery072(delivered, viewerUserId: 99), isFalse);
    expect(canInspectDelivery072(delivered, viewerUserId: null), isFalse);
    expect(canInspectDelivery072(working, viewerUserId: 1), isFalse);
    expect(
      canInspectDelivery072(
          _syntheticJob(
              status: 'CUSTOMER_APPROVED_RELEASED',
              workDoneAt: DateTime(2026, 12, 27, 14, 0)),
          viewerUserId: 1),
      isFalse,
    );
  });

  testWidgets(
      '070 blocks non-assigned pro, customer, and unverified jobs; assigned pro starts 070->071 with zero repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    // Wrong pro
    await tester.pumpWidget(
      _wrap(
        JobAppointment070Screen(
          args: DeliveryPreviewArgs(job: _syntheticJob()),
        ),
        user: _otherPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    final FilledButton wrongProBtn = tester.widget<FilledButton>(
      find.byKey(const Key('job-070-start-cta')),
    );
    expect(wrongProBtn.onPressed, isNull);
    expect(find.byKey(const Key('job-070-start-guard-note')), findsOneWidget);

    // Unpaid/unverified job even for assigned pro
    await tester.pumpWidget(
      _wrap(
        JobAppointment070Screen(
          args: DeliveryPreviewArgs(
              job: _syntheticJob(status: 'PENDING_PAYMENT')),
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    final FilledButton unverifiedBtn = tester.widget<FilledButton>(
      find.byKey(const Key('job-070-start-cta')),
    );
    expect(unverifiedBtn.onPressed, isNull);

    // Assigned pro on verified job -> 070 -> 071 -> 072 private delivery
    await tester.pumpWidget(
      _wrap(
        JobAppointment070Screen(
          args: DeliveryPreviewArgs(job: _syntheticJob()),
        ),
        user: _assignedPro,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Randevu ayrıntısı'), findsOneWidget);
    expect(find.text('Elif Kaya · Dolap montajı'), findsOneWidget);
    expect(find.text('Ödeme doğrulandı'), findsOneWidget);
    expect(find.text('Adres taraflara özel'), findsOneWidget);

    await tester.tap(find.byKey(const Key('job-070-start-cta')));
    await tester.pumpAndSettle();

    expect(find.text('İş devam ediyor'), findsOneWidget);
    expect(find.text('Müşteriyle paylaşım izni var'), findsOneWidget);
    expect(find.byKey(const Key('job-071-private-note')), findsOneWidget);
    expect(repo.calls, isEmpty);

    await tester.tap(find.byKey(const Key('job-071-submit-delivery-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Teslimi incele'), findsOneWidget);
    // Since current user is assigned pro (not customer), 072 approve CTA is disabled!
    final FilledButton proInspectApprove = tester.widget<FilledButton>(
      find.byKey(const Key('inspect-072-approve-cta')),
    );
    expect(proInspectApprove.onPressed, isNull);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      '072->073->074 allows customer issue/cancel, requires explicit unchecked-at-open approval not bank transfer, preserves US-2048/Emre/2.500 TL with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();
    final EscrowJob delivered = _syntheticJob(
      status: 'WORK_IN_PROGRESS',
      workDoneAt: DateTime(2026, 12, 27, 14, 0),
    );

    await tester.pumpWidget(
      _wrap(
        InspectDelivery072Screen(args: DeliveryPreviewArgs(job: delivered)),
        user: _customer,
        repo: repo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Teslimi incele'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('2.500 TL'), findsOneWidget);

    // 072 dispute notice stays isolated
    await tester.tap(find.byKey(const Key('inspect-072-report-issue-row')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('inspect-072-dispute-notice')), findsOneWidget);
    expect(repo.calls, isEmpty);
    ScaffoldMessenger.maybeOf(
      tester.element(find.byKey(const Key('inspect-072-approve-cta'))),
    )?.clearSnackBars();
    await tester.pumpAndSettle();

    // Open 073 -> initially unchecked -> Teslimi onayla disabled -> Vazgeç cancels cleanly
    await tester.tap(find.byKey(const Key('inspect-072-approve-cta')));
    await tester.pumpAndSettle();

    expect(find.text('İş tamamlansın mı?'), findsOneWidget);
    expect(
      find.text('Teslim onayı ile banka aktarımı iki ayrı olaydır.'),
      findsOneWidget,
    );
    FilledButton submit073 = tester.widget<FilledButton>(
      find.byKey(const Key('confirm-073-submit-cta')),
    );
    expect(submit073.onPressed, isNull);

    await tester.tap(find.byKey(const Key('confirm-073-cancel-cta')));
    await tester.pumpAndSettle();
    expect(find.text('İş tamamlansın mı?'), findsNothing);
    expect(find.text('İşlem özeti'), findsNothing);
    expect(repo.calls, isEmpty);

    // Re-open 073 -> Bir sorun var also cancels without approving
    await tester.tap(find.byKey(const Key('inspect-072-approve-cta')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-073-issue-row')));
    await tester.pumpAndSettle();
    expect(find.text('İşlem özeti'), findsNothing);
    expect(repo.calls, isEmpty);
    ScaffoldMessenger.maybeOf(
      tester.element(find.byKey(const Key('inspect-072-approve-cta'))),
    )?.clearSnackBars();
    await tester.pumpAndSettle();

    // Re-open 073 -> check explicit confirmation -> confirm -> 074 İşlem özeti
    await tester.tap(find.byKey(const Key('inspect-072-approve-cta')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-073-received-toggle')));
    await tester.pumpAndSettle();

    submit073 = tester.widget<FilledButton>(
      find.byKey(const Key('confirm-073-submit-cta')),
    );
    expect(submit073.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('confirm-073-submit-cta')));
    await tester.pumpAndSettle();

    expect(find.text('İşlem özeti'), findsOneWidget);
    expect(find.text('US-2048 · Müşteri kopyası'), findsOneWidget);
    expect(find.text('Dolap montajı'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('2.500 TL'), findsWidgets);
    expect(find.text('Teslim onaylandı'), findsOneWidget);
    expect(
      find.text('Bu işlem özeti örnektir ve resmî fatura yerine geçmez.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('summary-074-review-cta')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('summary-074-review-notice')), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: bare 070/071/072/074 without localSample never leak demo records',
      (WidgetTester tester) async {
    final _RecordingJobsRepository repo = _RecordingJobsRepository();

    for (final Widget w in const <Widget>[
      JobAppointment070Screen(),
      JobInProgress071Screen(),
      InspectDelivery072Screen(),
      TransactionSummary074Screen(),
    ]) {
      await tester.pumpWidget(
        _wrap(w, user: _customer, repo: repo, localSample: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('Önizleme verisi bulunamadı.'), findsOneWidget);
      expect(find.textContaining('US-2048'), findsNothing);
      expect(find.textContaining('Dolap montajı'), findsNothing);
      expect(repo.calls, isEmpty);
    }
  });
}
