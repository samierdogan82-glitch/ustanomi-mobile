import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/offer_detail_screen.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/pro_offer_screen.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

class _TrackingLeadsRepo extends DemoLeadsRepository {
  int cancelCalls = 0;

  @override
  Future<Lead> cancel(int leadId) async {
    cancelCalls++;
    return super.cancel(leadId);
  }
}

class _TrackingOffersRepo extends DemoOffersRepository {
  _TrackingOffersRepo() : super(payoutReady: () => true);
  final List<int> withdrawnIds = <int>[];

  @override
  Future<void> withdraw(int offerId) async {
    withdrawnIds.add(offerId);
    return super.withdraw(offerId);
  }
}

class _PaidJobsRepo extends DemoJobsRepository {
  _PaidJobsRepo(this.items);
  final List<EscrowJob> items;

  @override
  Future<List<EscrowJob>> myJobs() async => items;
}

Future<ProviderContainer> _signedIn({
  required String rawPhone,
  LeadsRepository? leadsRepo,
  OffersRepository? offersRepo,
  JobsRepository? jobsRepo,
}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    localSampleMediaProvider.overrideWith((_) => false),
    if (leadsRepo != null) leadsRepositoryProvider.overrideWithValue(leadsRepo),
    if (offersRepo != null)
      offersRepositoryProvider.overrideWithValue(offersRepo),
    if (jobsRepo != null) jobsRepositoryProvider.overrideWithValue(jobsRepo),
    payoutProfileRepositoryProvider.overrideWithValue(
      DemoPayoutProfileRepository(initial: kDemoReadyPayoutProfile),
    ),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: rawPhone, serviceTitle: 'Dolap');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  testWidgets(
      '060->064->044 cancel flow supports Vazgeç, transitions to closed without recharge, and protects paid jobs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _TrackingLeadsRepo leadsRepo = _TrackingLeadsRepo();
    final ProviderContainer c = (await tester.runAsync(
      () => _signedIn(rawPhone: '5321234567', leadsRepo: leadsRepo),
    ))!;
    addTearDown(c.dispose);

    final GoRouter router = GoRouter(
      initialLocation: '/requests',
      routes: <RouteBase>[
        GoRoute(
          path: '/requests',
          builder: (_, __) => const RequestsScreen(),
        ),
        GoRoute(
          path: '/requests/:leadId/closed',
          builder: (_, GoRouterState s) => LeadClosedScreen(
            lead: s.extra! as Lead,
          ),
        ),
        GoRoute(
          path: '/requests/new',
          builder: (_, GoRouterState s) => Scaffold(
            body:
                Text('044 Yeni talep ${s.uri.queryParameters['title'] ?? ''}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await _settle(tester);

    // Dismissing 060 keeps the lead active
    await tester.tap(find.byKey(const Key('customer-cancel-active-row')));
    await _settle(tester);
    expect(find.text('Talep iptal edilsin mi?'), findsOneWidget);
    expect(
        find.text(
            'Bu talep kapanır ve bekleyen teklifler geçerliliğini kaybeder.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('cancel-lead-dismiss-row')));
    await _settle(tester);
    expect(leadsRepo.cancelCalls, 0);
    expect(find.byKey(const Key('customer-cancel-active-row')), findsOneWidget);

    // Confirming 060 -> 064 Talep kapandı -> 044 Yeni talep oluştur
    await tester.tap(find.byKey(const Key('customer-cancel-active-row')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('confirm-cancel-lead-cta')));
    await _settle(tester);
    expect(leadsRepo.cancelCalls, 1);
    expect(find.text('Talep kapandı'), findsOneWidget);
    expect(find.text('Bu talep artık yeni teklif almıyor.'), findsOneWidget);
    expect(find.byKey(const Key('closed-no-recharge-note')), findsOneWidget);

    await tester.tap(find.byKey(const Key('closed-new-request-cta')));
    await _settle(tester);
    expect(find.text('044 Yeni talep '), findsOneWidget);

    // Negative: Paid job cannot use simple cancellation
    final _PaidJobsRepo paidJobs = _PaidJobsRepo(const <EscrowJob>[
      EscrowJob(
        id: 1,
        requestCode: 'JOB-10',
        customerId: 1,
        masterId: 2,
        category: 'Mobilya',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Ödenmiş iş',
        description: 'Havuzda ödemesi var',
        amountKurus: 250000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
      ),
    ]);
    final ProviderContainer cPaid = (await tester.runAsync(
      () => _signedIn(
        rawPhone: '5321234567',
        leadsRepo: leadsRepo,
        jobsRepo: paidJobs,
      ),
    ))!;
    addTearDown(cPaid.dispose);
    await tester.runAsync(() => cPaid.read(jobsProvider.future));

    const Lead paidLead = Lead(
      leadId: 10,
      serviceTitle: 'Ödenmiş iş',
      category: 'Mobilya',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Ödeme yapıldı',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      assignedJobId: 'JOB-10',
    );
    expect(
      isLeadProtectedByPaidJob(
        paidLead,
        jobs: cPaid.read(jobsProvider).value,
        customerId: 1,
      ),
      isTrue,
    );
  });

  testWidgets('060 blocks simple cancel dialog for paid lead via WidgetRef',
      (WidgetTester tester) async {
    final _TrackingLeadsRepo leadsRepo = _TrackingLeadsRepo();
    final _PaidJobsRepo paidJobs = _PaidJobsRepo(const <EscrowJob>[
      EscrowJob(
        id: 1,
        requestCode: 'JOB-10',
        customerId: 1,
        masterId: 2,
        category: 'Mobilya',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Ödenmiş iş',
        description: 'Havuzda',
        amountKurus: 250000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
      ),
    ]);
    final ProviderContainer c = (await tester.runAsync(
      () => _signedIn(
        rawPhone: '5321234567',
        leadsRepo: leadsRepo,
        jobsRepo: paidJobs,
      ),
    ))!;
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(jobsProvider.future));

    const Lead paidLead = Lead(
      leadId: 10,
      serviceTitle: 'Ödenmiş iş',
      category: 'Mobilya',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Ödeme yapıldı',
      urgency: 'Esnek',
      state: 'OFFER_ACCEPTED',
      assignedJobId: 'JOB-10',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (BuildContext ctx, WidgetRef ref, _) => Scaffold(
              body: Center(
                child: FilledButton(
                  key: const Key('trigger-paid-cancel'),
                  onPressed: () => confirmCancelLeadFlow(ctx, ref, paidLead),
                  child: const Text('İptal dene'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('trigger-paid-cancel')));
    await _settle(tester);
    expect(find.text('Ödemeli iş için ayrı iptal gerekir'), findsOneWidget);
    expect(
      find.text('Ödemesi yapılmış işlerde ayrı iptal ve iade akışı uygulanır.'),
      findsOneWidget,
    );
    expect(leadsRepo.cancelCalls, 0);
  });

  testWidgets(
      '059->061->062->056 free offer shows commission/net payout and 062->063->055 withdraws cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _TrackingOffersRepo offersRepo = _TrackingOffersRepo();
    final ProviderContainer c = (await tester.runAsync(
      () => _signedIn(rawPhone: '5551234567', offersRepo: offersRepo),
    ))!;
    addTearDown(c.dispose);

    const Lead selectedLead = Lead(
      leadId: 401,
      serviceTitle: 'Özel Dolap Montajı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Üç kapak ve menteşe ayarı',
      urgency: 'Yarın · 10.00',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 901,
      targetProUserId: kDemoProUserId,
    );

    final GoRouter router = GoRouter(
      initialLocation: '/requests',
      routes: <RouteBase>[
        GoRoute(
          path: '/requests',
          builder: (_, GoRouterState s) => RequestsScreen(
            initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
          ),
        ),
        GoRoute(
          path: '/requests/401/offer',
          builder: (_, __) => const ProOfferScreen(
            leadId: 401,
            lead: selectedLead,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await _settle(tester);

    // Push 059 for selectedLead 401
    router.push('/requests/401/offer');
    await _settle(tester);
    expect(find.text('Talep ayrıntısı'), findsOneWidget);
    expect(find.textContaining('Özel Dolap Montajı'), findsOneWidget);

    // 059 -> 061: first view omits inline price/form clutter
    await tester.tap(find.byKey(const Key('lead-prepare-offer-cta')));
    await _settle(tester);
    expect(find.text('Teklif ver'), findsOneWidget);
    expect(find.text('Fiyat ve ayrıntılar'), findsNothing);
    expect(find.widgetWithText(TextField, 'İşçilik (TL)'), findsNothing);

    // Open details editor from 061, edit whole TL amount, apply back to 061
    await tester.tap(find.byKey(const Key('offer-scope-row')));
    await _settle(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'İşçilik (TL)'),
      '2500',
    );
    await tester.pump();
    expect(find.textContaining('size geçecek 2.200,00'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Teklif açıklaması'),
      'Üç kapak ve menteşe ayarı dahil.',
    );
    await tester.tap(find.byKey(const Key('offer-details-apply-btn')));
    await _settle(tester);

    expect(find.text('2.500 TL'), findsOneWidget);
    expect(find.text('Platform komisyonu'), findsOneWidget);
    expect(find.text('%12'), findsOneWidget);
    expect(find.text('300 TL'), findsOneWidget);
    expect(find.text('Tahmini usta payı'), findsOneWidget);
    expect(find.text('2.200 TL'), findsOneWidget);
    await tester.tap(find.byKey(const Key('offer-submit-free-cta')));
    await _settle(tester);

    // 062 Teklifin gönderildi: single whole-TL amount (no duplicate formatting)
    expect(find.text('Teklifin gönderildi'), findsOneWidget);
    expect(find.text('Müşterinin seçimini bekliyorsun.'), findsOneWidget);
    expect(find.text('Teklif bedeli'), findsOneWidget);
    expect(find.text('2.500 TL'), findsOneWidget);
    expect(find.text('2.500,00 ₺'), findsNothing);
    expect(
        find.byKey(const Key('offer-sent-escrow-guard-note')), findsOneWidget);
    expect(find.text('İşe başla'), findsNothing);
    expect(find.text('Ödemeyi al'), findsNothing);

    // 062 -> 063 dialog -> Vazgeç preserves pending offer
    await tester.tap(find.byKey(const Key('offer-sent-withdraw-row')));
    await _settle(tester);
    expect(find.byKey(const Key('withdraw-dialog-title')), findsOneWidget);
    expect(find.text('Müşteri bu teklifi artık seçemeyecek.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('withdraw-dismiss-row')));
    await _settle(tester);
    expect(offersRepo.withdrawnIds, isEmpty);
    expect(find.text('Teklifin gönderildi'), findsOneWidget);

    // 062 -> 056 Tekliflerime dön preserves offer & tab 1
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('offer-sent-back-offers-cta')));
    await _settle(tester);
    expect(find.text('Gönderdiğin teklifler'), findsOneWidget);
    expect(find.textContaining('2.500,00'), findsOneWidget);

    // 062 -> 063 -> 055 Teklifi geri çek
    router.push('/requests/401/offer');
    await _settle(tester);
    await tester.tap(find.byKey(const Key('lead-prepare-offer-cta')));
    await _settle(tester);
    await tester.tap(find.text('Geri çek'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('confirm-withdraw-offer-cta')));
    await _settle(tester);
    expect(offersRepo.withdrawnIds, hasLength(1));
    expect(find.text('İş fırsatları'), findsOneWidget);
    expect(find.text('Selçuklu · Bugünkü fırsatlar'), findsNothing); // demo off
    expect(find.text('İlk talebi incele'), findsOneWidget);
  });

  testWidgets(
      '063 withdrawn offer cannot be selected or checked out on 049/051',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _TrackingOffersRepo repo = _TrackingOffersRepo();
    final ProviderContainer c = (await tester.runAsync(
      () => _signedIn(rawPhone: '5321234567', offersRepo: repo),
    ))!;
    addTearDown(c.dispose);

    const Offer withdrawnOffer = Offer(
      offerId: 707,
      leadId: 1,
      proUserId: 2,
      subMerchantId: 'sm2',
      proDisplayName: 'Emre Yılmaz',
      category: 'Mobilya Montaj',
      priceKurus: 250000,
      estimatedDuration: '1 İş Günü',
      warrantyLabel: 'Ek garanti yok',
      proposalNote: 'Geri çekildi',
      state: 'WITHDRAWN',
      leadTitle: 'Dolap montajı',
      leadState: 'OPEN_FOR_OFFERS',
      quote: OfferQuote(
        version: 1,
        status: 'WITHDRAWN',
        validUntil: 4102444800,
        kind: 'FINAL',
        laborKurus: 250000,
        materialKurus: 0,
        travelKurus: 0,
        taxKurus: 0,
        totalKurus: 250000,
        exclusions: 'Yok',
      ),
    );

    expect(withdrawnOffer.isAcceptable, isFalse);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: OfferDetailScreen(
            offer: withdrawnOffer,
            mode: OfferDetailMode.detail,
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.byKey(const Key('offer-withdrawn-notice')), findsOneWidget);
    final FilledButton checkoutBtn = tester.widget<FilledButton>(
      find.byKey(const Key('offer-detail-checkout')),
    );
    expect(checkoutBtn.onPressed, isNull);
  });

  testWidgets(
      '061 and 062 preserve fractional kurus in single amount formatting',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _TrackingOffersRepo offersRepo = _TrackingOffersRepo();
    final ProviderContainer c = (await tester.runAsync(
      () => _signedIn(rawPhone: '5551234567', offersRepo: offersRepo),
    ))!;
    addTearDown(c.dispose);

    const Lead lead = Lead(
      leadId: 402,
      serviceTitle: 'Küsuratlı Dolap Ayarı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'İnce ayar',
      urgency: 'Yarın · 10.00',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 902,
      targetProUserId: kDemoProUserId,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: ProOfferScreen(leadId: 402, lead: lead, initialCompose: true),
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byKey(const Key('offer-hero-edit-trigger')));
    await _settle(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'İşçilik (TL)'),
      '1500,75',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Teklif açıklaması'),
      'Malzeme ve kuruş hesabı dahil.',
    );
    await tester.tap(find.byKey(const Key('offer-details-apply-btn')));
    await _settle(tester);

    // 150075 kuruş -> 12% fee 18009 kuruş (180,09 ₺), net 132066 kuruş (1.320,66 ₺)
    expect(find.text('1.500,75 ₺'), findsOneWidget);
    expect(find.text('180,09 ₺'), findsOneWidget);
    expect(find.text('1.320,66 ₺'), findsOneWidget);

    await tester.tap(find.byKey(const Key('offer-submit-free-cta')));
    await _settle(tester);

    expect(find.text('Teklifin gönderildi'), findsOneWidget);
    expect(find.text('1.500,75 ₺'), findsOneWidget);
    expect(find.text('1.500 TL'), findsNothing);
  });
}
