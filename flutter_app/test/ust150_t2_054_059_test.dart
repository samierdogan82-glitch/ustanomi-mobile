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
import 'package:ustanomi_flutter/features/requests/pro_offer_screen.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

class _SyntheticLeadsRepo implements LeadsRepository {
  _SyntheticLeadsRepo({
    required this.mine,
    required this.pro,
  });

  final List<Lead> mine;
  final List<Lead> pro;

  @override
  Future<List<Lead>> myLeads() async => mine;

  @override
  Future<List<Lead>> proLeads() async => pro;

  @override
  Future<Lead> cancel(int leadId) async =>
      mine.firstWhere((l) => l.leadId == leadId);

  @override
  Future<Lead> create(LeadDraft draft) => throw UnimplementedError();

  @override
  Future<String> uploadPhoto(int leadId, String filePath) async => '';
}

class _SyntheticJobsRepo extends DemoJobsRepository {
  _SyntheticJobsRepo(this.jobs);
  final List<EscrowJob> jobs;

  @override
  Future<List<EscrowJob>> myJobs() async => jobs;
}

Future<ProviderContainer> _signedInContainer({
  required String rawPhone,
  LeadsRepository? leadsRepo,
  JobsRepository? jobsRepo,
  bool localSample = false,
}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    localSampleMediaProvider.overrideWith((_) => localSample),
    if (leadsRepo != null) leadsRepositoryProvider.overrideWithValue(leadsRepo),
    if (jobsRepo != null) jobsRepositoryProvider.overrideWithValue(jobsRepo),
    payoutProfileRepositoryProvider.overrideWithValue(
      DemoPayoutProfileRepository(initial: kDemoReadyPayoutProfile),
    ),
  ]);
  final AuthController auth = c.read(authControllerProvider.notifier);
  await auth.requestCode(rawPhone: rawPhone, serviceTitle: 'Pano');
  await auth.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  test(
      'filterValidProOpportunities excludes cancelled, expired, own, and foreign targeted leads',
      () {
    final DateTime past = DateTime.now().subtract(const Duration(days: 1));
    final DateTime future = DateTime.now().add(const Duration(days: 5));
    final List<Lead> input = <Lead>[
      const Lead(
        leadId: 1,
        serviceTitle: 'Açık genel iş',
        category: 'Tesisat',
        city: 'Konya',
        details: 'Genel',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 77,
      ),
      const Lead(
        leadId: 2,
        serviceTitle: 'Kendi talebim',
        category: 'Tesisat',
        city: 'Konya',
        details: 'Kendi',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: kDemoProUserId,
      ),
      const Lead(
        leadId: 3,
        serviceTitle: 'Bana özel iş',
        category: 'Mobilya Montaj',
        city: 'Konya',
        details: 'Özel',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 78,
        targetProUserId: kDemoProUserId,
      ),
      const Lead(
        leadId: 4,
        serviceTitle: 'Başkasına özel iş',
        category: 'Mobilya Montaj',
        city: 'Konya',
        details: 'Yabancı',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 79,
        targetProUserId: 999,
      ),
      const Lead(
        leadId: 5,
        serviceTitle: 'İptal edilmiş iş',
        category: 'Tesisat',
        city: 'Konya',
        details: 'İptal',
        urgency: 'Esnek',
        state: 'CANCELLED',
        ownerCustomerId: 80,
      ),
      Lead(
        leadId: 6,
        serviceTitle: 'Süresi geçmiş iş',
        category: 'Tesisat',
        city: 'Konya',
        details: 'Süre doldu',
        urgency: 'Esnek',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 81,
        expiresAt: past,
      ),
      Lead(
        leadId: 7,
        serviceTitle: 'Geçerli açık iş',
        category: 'Elektrik',
        city: 'Konya',
        details: 'Açık',
        urgency: 'Bugün',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 82,
        expiresAt: future,
      ),
    ];

    final List<Lead> out =
        filterValidProOpportunities(input, viewerProUserId: kDemoProUserId);
    expect(out.map((Lead l) => l.leadId), <int>[1, 3, 7]);
  });

  testWidgets(
      '054 customer inbox renders reference structure without demo leak when demo is off',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ProviderContainer c = (await tester.runAsync(
      () => _signedInContainer(rawPhone: '5321234567', localSample: false),
    ))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: RequestsScreen()),
      ),
    );
    await _settle(tester);

    expect(find.text('Taleplerim'), findsOneWidget);
    expect(find.text('Hizmet alan hesabım'), findsOneWidget);
    expect(find.text('Süresi dolan talepler'), findsOneWidget);
    expect(find.text('Aktif talebi iptal et'), findsOneWidget);
    expect(find.text('Usta paneline geç'), findsOneWidget);
    expect(find.text('Yeni talep oluştur'), findsOneWidget);

    // Demo sample strings do not leak when localSampleMediaProvider is false.
    expect(find.text('Dolap montajı'), findsNothing);
    expect(find.text('Su arıtma bakımı'), findsNothing);
    expect(find.text('Menteşe ayarı'), findsNothing);
  });

  testWidgets(
      '055->059 preserves selected lead and isolates pro tabs 056/057/058',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _SyntheticLeadsRepo leadsRepo = _SyntheticLeadsRepo(
      mine: const <Lead>[
        Lead(
          leadId: 501,
          serviceTitle: 'Ustanın açtığı tesisat talebi',
          category: 'Tesisat',
          city: 'Konya',
          district: 'Meram',
          details: 'Müşteri rolünde açılan kendi talebi.',
          urgency: 'Esnek',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: kDemoProUserId,
        ),
      ],
      pro: const <Lead>[
        Lead(
          leadId: 201,
          serviceTitle: 'İlk fırsat işi',
          category: 'Mobilya Montaj',
          city: 'Konya',
          district: 'Selçuklu',
          details: 'İlk detay.',
          urgency: 'Yarın',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 901,
          targetProUserId: kDemoProUserId,
        ),
        Lead(
          leadId: 202,
          serviceTitle: 'Seçilen ikinci fırsat',
          category: 'Mobilya Montaj',
          city: 'Ankara',
          district: 'Çankaya',
          details: 'İkinci seçilen talep detayı.',
          urgency: 'Bugün · 14.00 – 17.00',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 902,
        ),
        Lead(
          leadId: 203,
          serviceTitle: 'Kendi talebim gizlenmeli',
          category: 'Elektrik',
          city: 'Konya',
          district: 'Karatay',
          details: 'Fırsat listesine düşmemeli.',
          urgency: 'Esnek',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: kDemoProUserId,
        ),
        Lead(
          leadId: 204,
          serviceTitle: 'Yabancı özel talep gizlenmeli',
          category: 'Elektrik',
          city: 'Konya',
          district: 'Karatay',
          details: 'Başka ustaya özel.',
          urgency: 'Esnek',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 903,
          targetProUserId: 888,
        ),
      ],
    );

    final _SyntheticJobsRepo jobsRepo = _SyntheticJobsRepo(const <EscrowJob>[
      EscrowJob(
        id: 71,
        requestCode: 'JOB-71',
        customerId: 901,
        masterId: kDemoProUserId,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Alınan Usta İşi',
        description: 'Usta olarak yapılan iş.',
        amountKurus: 200000,
        escrowStatus: 'WORK_IN_PROGRESS',
        customerName: 'Elif Kaya',
      ),
      EscrowJob(
        id: 72,
        requestCode: 'JOB-72',
        customerId: kDemoProUserId,
        masterId: 99,
        category: 'Elektrik',
        city: 'Konya',
        district: 'Meram',
        title: 'Pro Kendi Müşteri Siparişi',
        description:
            'Ustanın müşteri olarak verdiği iş 057 listesinde görünmemeli.',
        amountKurus: 95000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
        proName: 'Başka Usta',
      ),
    ]);

    final ProviderContainer c = (await tester.runAsync(
      () => _signedInContainer(
        rawPhone: '5551234567',
        leadsRepo: leadsRepo,
        jobsRepo: jobsRepo,
        localSample: false,
      ),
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
          path: '/requests/:leadId/offer',
          builder: (_, GoRouterState state) => ProOfferScreen(
            leadId: int.parse(state.pathParameters['leadId']!),
            lead: state.extra is Lead ? state.extra! as Lead : null,
            initialCompose: state.uri.queryParameters['compose'] == '1',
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

    // 055 only valid incoming opportunities
    expect(find.text('Usta paneli'), findsOneWidget);
    expect(find.text('İlk fırsat işi'), findsOneWidget);
    expect(find.text('Seçilen ikinci fırsat'), findsOneWidget);
    expect(find.text('Kendi talebim gizlenmeli'), findsNothing);
    expect(find.text('Yabancı özel talep gizlenmeli'), findsNothing);

    // 057 İşlerim: taken job visible, pro's own customer-ordered job excluded
    await tester.tap(find.text('İşlerim'));
    await _settle(tester);
    expect(find.text('Alınan Usta İşi'), findsOneWidget);
    expect(find.text('Pro Kendi Müşteri Siparişi'), findsNothing);
    expect(find.text('Kazançlarım'), findsOneWidget);

    // 058 Taleplerim: only pro's own opened requests, separated from opportunities
    await tester.tap(find.text('Taleplerim'));
    await _settle(tester);
    expect(find.text('Hizmet alan olarak açtığın talepler'), findsOneWidget);
    expect(find.text('Ustanın açtığı tesisat talebi'), findsOneWidget);
    expect(find.text('Kendi talebine teklif veremezsin'), findsOneWidget);
    expect(find.text('İlk fırsat işi'), findsNothing);

    // 056 Tekliflerim: Fırsatlara bak returns to 055
    await tester.tap(find.text('Tekliflerim'));
    await _settle(tester);
    expect(find.text('Gönderdiğin teklifler'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pro-offers-browse-leads')));
    await _settle(tester);
    expect(find.text('Seçilen ikinci fırsat'), findsOneWidget);

    // 055 -> 059: tapping the second opportunity preserves selected lead
    await tester.tap(find.byKey(const Key('pro-opportunity-202')));
    await _settle(tester);
    expect(find.text('Talep ayrıntısı'), findsOneWidget);
    expect(
      find.textContaining(
          'Seçilen ikinci fırsat · İkinci seçilen talep detayı.'),
      findsOneWidget,
    );
    expect(find.text('Çankaya, Ankara'), findsOneWidget);
    expect(find.text('0 TL'), findsOneWidget);
    expect(find.byKey(const Key('lead-address-privacy-note')), findsOneWidget);
  });

  testWidgets('059 privacy, role guards, and demo isolation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // 1) Demo off: leadId=101 with no passed lead does not inject sample copy
    final ProviderContainer c = (await tester.runAsync(
      () => _signedInContainer(rawPhone: '5551234567', localSample: false),
    ))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: ProOfferScreen(leadId: 101)),
      ),
    );
    await _settle(tester);
    expect(find.text('Dolap montajı'), findsNothing);
    expect(find.text('Elif Kaya'), findsNothing);
    expect(find.text('Selçuklu, Konya'), findsNothing);

    // 2) Contact phone stays hidden before confirmation; address privacy note visible
    const Lead openPrivateAreaLead = Lead(
      leadId: 301,
      serviceTitle: 'Mutfak dolabı ayarı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'İki kapak ayarı',
      urgency: 'Yarın · 10.00 – 14.00',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 909,
      contactPhone: '0532 999 88 77',
      targetProUserId: kDemoProUserId,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: ProOfferScreen(leadId: 301, lead: openPrivateAreaLead),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Sana özel · Selçuklu, Konya'), findsOneWidget);
    expect(find.textContaining('0532 999 88 77'), findsNothing);
    expect(find.text('Açık adres, iş kesinleştikten sonra paylaşılır.'),
        findsOneWidget);

    // 3) Negative: foreign private lead cannot be viewed or bid on
    const Lead foreignLead = Lead(
      leadId: 302,
      serviceTitle: 'Gizli özel iş',
      category: 'Tesisat',
      city: 'İzmir',
      details: 'Sadece hedef ustaya görünmeli.',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 910,
      targetProUserId: 777,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: ProOfferScreen(leadId: 302, lead: foreignLead),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Bu özel talep size açık değil.'), findsOneWidget);
    expect(find.text('Gizli özel iş'), findsNothing);
    expect(find.byKey(const Key('lead-prepare-offer-cta')), findsNothing);

    // 4) Negative: own lead disables bidding
    const Lead ownLead = Lead(
      leadId: 303,
      serviceTitle: 'Kendi talebim',
      category: 'Tesisat',
      city: 'Konya',
      details: 'Kendime teklif veremem.',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: kDemoProUserId,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: ProOfferScreen(leadId: 303, lead: ownLead),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Kendi talebine teklif veremezsin.'), findsOneWidget);
    final FilledButton cta = tester
        .widget<FilledButton>(find.byKey(const Key('lead-prepare-offer-cta')));
    expect(cta.onPressed, isNull);
  });

  testWidgets(
      '055 _ProOpportunityRow prioritizes Turkey slotStart, timed urgency, area fallback, and preserves area privacy on general rows',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final int slotSec = visitEpoch('28.12.2026', '10:30')!;
    final _SyntheticLeadsRepo leadsRepo = _SyntheticLeadsRepo(
      mine: const <Lead>[],
      pro: <Lead>[
        Lead(
          leadId: 601,
          serviceTitle: 'Slotlu özel talep',
          category: 'Mobilya Montaj',
          city: 'Konya',
          district: 'Selçuklu',
          details: 'Detay 1',
          urgency: 'Esnek',
          slotStart: slotSec,
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 901,
          targetProUserId: kDemoProUserId,
        ),
        const Lead(
          leadId: 602,
          serviceTitle: 'Saatli urgency özel talep',
          category: 'Mobilya Montaj',
          city: 'Konya',
          district: 'Selçuklu',
          details: 'Detay 2',
          urgency: 'Yarın 10.00',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 902,
          targetProUserId: kDemoProUserId,
        ),
        const Lead(
          leadId: 603,
          serviceTitle: 'Saatsiz özel talep',
          category: 'Mobilya Montaj',
          city: 'Konya',
          district: 'Meram',
          details: 'Detay 3',
          urgency: 'Esnek',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 903,
          targetProUserId: kDemoProUserId,
        ),
        Lead(
          leadId: 604,
          serviceTitle: 'Genel korumalı satır',
          category: 'Tesisat',
          city: 'Konya',
          district: 'Karatay',
          details: 'Detay 4',
          urgency: 'Yarın 15.00',
          slotStart: visitEpoch('29.12.2026', '15:00'),
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 904,
        ),
      ],
    );

    final ProviderContainer c = (await tester.runAsync(
      () => _signedInContainer(
        rawPhone: '5551234567',
        leadsRepo: leadsRepo,
        localSample: false,
      ),
    ))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: RequestsScreen()),
      ),
    );
    await _settle(tester);

    // 1) Targeted + slotStart -> Turkey day + hour
    expect(find.text('· 28.12.2026 10:30'), findsOneWidget);
    expect(find.text('· Selçuklu'), findsNothing);

    // 2) Targeted without slotStart + timed urgency -> urgency kept ('Yarın 10.00')
    expect(find.text('· Yarın 10.00'), findsOneWidget);

    // 3) Targeted without slotStart or timed urgency -> area fallback ('Meram'),
    //    AND General row keeps area ('Karatay') without exposing schedule time
    expect(find.text('· Meram'), findsOneWidget);
    expect(find.text('· Karatay'), findsOneWidget);
    expect(find.textContaining('29.12.2026'), findsNothing);
    expect(find.textContaining('15.00'), findsNothing);
  });
}
