import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/pro_offer_screen.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

const Lead _openLead = Lead(
  leadId: 101,
  serviceTitle: 'Banyo bataryası değişimi',
  category: 'Tesisat',
  city: 'İstanbul',
  details: 'İki banyo.',
  urgency: 'Acil (Bugün)',
  state: 'OPEN_FOR_OFFERS',
);

Future<ProviderContainer> _proContainer() async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    // Payout details already saved; the gate itself is covered in
    // payout_profile_test.dart.
    payoutProfileRepositoryProvider.overrideWithValue(
        DemoPayoutProfileRepository(initial: kDemoReadyPayoutProfile)),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: '5551234567', serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

void main() {
  test('OfferDraft mirrors pro_offers.php validation and payload', () {
    const OfferDraft bad = OfferDraft(
        leadId: 0,
        priceKurus: 0,
        estimatedDuration: '1 İş Günü',
        warrantyLabel: '6 ay usta işçilik garantisi',
        proposalNote: 'kısa');
    expect(bad.validate().keys, containsAll(<String>['lead', 'price', 'note']));
    const OfferDraft ok = OfferDraft(
        leadId: 5,
        priceKurus: 150050,
        estimatedDuration: '1 İş Günü',
        warrantyLabel: 'Ek garanti yok',
        proposalNote: '  Malzeme dahil.  ');
    expect(ok.validate(), isEmpty);
    final Map<String, Object?> j = ok.toJson();
    expect(j['priceTl'], 1500.5);
    expect(j['proposalNote'], 'Malzeme dahil.');
    expect(j['claimedRole'], 'MASTER');
  });

  test('Lead.fromJson reads assignment fields', () {
    final Lead l = Lead.fromJson(<String, Object?>{
      'leadId': 9,
      'serviceTitle': 'x',
      'state': 'OFFER_ACCEPTED',
      'ownerCustomerId': 4,
      'assignedProUserId': 2,
      'assignedJobId': 'JOB-9',
      'contactPhoneMaskedOrFull': '***1234',
    });
    expect(l.isOpen, isFalse);
    expect(l.isAssignedTo(2), isTrue);
    expect(l.isAssignedTo(3), isFalse);
    expect(l.contactPhone, '***1234');
  });

  test('555 numbers sign in as a verified pro in demo mode', () async {
    expect(DemoAuthRepository.isDemoProPhone('+905551234567'), isTrue);
    expect(DemoAuthRepository.isDemoProPhone('0555 123 45 67'), isTrue);
    expect(DemoAuthRepository.isDemoProPhone('+905321234567'), isFalse);
    final ProviderContainer c = await _proContainer();
    addTearDown(c.dispose);
    final AuthState s = c.read(authControllerProvider);
    expect(s.isPro, isTrue);
    expect(s.user?.isVerifiedMaster, isTrue);
  });

  test('demo repository stores submitted offers under "my offers"', () async {
    final DemoOffersRepository repo = DemoOffersRepository();
    expect(await repo.myOffersFor(101), isEmpty);
    final Offer o = await repo.submit(const OfferDraft(
        leadId: 101,
        priceKurus: 120000,
        estimatedDuration: 'Bugün',
        warrantyLabel: '6 ay usta işçilik garantisi',
        proposalNote: 'Hemen gelirim.'));
    expect(o.state, 'PENDING');
    expect((await repo.myOffersFor(101)).single.priceKurus, 120000);
    expect((await repo.offersFor(101)).map((Offer x) => x.offerId),
        contains(o.offerId),
        reason: 'the customer sees it too');
    expect(await repo.myOffersFor(102), isEmpty);
  });

  testWidgets('pro sees open leads and assigned jobs in two tabs',
      (WidgetTester tester) async {
    // Demo repositories use real delays; sign in outside FakeAsync.
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Usta paneli'), findsOneWidget);
    expect(find.text('Banyo bataryası değişimi'), findsOneWidget);
    expect(find.text('Kombi bakımı'), findsNothing);

    await tester.tap(find.text('İşlerim'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Kombi bakımı'), findsOneWidget);
    expect(find.text('İşe başla'), findsOneWidget, reason: 'pro may start');
    expect(find.text('Banyo bataryası değişimi'), findsNothing);
  });

  testWidgets('submitting an offer lists it under Tekliflerim',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Demo repositories use real delays; sign in outside FakeAsync.
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: ProOfferScreen(leadId: 101, lead: _openLead))));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Talep ayrıntısı'), findsOneWidget);
    await tester.tap(find.byKey(const Key('lead-prepare-offer-cta')));
    await tester.pump();
    expect(find.text('Bu talebe henüz teklif vermediniz.'), findsOneWidget);

    await tester.tap(find.text('Ücretsiz teklif gönder'));
    await tester.pumpAndSettle();
    expect(find.text('Geçerli bir fiyat girin.'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'İşçilik (TL)'), '1500');
    await tester.pump();
    expect(find.textContaining('size geçecek 1.320,00'), findsOneWidget,
        reason: '88% escrow preview');
    await tester.enterText(
        find.widgetWithText(TextField, 'Teklif açıklaması'), 'Malzeme dahil.');
    await tester.tap(find.byKey(const Key('offer-details-apply-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ücretsiz teklif gönder'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Teklifiniz gönderildi.'), findsOneWidget);
    expect(find.text('1.500 TL'), findsOneWidget);
    expect(find.text('Bekliyor'), findsOneWidget);
  });

  test('one live offer per lead; withdraw, then bid again', () async {
    final DemoOffersRepository repo = DemoOffersRepository();
    const OfferDraft d = OfferDraft(
        leadId: 101,
        priceKurus: 120000,
        estimatedDuration: 'Bugün',
        warrantyLabel: '6 ay usta işçilik garantisi',
        proposalNote: 'Hemen gelirim.');
    final Offer first = await repo.submit(d);
    await expectLater(
        repo.submit(d),
        throwsA(isA<ApiException>().having(
            (ApiException e) => e.errorCode, 'code', 'OFFER_ALREADY_PENDING')));
    await repo.withdraw(first.offerId);
    expect((await repo.myOffers()).first.state, 'WITHDRAWN');
    expect((await repo.myOffers()).first.isAcceptable, isFalse);
    final Offer again = await repo.submit(d);
    expect(again.offerId, isNot(first.offerId));
    await expectLater(
        repo.withdraw(first.offerId), throwsA(isA<ApiException>()),
        reason: 'not pending any more');
  });

  test('an offer on a closed lead is not acceptable', () {
    final Offer o = Offer.fromJson(<String, Object?>{
      'offerId': 1,
      'leadId': 2,
      'priceTl': 10,
      'state': 'PENDING',
      'leadState': 'EXPIRED',
    });
    expect(o.isPending, isTrue);
    expect(o.isAcceptable, isFalse);
    expect(o.leadState, 'EXPIRED');
  });

  testWidgets('"Tekliflerim" tab lists the offers made',
      (WidgetTester tester) async {
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(offersRepositoryProvider).submit(
        const OfferDraft(
            leadId: 101,
            priceKurus: 99900,
            estimatedDuration: 'Bugün',
            warrantyLabel: '6 ay usta işçilik garantisi',
            proposalNote: 'Hemen gelirim.')));
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Tekliflerim'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Talep #101'), findsOneWidget);
    expect(find.textContaining('999,00 ₺'), findsOneWidget);
    expect(find.text('Bekliyor'), findsOneWidget);
  });

  testWidgets('"Taleplerim" tab: a pro sees own requests and their offers',
      (WidgetTester tester) async {
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    final GoRouter router = GoRouter(routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => const RequestsScreen()),
      GoRoute(
          path: '/requests/:leadId/offers',
          builder: (_, GoRouterState s) {
            final Object? label = s.extra is Lead
                ? (s.extra! as Lead).serviceTitle
                : s.extra;
            return Scaffold(
                body: Text('teklifler ${s.pathParameters['leadId']} $label'));
          }),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    // Incoming leads and own requests are separate tabs.
    expect(find.text('İş fırsatları'), findsOneWidget);
    expect(find.text('Sigorta panosu yenileme'), findsNothing);

    await tester.tap(find.text('Taleplerim'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('Hizmet talebi oluştur'), findsOneWidget);
    expect(find.text('Banyo bataryası değişimi'), findsNothing,
        reason: 'leads from others stay under "İş fırsatları"');

    await tester.tap(find.text('Sigorta panosu yenileme'));
    await tester.pumpAndSettle();
    expect(find.text('teklifler 1 Sigorta panosu yenileme'), findsOneWidget);
  });
}
