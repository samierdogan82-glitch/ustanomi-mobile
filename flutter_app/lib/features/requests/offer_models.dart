/// A pro's offer on a lead (`api/pro_offers.php`).
class Offer {
  const Offer({
    required this.offerId,
    required this.leadId,
    required this.subMerchantId,
    required this.proDisplayName,
    required this.category,
    required this.priceKurus,
    required this.estimatedDuration,
    required this.warrantyLabel,
    required this.proposalNote,
    required this.state,
  });

  final int offerId;
  final int leadId;
  final String subMerchantId;
  final String proDisplayName;
  final String category;
  final int priceKurus;
  final String estimatedDuration;
  final String warrantyLabel;
  final String proposalNote;
  final String state;

  /// Backend sends `priceTl` as a decimal; keep money in integer kuruş.
  factory Offer.fromJson(Map<String, Object?> j) => Offer(
        offerId: int.tryParse('${j['offerId'] ?? 0}') ?? 0,
        leadId: int.tryParse('${j['leadId'] ?? 0}') ?? 0,
        subMerchantId: '${j['subMerchantId'] ?? ''}',
        proDisplayName: '${j['proDisplayName'] ?? 'Usta'}',
        category: '${j['category'] ?? ''}',
        priceKurus:
            ((double.tryParse('${j['priceTl'] ?? 0}') ?? 0) * 100).round(),
        estimatedDuration: '${j['estimatedDuration'] ?? ''}',
        warrantyLabel: '${j['warrantyLabel'] ?? ''}',
        proposalNote: '${j['proposalNote'] ?? ''}',
        state: '${j['state'] ?? 'PENDING'}',
      );

  /// First number in the warranty label ("12 Ay ..." -> 12); 0 when none.
  int get warrantyMonths =>
      int.tryParse(RegExp(r'\d+').firstMatch(warrantyLabel)?.group(0) ?? '') ??
      0;

  bool get isAccepted => state == 'ACCEPTED';
}

class CheckoutResult {
  const CheckoutResult({
    required this.transactionId,
    required this.totalKurus,
    required this.proShareKurus,
    required this.platformFeeKurus,
    required this.escrowStatus,
  });

  final String transactionId;
  final int totalKurus;
  final int proShareKurus;
  final int platformFeeKurus;
  final String escrowStatus;

  static int _kurus(Object? tl) =>
      ((double.tryParse('${tl ?? 0}') ?? 0) * 100).round();

  factory CheckoutResult.fromJson(Map<String, Object?> j) => CheckoutResult(
        transactionId: '${j['transactionId'] ?? ''}',
        totalKurus: _kurus(j['totalAmount']),
        proShareKurus: _kurus(j['subMerchantShare']),
        platformFeeKurus: _kurus(j['platformCommission']),
        escrowStatus: '${j['escrowStatus'] ?? ''}',
      );
}

enum OfferSort { price, warranty }

List<Offer> sortOffers(List<Offer> offers, OfferSort sort) {
  final List<Offer> l = List<Offer>.of(offers);
  switch (sort) {
    case OfferSort.price:
      l.sort((Offer a, Offer b) => a.priceKurus.compareTo(b.priceKurus));
    case OfferSort.warranty:
      l.sort((Offer a, Offer b) {
        final int w = b.warrantyMonths.compareTo(a.warrantyMonths);
        return w != 0 ? w : a.priceKurus.compareTo(b.priceKurus);
      });
  }
  return l;
}
