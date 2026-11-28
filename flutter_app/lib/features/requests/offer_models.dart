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
    this.proUserId = 0,
  });

  final int offerId;
  final int proUserId;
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
        proUserId: int.tryParse('${j['proUserId'] ?? 0}') ?? 0,
      );

  /// First number in the warranty label ("12 Ay ..." -> 12); 0 when none.
  int get warrantyMonths =>
      int.tryParse(RegExp(r'\d+').firstMatch(warrantyLabel)?.group(0) ?? '') ??
      0;

  bool get isAccepted => state == 'ACCEPTED';
}

/// What a pro sends to `pro_offers.php` (POST); validation mirrors the server.
class OfferDraft {
  const OfferDraft({
    required this.leadId,
    required this.priceKurus,
    required this.estimatedDuration,
    required this.warrantyLabel,
    required this.proposalNote,
  });

  final int leadId;
  final int priceKurus;
  final String estimatedDuration;
  final String warrantyLabel;
  final String proposalNote;

  static const int minNote = 5;
  static const int maxNote = 1500;

  /// Field -> message; empty when valid.
  Map<String, String> validate() => <String, String>{
        if (leadId <= 0) 'lead': 'Talep bulunamadı.',
        if (priceKurus <= 0) 'price': 'Geçerli bir fiyat girin.',
        if (proposalNote.trim().length < minNote)
          'note': 'Teklif açıklaması en az $minNote karakter olmalı.',
        if (proposalNote.trim().length > maxNote)
          'note': 'En fazla $maxNote karakter.',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'leadId': leadId,
        'priceTl': priceKurus / 100,
        'estimatedDuration': estimatedDuration,
        'warrantyLabel': warrantyLabel,
        'proposalNote': proposalNote.trim(),
        'claimedRole': 'MASTER',
      };
}

const List<String> kOfferDurations = <String>[
  'Bugün',
  '1 İş Günü',
  '1-2 İş Günü',
  '2-3 İş Günü',
  '1 Hafta',
];

const List<String> kOfferWarranties = <String>[
  '6 Ay İşçilik Garantisi',
  '12 Ay Ustanomi İşçilik Garantisi',
  '24 Ay Ustanomi İşçilik Garantisi',
];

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
