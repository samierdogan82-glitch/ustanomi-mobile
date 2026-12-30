import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';

Offer _o(int id, int tl, {double? rating, int ratings = 0}) => Offer(
    offerId: id,
    leadId: 1,
    subMerchantId: 's$id',
    proDisplayName: 'Uzman $id',
    category: 'Elektrik',
    priceKurus: tl * 100,
    estimatedDuration: '1 gün',
    warrantyLabel: 'Ek garanti yok',
    proposalNote: '',
    state: 'PENDING',
    proRating: rating,
    proRatingCount: ratings);

void main() {
  test('trust signals are read from the offer JSON', () {
    final Offer o = Offer.fromJson(<String, Object?>{
      'offerId': 5,
      'priceTl': 1650,
      'proHandle': 'mehmet.elektrik',
      'proRating': 4.9,
      'proRatingCount': 38,
      'proVerified': true,
      'proCompletedJobs': 41,
    });
    expect(o.proHandle, 'mehmet.elektrik');
    expect(o.hasRating, isTrue);
    expect(o.proVerified, isTrue);
    expect(o.proCompletedJobs, 41);
    expect(Offer.fromJson(<String, Object?>{'offerId': 6}).hasRating, isFalse);
  });

  test('sorting by rating puts rated pros first, best first', () {
    final List<Offer> sorted = sortOffers(<Offer>[
      _o(1, 1000),
      _o(2, 1500, rating: 4.2, ratings: 3),
      _o(3, 1800, rating: 4.9, ratings: 40),
    ], OfferSort.rating);
    expect(sorted.map((Offer o) => o.offerId), <int>[3, 2, 1]);
  });

  testWidgets('one accept button for the selected offer, cheapest by default',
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
    expect(find.text('Teklifi kabul et'), findsNothing,
        reason: '049 routes through 051 inspect screen before payment');
    expect(find.byKey(const Key('offer-inspect')), findsOneWidget);
    // The bar shows the cheapest offer first...
    expect(find.text('Kemal Öztürk'), findsWidgets);
    // ...and follows the card the customer taps.
    await tester.scrollUntilVisible(find.text('Ayşe Demir'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ayşe Demir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('offer-inspect')));
    await tester.pumpAndSettle();
    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
    await tester.tap(find.byKey(const Key('offer-detail-checkout')));
    await tester.pumpAndSettle();
    expect(find.text('Ödeme onayı'), findsOneWidget);
    expect(find.textContaining('Ayşe Demir'), findsWidgets);
    expect(find.textContaining('1.890,00'), findsWidgets);
  });
}
