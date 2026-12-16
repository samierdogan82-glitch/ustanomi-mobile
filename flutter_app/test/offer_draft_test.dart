import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';

OfferDraft _draft(int kurus) => OfferDraft(
    leadId: 1,
    priceKurus: kurus,
    estimatedDuration: '1 İş Günü',
    warrantyLabel: '6 ay usta işçilik garantisi',
    proposalNote: 'Malzeme dahil.');

void main() {
  test('an offer needs a price of at least 10 TL (server floor)', () {
    expect(_draft(0).validate()['price'], 'Geçerli bir fiyat girin.');
    expect(_draft(999).validate()['price'], 'Teklif en az 10 TL olmalı.');
    expect(_draft(kMinOfferKurus).validate().containsKey('price'), isFalse);
  });
}
