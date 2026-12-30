import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile_screen.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/pro_offer_screen.dart';

// Published example IBAN (not a real account) and a synthetic TCKN.
const String _iban = 'TR33 0006 1005 1978 6457 8413 26';
const String _tckn = '10000000146';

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
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: '5551234567', serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester, [int ms = 400]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

void _tallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  test('draft mirrors includes/payout.php validation', () {
    const PayoutProfileDraft good = PayoutProfileDraft(
        legalName: ' Mehmet  Usta ', taxId: _tckn, iban: _iban);
    expect(good.validate(), isEmpty);
    expect(good.taxIdKind, 'TCKN');
    expect(good.toJson(), <String, Object?>{
      'legalName': 'Mehmet Usta',
      'taxId': _tckn,
      'iban': 'TR330006100519786457841326',
    });

    const PayoutProfileDraft vkn = PayoutProfileDraft(
        legalName: 'Usta Ltd.', taxId: '123 456 7890', iban: _iban);
    expect(vkn.validate(), isEmpty);
    expect(vkn.taxIdKind, 'VKN');

    const PayoutProfileDraft bad = PayoutProfileDraft(
        legalName: 'Al',
        taxId: '10000000147',
        iban: 'TR000006100519786457841326');
    expect(bad.validate().keys,
        containsAll(<String>['legalName', 'taxId', 'iban']));
    expect(
        PayoutProfileDraft(legalName: 'a' * 151, taxId: _tckn, iban: _iban)
            .validate(),
        contains('legalName'));
    expect(
        const PayoutProfileDraft(
                legalName: 'Ali Veli', taxId: '123456789', iban: _iban)
            .validate(),
        contains('taxId'),
        reason: '9 digits is neither TCKN nor VKN');
    expect(
        const PayoutProfileDraft(
                legalName: 'Ali Veli',
                taxId: _tckn,
                iban: 'DE89370400440532013000')
            .validate(),
        contains('iban'),
        reason: 'only TR IBANs');
  });

  test('mask keeps TR+check digits and the last four', () {
    expect(PayoutProfileDraft.maskIban(_iban), 'TR33******************1326');
    expect(PayoutProfileDraft.maskIban('TR33'), '****');
  });

  test('PayoutProfile.fromJson and readiness', () {
    final PayoutProfile p = PayoutProfile.fromJson(<String, Object?>{
      'legalName': 'X',
      'ibanMasked': 'TR33******************1326',
      'ibanLast4': '1326',
      'status': 'ACTIVE',
      'provider': 'IYZICO',
    });
    expect(p.isReady, isTrue);
    expect(
        PayoutProfile.fromJson(<String, Object?>{'status': 'PROVIDER_PENDING'})
            .isReady,
        isFalse);
    expect(PayoutProfile.fromJson(<String, Object?>{}).isReady, isFalse,
        reason: 'missing status is DRAFT');
    expect(PayoutStatus.label('READY'), 'Hazır');
    expect(PayoutStatus.label('DRAFT'), 'Eksik');
  });

  test('demo repository stores only the mask and rejects bad drafts', () async {
    final DemoPayoutProfileRepository repo = DemoPayoutProfileRepository();
    expect(await repo.load(), isNull);
    expect(repo.isReady, isFalse);
    final PayoutProfile saved = await repo.save(const PayoutProfileDraft(
        legalName: 'Mehmet Usta', taxId: _tckn, iban: _iban));
    expect(saved.ibanMasked, 'TR33******************1326');
    expect(saved.ibanLast4, '1326');
    expect(saved.isReady, isTrue);
    expect(repo.isReady, isTrue);
    expect((await repo.load())?.legalName, 'Mehmet Usta');
    await expectLater(
        repo.save(const PayoutProfileDraft(
            legalName: 'Mehmet Usta', taxId: 'x', iban: _iban)),
        throwsA(isA<ApiException>()));
  });

  test('demo offers repository refuses to bid without payout details',
      () async {
    final DemoPayoutProfileRepository payout = DemoPayoutProfileRepository();
    final DemoOffersRepository offers =
        DemoOffersRepository(payoutReady: () => payout.isReady);
    const OfferDraft draft = OfferDraft(
        leadId: 101,
        priceKurus: 150000,
        estimatedDuration: '1 İş Günü',
        warrantyLabel: '6 ay usta işçilik garantisi',
        proposalNote: 'Malzeme dahil.');
    await expectLater(
        offers.submit(draft),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.errorCode, 'errorCode',
                kErrorPayoutProfileRequired)
            .having((ApiException e) => e.statusCode, 'statusCode', 409)));
    await payout.save(const PayoutProfileDraft(
        legalName: 'Mehmet Usta', taxId: _tckn, iban: _iban));
    expect((await offers.submit(draft)).state, 'PENDING');
  });

  testWidgets('saving in demo shows the masked IBAN',
      (WidgetTester tester) async {
    _tallPhone(tester);
    final DemoPayoutProfileRepository repo = DemoPayoutProfileRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [payoutProfileRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: PayoutProfileScreen()),
    ));
    await _settle(tester);
    expect(find.text('Bilgileri gir'), findsOneWidget);

    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    expect(find.textContaining('en az 3 karakter'), findsOneWidget);
    expect(find.textContaining('T.C. Kimlik No (11 hane)'), findsOneWidget);
    expect(find.textContaining('Geçerli bir TR IBAN'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'Ad soyad / unvan'), 'Mehmet Usta');
    await tester.enterText(
        find.widgetWithText(TextField, 'T.C. Kimlik No veya Vergi No'), _tckn);
    await tester.enterText(find.widgetWithText(TextField, 'IBAN'), _iban);
    await tester.tap(find.text('Kaydet'));
    await _settle(tester);
    await _settle(tester);

    expect(find.text('Ödeme bilgileri kaydedildi.'), findsOneWidget);
    expect(find.text('TR33******************1326'), findsOneWidget);
    expect(find.text('Hazır'), findsOneWidget);
    expect(find.text('Bilgileri güncelle'), findsOneWidget);
    expect(find.text('TR330006100519786457841326'), findsNothing,
        reason: 'the raw IBAN is never shown back');
    expect(find.widgetWithText(TextField, 'IBAN'), findsOneWidget);
    expect(
        (tester.widget(find.widgetWithText(TextField, 'IBAN')) as TextField)
            .controller!
            .text,
        isEmpty,
        reason: 'secret fields are cleared after a save');
  });

  testWidgets('offer screen opens the payout sheet on PAYOUT_PROFILE_REQUIRED',
      (WidgetTester tester) async {
    _tallPhone(tester);
    // Demo repositories use real delays; sign in outside FakeAsync.
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: ProOfferScreen(
                leadId: 101, lead: _openLead, initialCompose: true))));
    await _settle(tester, 300);

    await tester.tap(find.byKey(const Key('offer-scope-row')));
    await _settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'İşçilik (TL)'), '1500');
    await tester.enterText(
        find.widgetWithText(TextField, 'Teklif açıklaması'), 'Malzeme dahil.');
    await tester.tap(find.byKey(const Key('offer-details-apply-btn')));
    await _settle(tester);
    await tester.ensureVisible(find.text('Ücretsiz teklif gönder'));
    await tester.pump();
    await tester.tap(find.text('Ücretsiz teklif gönder'));
    await _settle(tester);
    await _settle(tester);

    expect(find.text('Önce ödeme bilgilerini gir'), findsOneWidget);
    expect(find.text('Ödeme bilgilerini gir'), findsOneWidget);
    expect(find.text('Teklifiniz gönderildi.'), findsNothing);
    expect(find.text('Bu talebe henüz teklif vermediniz.'), findsOneWidget);

    await tester.tap(find.text('Sonra'));
    await _settle(tester);
    expect(find.text('Önce ödeme bilgilerini gir'), findsNothing);

    // Once the demo payout profile is saved, the same offer goes through.
    final PayoutProfileRepository repo =
        c.read(payoutProfileRepositoryProvider);
    await tester.runAsync(() => repo.save(const PayoutProfileDraft(
        legalName: 'Mehmet Usta', taxId: _tckn, iban: _iban)));
    await tester.ensureVisible(find.text('Ücretsiz teklif gönder'));
    await tester.pump();
    await tester.tap(find.text('Ücretsiz teklif gönder'));
    await _settle(tester);
    await _settle(tester);
    expect(find.text('Teklifiniz gönderildi.'), findsOneWidget);
  });

  testWidgets('profile shows the payout tile with a missing badge for pros',
      (WidgetTester tester) async {
    _tallPhone(tester);
    final ProviderContainer c = (await tester.runAsync(_proContainer))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: ProfileScreen())));
    await _settle(tester);
    expect(find.text('Ödeme bilgileri'), findsOneWidget);
    expect(find.text('Eksik'), findsOneWidget);

    await tester.runAsync(() => c.read(payoutProfileRepositoryProvider).save(
        const PayoutProfileDraft(
            legalName: 'Mehmet Usta', taxId: _tckn, iban: _iban)));
    c.invalidate(payoutProfileProvider);
    await _settle(tester);
    expect(find.text('Hazır'), findsOneWidget);
    expect(find.textContaining('TR33******************1326'), findsOneWidget);
  });
}
