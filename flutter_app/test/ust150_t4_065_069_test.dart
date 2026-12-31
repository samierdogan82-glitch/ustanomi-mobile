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
import 'package:ustanomi_flutter/features/requests/offer_models.dart';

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

EscrowJob _syntheticJob({
  int id = 9001,
  String status = 'FUNDS_HELD_IN_POOL',
  DateTime? workDoneAt,
  PaidVisit visit = const PaidVisit(),
  String? paymentRef = 'TX-9001',
}) =>
    EscrowJob(
      id: id,
      requestCode: 'US-$id',
      customerId: 1,
      masterId: 102,
      category: 'Elektrik',
      city: 'Konya',
      district: 'Meram',
      title: 'Pano yenileme',
      description: 'Sigorta panosu yenileme ve test.',
      amountKurus: 275000,
      escrowStatus: status,
      workDoneAt: workDoneAt,
      visit: visit,
      paymentReference: paymentRef,
      proName: 'Burak Kaya',
      proHandle: 'burak.usta',
      customerName: 'Müşteri',
    );

Widget _wrap(
  Widget child, {
  bool localSample = false,
  List<dynamic> overrides = const <dynamic>[],
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: <dynamic>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      jobsRepositoryProvider.overrideWithValue(DemoJobsRepository()),
      localSampleMediaProvider.overrideWithValue(localSample),
      ...overrides,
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
      '065 BankPreview065Screen has no password/card inputs and navigates to 066',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const BankPreview065Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.pending,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Banka doğrulaması'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(
      find.text('Temsili banka geçişi. Bu belge şifre istemez ve para çekmez.'),
      findsOneWidget,
    );
    expect(find.text('2.750 TL'), findsOneWidget);
    expect(find.text('İşlemden vazgeç'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bank-preview-next-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme kontrol ediliyor'), findsOneWidget);
    expect(find.byKey(const Key('payment-return-not-approval-note')),
        findsOneWidget);
  });

  testWidgets('066 bare return stays pending on 066 and never settles as paid',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const PaymentChecking066Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.pending,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Uygulamanın dönüş ekranı tek başına ödeme onayı sayılmaz.'),
      findsOneWidget,
    );
    expect(find.text('2.750 TL'), findsOneWidget);
    expect(find.byKey(const Key('checking-pending-warning')), findsNothing);

    await tester.tap(find.byKey(const Key('checking-view-status-cta')));
    await tester.pumpAndSettle();

    // Return screen alone MUST NOT advance to 068 or 067.
    expect(find.text('Ödeme kontrol ediliyor'), findsOneWidget);
    expect(find.byKey(const Key('checking-pending-warning')), findsOneWidget);
    expect(find.text('İşlerim'), findsNothing);
    expect(find.text('Ödeme tamamlanmadı'), findsNothing);
  });

  testWidgets('066 explicit confirmedPaid routes to 068',
      (WidgetTester tester) async {
    final EscrowJob paidJob = _syntheticJob();
    await tester.pumpWidget(
      _wrap(
        PaymentChecking066Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.confirmedPaid,
            confirmedJob: paidJob,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('checking-view-status-cta')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('Pano yenileme · US-9001'), findsOneWidget);
  });

  testWidgets('066 explicit failed routes to 067', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const PaymentChecking066Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9002',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.failed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('checking-view-status-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme tamamlanmadı'), findsOneWidget);
    expect(find.text('Banka işlemi reddetti. Ödenmiş iş oluşturulmadı.'),
        findsOneWidget);
  });

  testWidgets(
      '067 disables retry unless definitively failed, and retries 053 with exact selected offer',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const PaymentFailed067Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.pending,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final FilledButton disabledBtn = tester.widget<FilledButton>(
      find.byKey(const Key('failed-retry-checkout-cta')),
    );
    expect(disabledBtn.onPressed, isNull);

    Offer? retriedOffer;
    await tester.pumpWidget(
      _wrap(
        PaymentFailed067Screen(
          args: const PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.failed,
          ),
          onRetryCheckout: (Offer o) => retriedOffer = o,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final FilledButton enabledBtn = tester.widget<FilledButton>(
      find.byKey(const Key('failed-retry-checkout-cta')),
    );
    expect(enabledBtn.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('failed-retry-checkout-cta')));
    await tester.pumpAndSettle();
    expect(retriedOffer?.offerId, 502);
    expect(retriedOffer?.proDisplayName, 'Burak Kaya');
    expect(retriedOffer?.priceKurus, 275000);

    // Real 053 consent sheet via default PaymentFailed067Screen action
    await tester.pumpWidget(
      _wrap(
        const PaymentFailed067Screen(
          args: PaymentPreviewArgs(
            txRef: 'TX-9001',
            offer: _syntheticOffer,
            outcome: PaymentPreviewOutcome.failed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('failed-retry-checkout-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme onayı'), findsOneWidget);
    expect(find.text('Burak Kaya'), findsWidgets);
    expect(find.text('2.750,00 ₺'), findsWidgets);
  });

  test('job069ActionsFor strictly follows status and viewer role rules', () {
    final EscrowJob held = _syntheticJob(status: 'FUNDS_HELD_IN_POOL');
    expect(
      job069ActionsFor(held, isPro: false).map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.cancelRefund,
        Job069ActionKind.reportIssue,
        Job069ActionKind.support,
      ],
    );
    expect(
      job069ActionsFor(held, isPro: true).map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.support,
      ],
    );

    final EscrowJob refundPending = _syntheticJob(
      status: 'FUNDS_HELD_IN_POOL',
      visit: const PaidVisit(issue: 'CANCELLED'),
    );
    expect(
      job069ActionsFor(refundPending, isPro: false)
          .map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.support,
      ],
    );

    final EscrowJob working = _syntheticJob(status: 'WORK_IN_PROGRESS');
    expect(
      job069ActionsFor(working, isPro: false)
          .map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.reportIssue,
        Job069ActionKind.support,
      ],
    );

    final EscrowJob workDone = _syntheticJob(
      status: 'WORK_IN_PROGRESS',
      workDoneAt: DateTime(2026, 12, 27, 14, 0),
    );
    expect(
      job069ActionsFor(workDone, isPro: false)
          .map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.inspectDelivery,
        Job069ActionKind.receipt,
        Job069ActionKind.reportIssue,
        Job069ActionKind.support,
      ],
    );

    final EscrowJob disputed = _syntheticJob(status: 'DISPUTED');
    expect(
      job069ActionsFor(disputed, isPro: false)
          .map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.disputeTrack,
        Job069ActionKind.support,
      ],
    );

    final EscrowJob released =
        _syntheticJob(status: 'CUSTOMER_APPROVED_RELEASED');
    expect(
      job069ActionsFor(released, isPro: false)
          .map((Job069ActionItem e) => e.kind),
      <Job069ActionKind>[
        Job069ActionKind.visitInfo,
        Job069ActionKind.receipt,
        Job069ActionKind.support,
      ],
    );
  });

  testWidgets('068 <-> 069 opens İşlemler sheet and returns cleanly to İşlerim',
      (WidgetTester tester) async {
    final EscrowJob workDone = _syntheticJob(
      status: 'WORK_IN_PROGRESS',
      workDoneAt: DateTime(2026, 12, 27, 14, 0),
    );

    await tester.pumpWidget(
      _wrap(
        JobTracking068Screen(jobId: 9001, initialJob: workDone),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('DURUM TAKİBİ'), findsOneWidget);
    expect(find.text('Pano yenileme · US-9001'), findsOneWidget);
    expect(find.text('Usta teslimi bildirdi'), findsOneWidget);
    expect(find.text('Müşteri teslim onayı bekleniyor'), findsOneWidget);

    await tester.tap(find.byKey(const Key('job-068-actions-cta')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-action-inspectDelivery')),
        findsOneWidget);
    expect(find.byKey(const Key('job-069-action-cancelRefund')), findsNothing);
    expect(find.byKey(const Key('job-069-back-cta')), findsOneWidget);

    await tester.tap(find.byKey(const Key('job-069-back-cta')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('job-069-back-cta')), findsNothing);
    expect(find.text('DURUM TAKİBİ'), findsOneWidget);
  });

  testWidgets(
      'Demo isolation: bare 065-068 screens without localSample never leak demo records',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(const BankPreview065Screen(), localSample: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('US-2048'), findsNothing);
    expect(find.text('2.500 TL'), findsNothing);
    expect(find.text('Emre Yılmaz'), findsNothing);

    await tester.pumpWidget(
      _wrap(const PaymentFailed067Screen(), localSample: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('Önizleme verisi bulunamadı.'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsNothing);

    await tester.pumpWidget(
      _wrap(
        const JobTracking068Screen(jobId: 2048),
        localSample: false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('İş kaydı bulunamadı.'), findsOneWidget);
    expect(find.text('Dolap montajı · US-2048'), findsNothing);
  });
}
