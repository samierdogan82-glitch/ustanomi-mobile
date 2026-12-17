import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../pro_onboarding/payout_profile.dart';
import 'offer_models.dart';

const String kOffersPath = String.fromEnvironment('USTANOMI_OFFERS_PATH',
    defaultValue: '/api/pro_offers.php');
const String kCheckoutPath = String.fromEnvironment('USTANOMI_CHECKOUT_PATH',
    defaultValue: '/api/checkout.php');

const String kRevisionPath = String.fromEnvironment('USTANOMI_REVISION_PATH',
    defaultValue: '/api/offer_revision.php');

abstract interface class OffersRepository {
  Future<void> propose(Offer offer, OfferDraft draft, {int? messageId});
  Future<void> decide(Offer offer, {required bool approve});
  Future<List<Offer>> offersFor(int leadId);

  /// The signed-in pro's offers on [leadId] (the server filters by pro).
  Future<List<Offer>> myOffersFor(int leadId);

  /// The lead's state as the server sees it (expired included), for a pro
  /// who opens a lead without any offer on it yet (from a notification).
  Future<String?> leadStateOf(int leadId);

  /// Pro side: POST a new offer; returns it as stored.
  Future<Offer> submit(OfferDraft draft);

  /// Every offer the signed-in pro made, newest first ("Tekliflerim").
  Future<List<Offer>> myOffers();

  /// Takes a pending offer back; the pro may then bid again.
  Future<void> withdraw(int offerId);

  /// Moves the payment into escrow for [offer]. Idempotent per lead+offer.
  /// [consent] carries the two checkout documents the customer ticked; the
  /// server refuses (400 CONSENT_REQUIRED) unless both are accepted.
  Future<CheckoutResult> accept(Offer offer,
      {CheckoutConsent consent = CheckoutConsent.accepted});
}

class ApiOffersRepository implements OffersRepository {
  ApiOffersRepository(this._api);
  final ApiClient _api;

  @override
  Future<void> propose(Offer offer, OfferDraft draft, {int? messageId}) async {
    if (!offer.canRevise ||
        draft.kind != 'FINAL' ||
        draft.leadId != offer.leadId ||
        draft.validate().isNotEmpty ||
        draft.proposalNote.trim().length > 500) {
      throw ApiException('Teklifi ve değişiklik açıklamasını kontrol edin.');
    }
    await _api.post(kRevisionPath, <String, Object?>{
      'action': 'propose',
      'leadId': offer.leadId,
      'offerId': offer.offerId,
      'baseVersion': offer.quote!.version,
      'version': offer.nextVersion,
      ...draft.pricing,
      'changeNote': draft.proposalNote.trim(),
      if (messageId != null) 'messageId': messageId,
    });
  }

  @override
  Future<void> decide(Offer offer, {required bool approve}) async {
    if (!offer.isOpen || !offer.awaitingDecision) {
      throw ApiException('Teklifleri yenileyin.');
    }
    await _api.post(kRevisionPath, <String, Object?>{
      'action': approve ? 'approve' : 'decline',
      'leadId': offer.leadId,
      'offerId': offer.offerId,
      'baseVersion': offer.quote!.version,
      'version': offer.proposal!.version,
      'totalKurus': offer.proposal!.totalKurus,
    });
  }

  @override
  Future<List<Offer>> offersFor(int leadId) async {
    final Object? r =
        await _api.get(kOffersPath, query: <String, Object?>{'leadId': leadId});
    return _parse(r);
  }

  static List<Offer> _parse(Object? r) {
    final Object? list = r is Map ? r['offers'] : r;
    if (list is! List) return const <Offer>[];
    // The lead's state travels in the envelope; every offer carries it.
    final Object? leadState = r is Map ? r['leadState'] : null;
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) => Offer.fromJson(<String, Object?>{
              ...m.cast<String, Object?>(),
              if (m['leadState'] == null && leadState is String)
                'leadState': leadState,
            }))
        .toList(growable: false);
  }

  @override
  Future<List<Offer>> myOffersFor(int leadId) => offersFor(leadId);

  @override
  Future<String?> leadStateOf(int leadId) async {
    final Object? r =
        await _api.get(kOffersPath, query: <String, Object?>{'leadId': leadId});
    final Object? state = r is Map ? r['leadState'] : null;
    return state is String && state.isNotEmpty ? state : null;
  }

  @override
  Future<List<Offer>> myOffers() async =>
      _parse(await _api.get(kOffersPath, query: <String, Object?>{'mine': 1}));

  @override
  Future<void> withdraw(int offerId) => _api.post(
      kOffersPath, <String, Object?>{'action': 'withdraw', 'offerId': offerId});

  @override
  Future<Offer> submit(OfferDraft draft) async {
    final Object? r = await _api.post(kOffersPath, draft.toJson());
    final Object? o = r is Map ? r['offer'] : null;
    if (o is! Map) throw ApiException('Teklif gönderilemedi.');
    return Offer.fromJson(o.cast<String, Object?>());
  }

  @override
  Future<CheckoutResult> accept(Offer offer,
      {CheckoutConsent consent = CheckoutConsent.accepted}) async {
    if (!offer.isAcceptable) {
      throw ApiException('Güncel kesin fiyatı kontrol edin.', statusCode: 409);
    }
    final OfferQuote quote = offer.quote!;
    final Object? r = await _api.post(kCheckoutPath, <String, Object?>{
      'leadId': offer.leadId,
      'offerId': offer.offerId,
      'subMerchantId': offer.subMerchantId,
      'offerVersion': quote.version,
      'totalKurus': quote.totalKurus,
      'idempotencyKey':
          'chk_${offer.leadId}_${offer.offerId}_v${quote.version}',
      'consents': consent.toJson(),
    });
    if (r is! Map) throw ApiException('Ödeme başlatılamadı.');
    return CheckoutResult.fromJson(r.cast<String, Object?>());
  }
}

class DemoOffersRepository implements OffersRepository {
  /// [payoutReady] mirrors the pro_offers.php gate: when it returns false a
  /// submit fails with 409 PAYOUT_PROFILE_REQUIRED. Null = no gate.
  DemoOffersRepository({bool Function()? payoutReady})
      : _payoutReady = payoutReady;

  final bool Function()? _payoutReady;
  final Map<int, int> _accepted = <int, int>{};

  int _index(Offer offer) {
    final int i = _submitted.indexWhere(
        (o) => o.offerId == offer.offerId && o.leadId == offer.leadId);
    if (i < 0 ||
        _accepted.containsKey(offer.leadId) ||
        !_submitted[i].isOpen ||
        _submitted[i].nextVersion != offer.nextVersion ||
        _submitted[i].quote?.version != offer.quote?.version ||
        _submitted[i].proposal?.version != offer.proposal?.version) {
      throw ApiException('Teklifleri yenileyin.', statusCode: 409);
    }
    return i;
  }

  @override
  Future<void> propose(Offer offer, OfferDraft draft, {int? messageId}) async {
    final int i = _index(offer);
    if (!offer.canRevise ||
        draft.kind != 'FINAL' ||
        draft.leadId != offer.leadId ||
        draft.validate().isNotEmpty ||
        draft.proposalNote.trim().length > 500) {
      throw ApiException('Değişiklik geçersiz.');
    }
    _submitted[i] = offer.copyWith(history: <OfferQuote>[
      for (final q in offer.versions)
        q.status == 'PROPOSED' ? q.withStatus('EXPIRED') : q,
      draft.demoQuote(offer.nextVersion, base: offer.quote!.version),
    ]);
  }

  @override
  Future<void> decide(Offer offer, {required bool approve}) async {
    final int i = _index(offer);
    if (!offer.awaitingDecision) throw ApiException('Teklifleri yenileyin.');
    _submitted[i] = offer.copyWith(history: <OfferQuote>[
      for (final q in offer.versions)
        if (q.status == 'PROPOSED')
          q.withStatus(approve ? 'CURRENT' : 'DECLINED')
        else if (approve && q.status == 'CURRENT')
          q.withStatus('REPLACED')
        else
          q,
    ]);
  }

  final List<Offer> _submitted = <Offer>[];
  static const int demoProUserId = 2;

  @override
  Future<String?> leadStateOf(int leadId) async => null; // demo leads stay open

  @override
  Future<List<Offer>> myOffersFor(int leadId) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return _submitted
        .where((Offer o) => o.leadId == leadId)
        .toList(growable: false)
        .reversed
        .toList(growable: false);
  }

  @override
  Future<List<Offer>> myOffers() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return _submitted.reversed.toList(growable: false);
  }

  @override
  Future<void> withdraw(int offerId) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final int i = _submitted.indexWhere((Offer o) => o.offerId == offerId);
    if (i < 0) throw ApiException('Teklif bulunamadı.', statusCode: 404);
    if (!_submitted[i].isPending) {
      throw ApiException('Yalnız bekleyen teklif geri çekilebilir.',
          statusCode: 409);
    }
    _submitted[i] = _submitted[i].copyWith(state: 'WITHDRAWN');
  }

  @override
  Future<Offer> submit(OfferDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Map<String, String> errors = draft.validate();
    if (errors.isNotEmpty) throw ApiException(errors.values.first);
    // One live offer per lead, as on the server.
    if (_submitted.any((Offer o) => o.leadId == draft.leadId && o.isPending)) {
      throw ApiException(
          'Bu talepte bekleyen bir teklifin var. Yeni teklif için önce onu geri çek.',
          statusCode: 409,
          errorCode: 'OFFER_ALREADY_PENDING');
    }
    final bool Function()? gate = _payoutReady;
    if (gate != null && !gate()) {
      throw ApiException(
          'Teklif vermek için önce ödeme bilgilerinizi (IBAN, unvan, TCKN/VKN) girin.',
          statusCode: 409,
          errorCode: kErrorPayoutProfileRequired);
    }
    final OfferQuote first = draft.demoQuote(1);
    final Offer offer = Offer(
      quote: first,
      versions: <OfferQuote>[first],
      customerId: 1,
      offerId: 1000 + _submitted.length + 1,
      leadId: draft.leadId,
      proUserId: demoProUserId,
      subMerchantId: 'demo_sm_me',
      proDisplayName: 'Uzman Demo',
      category: 'Elektrik',
      priceKurus: draft.priceKurus,
      estimatedDuration: draft.estimatedDuration,
      warrantyLabel: draft.warrantyLabel,
      proposalNote: draft.proposalNote.trim(),
      state: 'PENDING',
      leadTitle: 'Talep #${draft.leadId}',
      leadState: 'OPEN_FOR_OFFERS',
    );
    _submitted.add(offer);
    return offer;
  }

  @override
  Future<List<Offer>> offersFor(int leadId) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    Offer o(int id, String name, int tl, String dur, String warranty,
            String note,
            {String? handle,
            double? rating,
            int ratings = 0,
            bool verified = false,
            int jobs = 0}) =>
        Offer(
          offerId: leadId * 10 + id,
          leadId: leadId,
          subMerchantId: 'demo_sm_$id',
          proDisplayName: name,
          category: 'Elektrik',
          priceKurus: tl * 100,
          quote: OfferDraft(
                  leadId: leadId,
                  priceKurus: tl * 100,
                  estimatedDuration: dur,
                  warrantyLabel: warranty,
                  proposalNote: note)
              .demoQuote(1),
          estimatedDuration: dur,
          warrantyLabel: warranty,
          proposalNote: note,
          state: _accepted[leadId] == leadId * 10 + id
              ? 'ACCEPTED'
              : _accepted.containsKey(leadId)
                  ? 'REJECTED'
                  : 'PENDING',
          proUserId: id + 1,
          proHandle: handle,
          proRating: rating,
          proRatingCount: ratings,
          proVerified: verified,
          proCompletedJobs: jobs,
        );
    return <Offer>[
      o(1, 'Mehmet Kaya', 1650, '1 İş Günü', 'Ek garanti yok',
          'Malzeme dahil, aynı gün keşif.',
          handle: 'mehmet.elektrik',
          rating: 4.9,
          ratings: 38,
          verified: true,
          jobs: 41),
      o(2, 'Kemal Öztürk', 1400, '2-3 İş Günü', '6 ay usta işçilik garantisi',
          'Malzeme müşteriden.',
          rating: 4.2, ratings: 6, jobs: 7),
      o(3, 'Ayşe Demir', 1890, 'Bugün', 'Ek garanti yok',
          'Acil müdahale, faturalı.',
          handle: 'ayse.elektrik',
          rating: 4.8,
          ratings: 112,
          verified: true,
          jobs: 130),
      ..._submitted.where((Offer s) => s.leadId == leadId),
    ];
  }

  @override
  Future<CheckoutResult> accept(Offer offer,
      {CheckoutConsent consent = CheckoutConsent.accepted}) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    // Same gate as checkout.php: no money moves without both documents.
    final Map<String, String> errors = consent.validate();
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first,
          statusCode: 400, errorCode: 'CONSENT_REQUIRED');
    }
    if (!offer.isAcceptable || _accepted.containsKey(offer.leadId)) {
      throw ApiException('Teklifleri yenileyin.', statusCode: 409);
    }
    if (_submitted
        .any((o) => o.offerId == offer.offerId && o.leadId == offer.leadId)) {
      final int i = _index(offer);
      _submitted[i] = _submitted[i].copyWith(state: 'ACCEPTED');
    }
    _accepted[offer.leadId] = offer.offerId;
    final EscrowSplitResult s =
        UstanomiDomain.calculateEscrowSplitKurus(offer.priceKurus);
    return CheckoutResult(
      transactionId: 'demo_tx_${offer.offerId}',
      totalKurus: s.totalKurus,
      proShareKurus: s.proPayoutKurus,
      platformFeeKurus: s.platformFeeKurus,
      escrowStatus: 'HAVUZ_HESAPTA',
    );
  }
}

final Provider<OffersRepository> offersRepositoryProvider =
    Provider<OffersRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  if (api.isConfigured) return ApiOffersRepository(api);
  // Demo pros must save payout details once, like on the server.
  return DemoOffersRepository(payoutReady: () {
    final PayoutProfileRepository p = ref.read(payoutProfileRepositoryProvider);
    return p is! DemoPayoutProfileRepository || p.isReady;
  });
});

/// The pro's own offers on a lead; invalidated after a submit.
final myOffersProvider = FutureProvider.family<List<Offer>, int>(
    (Ref ref, int leadId) =>
        ref.watch(offersRepositoryProvider).myOffersFor(leadId));

final proLeadStateProvider = FutureProvider.family<String?, int>(
    (Ref ref, int leadId) =>
        ref.watch(offersRepositoryProvider).leadStateOf(leadId));

final offersProvider = FutureProvider.family<List<Offer>, int>(
    (Ref ref, int leadId) =>
        ref.watch(offersRepositoryProvider).offersFor(leadId));

/// All of the signed-in pro's offers ("Tekliflerim" tab).
final FutureProvider<List<Offer>> myAllOffersProvider =
    FutureProvider<List<Offer>>(
        (Ref ref) => ref.watch(offersRepositoryProvider).myOffers());
