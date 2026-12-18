import '../legal/legal_texts.dart';
import '../payments/payment_return.dart';
import 'offer_quote.dart';
export 'offer_quote.dart';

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
    this.quote,
    this.proposal,
    this.versions = const <OfferQuote>[],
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
  final OfferQuote? quote, proposal;
  final List<OfferQuote> versions;
  int get nextVersion =>
      versions.fold<int>(quote?.version ?? 0,
          (int n, OfferQuote q) => q.version > n ? q.version : n) +
      1;
  bool get awaitingDecision => proposal != null && !proposal!.expired;
  bool get isOpen =>
      isPending && (leadState == null || leadState == 'OPEN_FOR_OFFERS');
  bool get canRevise =>
      isOpen &&
      quote?.status == 'CURRENT' &&
      kWarrantyTerms.containsKey(warrantyLabel) &&
      !awaitingDecision;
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
      canRevise &&
      quote!.valid &&
      !quote!.expired &&
      quote!.kind == 'FINAL' &&
      quote!.totalKurus == priceKurus;

  Offer copyWith({String? state, List<OfferQuote>? history}) {
    final OfferQuote? current = history == null
        ? quote
        : history.where((q) => q.status == 'CURRENT').firstOrNull;
    return Offer(
      quote: current,
      versions: history ?? versions,
      proposal: history == null
          ? proposal
          : history.where((q) => q.status == 'PROPOSED').firstOrNull,
      offerId: offerId,
      leadId: leadId,
      subMerchantId: subMerchantId,
      proDisplayName: proDisplayName,
      category: category,
      priceKurus: current?.totalKurus ?? priceKurus,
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
  }

  String get stateLabel => switch (state) {
        'ACCEPTED' => 'Kabul edildi',
        'COMPLETED' => 'Tamamlandı',
        'REJECTED' => 'Seçilmedi',
        'WITHDRAWN' => 'Geri çekildi',
        'EXPIRED' => 'Süresi doldu',
        _ => 'Bekliyor',
      };

  /// Legacy prices can be displayed but never authorize a payment.
  factory Offer.fromJson(Map<String, Object?> j) {
    final OfferQuote? current = OfferQuote.parse(j['quote']);
    final OfferQuote? pending = OfferQuote.parse(j['proposal']);
    final bool inconsistent = (j.containsKey('offerVersion') &&
            (j['offerVersion'] is! int ||
                j['offerVersion'] != current?.version)) ||
        (j.containsKey('totalKurus') &&
            (j['totalKurus'] is! int ||
                j['totalKurus'] != current?.totalKurus)) ||
        j['proposal'] != null &&
            (pending == null ||
                pending.status != 'PROPOSED' ||
                pending.baseVersion != current?.version ||
                pending.kind != 'FINAL' ||
                pending.version <= pending.baseVersion);
    return Offer(
      quote: inconsistent ? null : current,
      proposal: inconsistent ? null : pending,
      versions: j['versions'] is List
          ? (j['versions'] as List)
              .map(OfferQuote.parse)
              .whereType<OfferQuote>()
              .toList(growable: false)
          : const <OfferQuote>[],
      offerId: int.tryParse('${j['offerId'] ?? 0}') ?? 0,
      leadId: int.tryParse('${j['leadId'] ?? 0}') ?? 0,
      subMerchantId: '${j['subMerchantId'] ?? ''}',
      proDisplayName: '${j['proDisplayName'] ?? 'Uzman'}',
      category: '${j['category'] ?? ''}',
      priceKurus: current?.totalKurus ??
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
      proRating:
          j['proRating'] == null ? null : double.tryParse('${j['proRating']}'),
      proRatingCount: int.tryParse('${j['proRatingCount'] ?? 0}') ?? 0,
      proVerified: j['proVerified'] == true || '${j['proVerified']}' == '1',
      proCompletedJobs: int.tryParse('${j['proCompletedJobs'] ?? 0}') ?? 0,
    );
  }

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
    this.materialKurus = 0,
    this.travelKurus = 0,
    this.taxKurus = 0,
    this.kind = 'FINAL',
    this.validHours = 24,
    this.exclusions = 'Yok',
  });

  final int materialKurus, travelKurus, taxKurus, validHours;
  final String kind, exclusions;
  int get laborKurus => priceKurus - materialKurus - travelKurus - taxKurus;

  Map<String, Object?> get pricing => <String, Object?>{
        'laborKurus': laborKurus,
        'materialKurus': materialKurus,
        'travelKurus': travelKurus,
        'taxKurus': taxKurus,
        'totalKurus': priceKurus,
        'kind': kind,
        'validHours': validHours,
        'exclusions': exclusions.trim(),
      };

  OfferQuote demoQuote(int version, {int base = 0}) =>
      OfferQuote.parse(<String, Object?>{
        ...pricing,
        'version': version,
        'baseVersion': base,
        'status': base == 0 ? 'CURRENT' : 'PROPOSED',
        'validUntil':
            DateTime.now().millisecondsSinceEpoch ~/ 1000 + validHours * 3600,
        'changeNote': base == 0 ? '' : proposalNote.trim(),
      })!;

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
        if (priceKurus > 1000000000 ||
            laborKurus < 0 ||
            materialKurus < 0 ||
            taxKurus < 0 ||
            travelKurus < 0)
          'price': 'Fiyat kalemlerini kontrol edin.',
        if (validHours < 1 || validHours > 336) 'hours': '1–336 saat girin.',
        if (kind != 'FINAL' && kind != 'ESTIMATE')
          'kind': 'Fiyat türünü seçin.',
        if (exclusions.trim().isEmpty || exclusions.trim().length > 500)
          'exclusions': 'Kapsam dışı işleri yazın. Yoksa Yok yazın.',
        if (!kOfferWarranties.contains(warrantyLabel))
          'warranty': 'Geçerli bir ek garanti seçin.',
        if (RegExp('garant[iİıI]|güvence|warranty|guarantee',
                caseSensitive: false)
            .hasMatch('$estimatedDuration $proposalNote $exclusions'))
          'note': 'Garanti koşullarını yalnızca ek garanti alanından seçin.'
        else if (proposalNote.trim().length < minNote)
          'note': 'Teklif açıklaması en az $minNote karakter olmalı.',
        if (proposalNote.trim().length > maxNote)
          'note': 'En fazla $maxNote karakter.',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'leadId': leadId,
        ...pricing,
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
    this.returnBaseUrl,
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

  /// Public HTTPS return origin sent by the server when [requiresAction] is true.
  final String? returnBaseUrl;

  static int _kurus(Object? tl) =>
      ((double.tryParse('${tl ?? 0}') ?? 0) * 100).round();

  factory CheckoutResult.fromJson(Map<String, Object?> j) => CheckoutResult(
        transactionId: '${j['transactionId'] ?? ''}',
        totalKurus: j['totalKurus'] is int
            ? j['totalKurus'] as int
            : _kurus(j['totalAmount']),
        proShareKurus: _kurus(j['subMerchantShare']),
        platformFeeKurus: _kurus(j['platformCommission']),
        escrowStatus: '${j['escrowStatus'] ?? ''}',
        requiresAction: j['requiresAction'] == true,
        paymentUrl:
            j['requiresAction'] == true && isPaymentStartUrl(j['paymentUrl'])
                ? j['paymentUrl'] as String
                : null,
        returnBaseUrl: j['requiresAction'] == true &&
                isPaymentReturnBase(j['returnBaseUrl'])
            ? j['returnBaseUrl'] as String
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
