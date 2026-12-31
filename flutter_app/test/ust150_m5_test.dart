import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/apple_sign_in.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';

void main() {
  for (final (width, height, keyboard, scale)
      in <(double, double, double, double)>[
    (800, 600, 0, 1),
    (320, 568, 230, 1.5),
    (390, 844, 300, 2),
    (640, 360, 132, 1.2),
  ]) {
    testWidgets('002/003 quote $width x $height keyboard $keyboard text $scale',
        (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          appleSignInVisibleProvider.overrideWith((Ref ref) => true),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const OtpLoginScreen(initialServiceTitle: 'Sentetik teklif'),
        ),
      ));
      await tester.pumpAndSettle();
      final phone = find.byType(TextField).at(1);
      await tester.enterText(phone, '532 123 45 67');
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final send = find.text('Kod gönder');
      expect(send.hitTestable(), findsOneWidget);
      final button = find.widgetWithText(FilledButton, 'Kod gönder');
      expect(tester.getBottomRight(button).dy,
          lessThanOrEqualTo(height - keyboard));
      final position = tester.getCenter(send);
      await tester.drag(
          find.byType(SingleChildScrollView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(send), position);
      expect(send.hitTestable(), findsOneWidget);
      await tester.tap(send);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Telefonunu doğrula'), findsOneWidget);
      final verify = find.widgetWithText(FilledButton, 'Doğrula');
      expect(tester.widget<FilledButton>(verify).onPressed, isNull);
      final box = find.byKey(const Key('consent-checkbox'));
      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      expect(box.hitTestable(), findsOneWidget);
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(verify).onPressed, isNotNull);
      expect(find.text('Doğrula').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('053 shows complete stored terms before any consent',
      (tester) async {
    final offer = Offer(
      quote: OfferQuote.parse(const <String, Object?>{
        'version': 3,
        'status': 'CURRENT',
        'validUntil': 4102444800,
        'kind': 'FINAL',
        'laborKurus': 150000,
        'materialKurus': 10000,
        'travelKurus': 4000,
        'taxKurus': 1000,
        'totalKurus': 165000,
        'exclusions': 'Boya',
      }),
      offerId: 11,
      leadId: 1,
      subMerchantId: 'demo',
      proDisplayName: 'Test Usta',
      category: 'Tadilat',
      priceKurus: 165000,
      estimatedDuration: '1 gün',
      warrantyLabel: 'Ek garanti yok',
      proposalNote: '',
      state: 'PENDING',
    );
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCheckoutConsentSheet(context, offer),
                    child: const Text('Aç'))))));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    final terms = find.textContaining('Teslimi onaylayana kadar ödeme bekler. '
        'Yanıt vermezsen teslim incelemeye alınır. '
        'İş başlamadan İşlerim üzerinden tam iadeyle iptal edebilirsin. '
        'Erken başlama için ayrı onayın gerekir.');
    expect(terms, findsOneWidget);
    await tester.ensureVisible(terms);
    await tester.pumpAndSettle();
    expect(terms.hitTestable(), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('checkout-confirm')))
            .onPressed,
        isNull);
    expect(tester.takeException(), isNull);
  });
}
