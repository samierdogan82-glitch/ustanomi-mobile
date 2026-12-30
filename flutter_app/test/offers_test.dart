import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';

Offer _o(int id, int kurus, String warranty) => Offer(
      offerId: id,
      leadId: 1,
      subMerchantId: 's$id',
      proDisplayName: 'U$id',
      category: 'Elektrik',
      priceKurus: kurus,
      estimatedDuration: '1 gün',
      warrantyLabel: warranty,
      proposalNote: '',
      state: 'PENDING',
    );

void main() {
  test('Offer.fromJson converts priceTl to exact kuruş', () {
    final Offer o = Offer.fromJson(<String, Object?>{
      'offerId': 5,
      'priceTl': 1234.56,
      'warrantyLabel': '12 Ay'
    });
    expect(o.priceKurus, 123456);
    expect(o.warrantyMonths, 12);
  });

  test('CheckoutResult.fromJson reads escrow amounts', () {
    final CheckoutResult r = CheckoutResult.fromJson(<String, Object?>{
      'transactionId': 'tx1',
      'totalAmount': 1500,
      'subMerchantShare': 1320,
      'platformCommission': 180,
      'escrowStatus': 'HAVUZ_HESAPTA',
    });
    expect(r.totalKurus, 150000);
    expect(r.proShareKurus + r.platformFeeKurus, r.totalKurus);
    expect(r.requiresAction, isFalse);
    expect(r.paymentUrl, isNull);
  });

  test('CheckoutResult.fromJson reads the 3DS redirect (docs/ROADMAP.md:726)',
      () {
    final CheckoutResult r = CheckoutResult.fromJson(<String, Object?>{
      'escrowStatus': 'PENDING_PAYMENT',
      'requiresAction': true,
      'paymentUrl': 'https://www.paytr.com/odeme/guvenli/abc',
      'returnBaseUrl': 'https://ustanomi.com',
    });
    expect(r.requiresAction, isTrue);
    expect(r.paymentUrl, 'https://www.paytr.com/odeme/guvenli/abc');
    expect(r.returnBaseUrl, 'https://ustanomi.com');
    for (final bad in <Object?>[null, 7, 'https://provider.example/3ds']) {
      final blocked =
          CheckoutResult.fromJson({'requiresAction': true, 'paymentUrl': bad});
      expect(blocked.requiresAction, isTrue);
      expect(blocked.paymentUrl, isNull);
    }
    for (final badBase in <Object?>[
      null,
      'http://ustanomi.com',
      'https://localhost',
      'https://127.0.0.1',
      'https://ustanomi.com/path?a=1',
    ]) {
      final blocked = CheckoutResult.fromJson({
        'requiresAction': true,
        'paymentUrl': 'https://www.paytr.com/odeme/guvenli/abc',
        'returnBaseUrl': badBase,
      });
      expect(blocked.returnBaseUrl, isNull, reason: '$badBase');
    }
  });

  group('sortOffers', () {
    final List<Offer> list = <Offer>[
      _o(1, 300, '6 Ay'),
      _o(2, 100, 'Yok'),
      _o(3, 200, '24 Ay')
    ];
    test('price ascending', () {
      expect(sortOffers(list, OfferSort.price).map((Offer o) => o.offerId),
          <int>[2, 3, 1]);
    });
    test('warranty descending', () {
      expect(sortOffers(list, OfferSort.warranty).map((Offer o) => o.offerId),
          <int>[3, 1, 2]);
    });
  });

  test('escrow split always adds up to the total', () {
    for (final int k in <int>[1, 99, 140000, 165099, 9999999]) {
      final EscrowSplitResult s = UstanomiDomain.calculateEscrowSplitKurus(k);
      expect(s.proPayoutKurus + s.platformFeeKurus, k, reason: '$k');
    }
  });

  testWidgets('accepting an offer shows split and marks it accepted',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        offersRepositoryProvider.overrideWithValue(DemoOffersRepository())
      ],
      child:
          const MaterialApp(home: OffersScreen(leadId: 1, leadTitle: 'Pano')),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Teklifler'), findsOneWidget);
    expect(find.text('3 teklif'), findsOneWidget);
    expect(find.text('En uygun'), findsOneWidget);
    expect(find.text('Teklifi kabul et'), findsNothing);

    await tester.tap(find.byKey(const Key('offer-inspect')));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
    await tester.tap(find.byKey(const Key('offer-detail-checkout')));
    await tester.pumpAndSettle();
    expect(find.text('Ödeme onayı'), findsOneWidget);
    expect(find.text('Uzmana aktarılacak (%88)'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('checkout-confirm')));
    await tester.pumpAndSettle();
    // Both legal ticks are required before the pay button wakes up.
    await tester.tap(find.byKey(const Key('consent-pre-info')));
    await tester.tap(find.byKey(const Key('consent-contract')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Onayla ve öde'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Kabul edildi'), findsOneWidget);
    expect(find.byKey(const Key('offer-inspect')), findsNothing);
  });
}
