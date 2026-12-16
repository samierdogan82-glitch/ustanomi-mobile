import '../legal/legal_texts.dart';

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
    this.leadTitle,
    this.leadState,
    this.proHandle,
    this.proRating,
    this.proRatingCount = 0,
    this.proVerified = false,
    this.proCompletedJobs = 0,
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

  /// With `?mine=1` and the per-lead list the server adds the lead's title
  /// and effective state, so a card can say "Süresi doldu" by itself.
  final String? leadTitle;
  final String? leadState;

  /// What a customer weighs when comparing offers (server: offer_pro_trust).
  final String? proHandle;
  final double? proRating;
  final int proRatingCount;
  final bool proVerified;
  final int proCompletedJobs;

  /// Rated by at least one finished job.
  bool get hasRating => proRating != null && proRatingCount > 0;

  bool get isPending => state == 'PENDING';

  /// The customer may still accept: the offer waits and the lead is open.
  bool get isAcceptable =>
      kWarrantyTerms.containsKey(warrantyLabel) &&
      isPending &&
      (leadState == null || leadState == 'OPEN_FOR_OFFERS');

  Offer copyWith({String? state}) => Offer(
        offerId: offerId,
        leadId: leadId,
        subMerchantId: subMerchantId,
        proDisplayName: proDisplayName,
        category: category,
        priceKurus: priceKurus,
        estimatedDuration: estimatedDuration,
        warrantyLabel: warrantyLabel,
        proposalNote: proposalNote,
        state: state ?? this.state,
        proUserId: proUserId,
        leadTitle: leadTitle,
        leadState: leadState,
        proHandle: proHandle,
        proRating: proRating,
        proRatingCount: proRatingCount,
        proVerified: proVerified,
        proCompletedJobs: proCompletedJobs,
      );

  String get stateLabel => switch (state) {
        'ACCEPTED' => 'Kabul edildi',
        'COMPLETED' => 'Tamamlandı',
        'REJECTED' => 'Seçilmedi',
        'WITHDRAWN' => 'Geri çekildi',
        'EXPIRED' => 'Süresi doldu',
        _ => 'Bekliyor',
      };

  /// Backend sends `priceTl` as a decimal; keep money in integer kuruş.
  factory Offer.fromJson(Map<String, Object?> j) => Offer(
        offerId: int.tryParse('${j['offerId'] ?? 0}') ?? 0,
        leadId: int.tryParse('${j['leadId'] ?? 0}') ?? 0,
        subMerchantId: '${j['subMerchantId'] ?? ''}',
        proDisplayName: '${j['proDisplayName'] ?? 'Uzman'}',
        category: '${j['category'] ?? ''}',
        priceKurus:
            ((double.tryParse('${j['priceTl'] ?? 0}') ?? 0) * 100).round(),
        estimatedDuration: '${j['estimatedDuration'] ?? ''}',
        warrantyLabel: '${j['warrantyLabel'] ?? ''}',
        proposalNote: '${j['proposalNote'] ?? ''}',
        state: '${j['state'] ?? 'PENDING'}',
        proUserId: int.tryParse('${j['proUserId'] ?? 0}') ?? 0,
        leadTitle: j['leadTitle'] is String ? j['leadTitle'] as String : null,
        leadState: j['leadState'] is String && '${j['leadState']}'.isNotEmpty
            ? j['leadState'] as String
            : null,
        proHandle: j['proHandle'] is String && '${j['proHandle']}'.isNotEmpty
            ? j['proHandle'] as String
            : null,
        proRating: j['proRating'] == null
            ? null
            : double.tryParse('${j['proRating']}'),
        proRatingCount: int.tryParse('${j['proRatingCount'] ?? 0}') ?? 0,
        proVerified: j['proVerified'] == true || '${j['proVerified']}' == '1',
        proCompletedJobs: int.tryParse('${j['proCompletedJobs'] ?? 0}') ?? 0,
      );

  /// First number in the warranty label ("12 Ay ..." -> 12); 0 when none.
  int get warrantyMonths =>
      int.tryParse(RegExp(r'\d+').firstMatch(warrantyLabel)?.group(0) ?? '') ??
      0;

  bool get isAccepted => state == 'ACCEPTED';
}

/// What a pro sends to `pro_offers.php` (POST); validation mirrors the server.
/// Smallest offer the server accepts (api/pro_offers.php PRO_OFFER_MIN_KURUS).
const int kMinOfferKurus = 1000;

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
        if (priceKurus <= 0)
          'price': 'Geçerli bir fiyat girin.'
        else if (priceKurus < kMinOfferKurus)
          'price': 'Teklif en az 10 TL olmalı.',
        if (!kOfferWarranties.contains(warrantyLabel))
          'warranty': 'Geçerli bir ek garanti seçin.',
        if (RegExp('garant[iİıI]|güvence|warranty|guarantee', caseSensitive: false)
            .hasMatch('$estimatedDuration $proposalNote'))
          'note': 'Garanti koşullarını yalnızca ek garanti alanından seçin.'
        else if (proposalNote.trim().length < minNote)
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

final List<String> kOfferWarranties =
    kWarrantyTerms.keys.toList(growable: false);

String warrantyDetails(String label) =>
    kWarrantyTerms[label] ?? 'Koşullar güncel değil. Teklif yenilenmeli.';

/// The two documents a customer confirms before paying for an offer
/// (Ön Bilgilendirme Formu + Mesafeli Hizmet Sözleşmesi). Sent to
/// checkout.php as `consents`; the server answers 400 CONSENT_REQUIRED
/// with field errors unless both flags are true and the version is current.
class CheckoutConsent {
  const CheckoutConsent({
    required this.preInfoAccepted,
    required this.distanceContractAccepted,
    this.termsVersion = kLegalVersion,
  });

  /// Both boxes ticked, current texts.
  static const CheckoutConsent accepted =
      CheckoutConsent(preInfoAccepted: true, distanceContractAccepted: true);

  final bool preInfoAccepted;
  final bool distanceContractAccepted;
  final String termsVersion;

  bool get isComplete =>
      preInfoAccepted &&
      distanceContractAccepted &&
      termsVersion == kLegalVersion;

  /// Field errors the way checkout.php reports them; empty when complete.
  Map<String, String> validate() => <String, String>{
        if (!preInfoAccepted)
          'preInfoAccepted':
              'Ön Bilgilendirme Formu\'nu okuyup onaylamanız gerekir.',
        if (!distanceContractAccepted)
          'distanceContractAccepted':
              'Mesafeli Hizmet Sözleşmesi\'ni okuyup onaylamanız gerekir.',
        if (termsVersion != kLegalVersion)
          'termsVersion':
              'Kullanım Koşulları güncellendi; lütfen güncel metni kabul edin.',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'preInfoAccepted': preInfoAccepted,
        'distanceContractAccepted': distanceContractAccepted,
        'termsVersion': termsVersion,
      };
}

class CheckoutResult {
  const CheckoutResult({
    required this.transactionId,
    required this.totalKurus,
    required this.proShareKurus,
    required this.platformFeeKurus,
    required this.escrowStatus,
    this.requiresAction = false,
    this.paymentUrl,
  });

  final String transactionId;
  final int totalKurus;
  final int proShareKurus;
  final int platformFeeKurus;
  final String escrowStatus;

  /// True only when a payment provider answered with a 3DS redirect
  /// (api/checkout.php, docs/ROADMAP.md:726); FakeGateway never sets this.
  final bool requiresAction;

  /// Set only when [requiresAction] is true: where the 3DS webview opens.
  final String? paymentUrl;

  static int _kurus(Object? tl) =>
      ((double.tryParse('${tl ?? 0}') ?? 0) * 100).round();

  factory CheckoutResult.fromJson(Map<String, Object?> j) => CheckoutResult(
        transactionId: '${j['transactionId'] ?? ''}',
        totalKurus: _kurus(j['totalAmount']),
        proShareKurus: _kurus(j['subMerchantShare']),
        platformFeeKurus: _kurus(j['platformCommission']),
        escrowStatus: '${j['escrowStatus'] ?? ''}',
        requiresAction: j['requiresAction'] == true,
        paymentUrl: (j['paymentUrl'] as String?)?.isNotEmpty == true
            ? j['paymentUrl'] as String
            : null,
      );
}

enum OfferSort { price, warranty, rating }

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
    case OfferSort.rating:
      // Rated pros first (best first), unrated after; ties by price.
      l.sort((Offer a, Offer b) {
        final double ra = a.hasRating ? a.proRating! : -1;
        final double rb = b.hasRating ? b.proRating! : -1;
        final int r = rb.compareTo(ra);
        return r != 0 ? r : a.priceKurus.compareTo(b.priceKurus);
      });
  }
  return l;
}
