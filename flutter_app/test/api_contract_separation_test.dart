import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/feature_flags.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';

typedef _Responder = ResponseBody Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);
  final _Responder _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, Object?> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );

(ApiClient, _FakeAdapter) _api(_Responder handler) {
  final _FakeAdapter adapter = _FakeAdapter(handler);
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.ustanomi.test'))
    ..httpClientAdapter = adapter;
  return (ApiClient(dio), adapter);
}

void main() {
  test('real API: ApiMarketplaceRepository.searchPage sends pagination & area',
      () async {
    final (ApiClient api, _FakeAdapter adapter) =
        _api((RequestOptions _) => _jsonResponse(<String, Object?>{
              'status': 'ok',
              'hasMore': true,
              'nextOffset': 40,
              'results': <Object?>[
                <String, Object?>{
                  'id': 15,
                  'proUserId': 42,
                  'proHandle': '@kemal.muzik',
                  'proName': 'Kemal Yılmaz',
                  'skillTitle': 'Bağlama dersi',
                  'professionTitle': 'Müzisyen',
                  'city': 'Konya',
                  'district': 'Selçuklu',
                  'priceTl': '1000',
                  'isKycVerified': true,
                },
              ],
            }));
    final MarketplacePage page = await ApiMarketplaceRepository(api).searchPage(
      const MarketplaceSearch(
        query: 'bağlama',
        city: 'Konya',
        district: 'Selçuklu',
        profession: 'Müzisyen',
      ),
      limit: 20,
      offset: 20,
    );
    final RequestOptions req = adapter.requests.single;
    expect(req.method, 'GET');
    expect(req.path, kSearchMarketplacePath);
    expect(req.queryParameters['q'], 'bağlama');
    expect(req.queryParameters['city'], 'Konya');
    expect(req.queryParameters['district'], 'Selçuklu');
    expect(req.queryParameters['limit'], 20);
    expect(req.queryParameters['offset'], 20);
    expect(page.items.single.proName, 'Kemal Yılmaz');
    expect(page.hasMore, isTrue);
    expect(page.nextOffset, 40);
  });

  test('real API: ApiLeadsRepository.create carries direct-hire video target',
      () async {
    final (ApiClient api, _FakeAdapter adapter) =
        _api((RequestOptions _) => _jsonResponse(<String, Object?>{
              'status': 'ok',
              'lead': <String, Object?>{
                'leadId': 301,
                'serviceTitle': 'Mobilya montajı',
                'category': 'Mobilya Montaj',
                'city': 'Konya',
                'state': 'OPEN_FOR_OFFERS',
                'targetProUserId': 42,
                'sourceTalentPostId': 99,
              },
            }));
    final Lead created = await ApiLeadsRepository(api).create(const LeadDraft(
      serviceTitle: 'Mobilya montajı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      details: 'Gardırop kurulumu yapılacak, Selçuklu.',
      urgency: 'Bu Hafta İçinde',
      targetProUserId: 42,
      sourceTalentPostId: 99,
    ));
    final RequestOptions postReq = adapter.requests.last;
    final Map<String, Object?> body =
        (postReq.data! as Map<Object?, Object?>).cast<String, Object?>();
    expect(postReq.path, kLeadsPath);
    expect(body['targetProUserId'], 42);
    expect(body['sourceTalentPostId'], 99);
    expect(body['city'], 'Konya');
    expect(created.leadId, 301);
    expect(created.targetProUserId, 42);
    expect(created.sourceTalentPostId, 99);
  });

  test('real API: ApiOffersRepository parses offers and posts offer draft',
      () async {
    final (ApiClient api, _FakeAdapter adapter) = _api((RequestOptions req) {
      if (req.method == 'GET') {
        return _jsonResponse(<String, Object?>{
          'status': 'ok',
          'leadId': 301,
          'leadState': 'OPEN_FOR_OFFERS',
          'offers': <Object?>[
            <String, Object?>{
              'offerId': 11,
              'leadId': 301,
              'proUserId': 42,
              'proDisplayName': 'Ahmet Usta',
              'priceTl': 2000,
              'estimatedDuration': '1 İş Günü',
              'warrantyLabel': '12 Ay İşçilik Garantisi',
              'proposalNote': 'Tüm bağlantı parçaları dahil.',
              'state': 'PENDING',
              'proCompletedJobs': 18,
            },
          ],
        });
      }
      return _jsonResponse(<String, Object?>{
        'status': 'ok',
        'offer': <String, Object?>{
          'offerId': 12,
          'leadId': 301,
          'proUserId': 42,
          'priceTl': 2000,
          'state': 'PENDING',
        },
      });
    });
    final ApiOffersRepository repo = ApiOffersRepository(api);
    final List<Offer> offers = await repo.offersFor(301);
    expect(offers.single.leadState, 'OPEN_FOR_OFFERS');
    expect(offers.single.proCompletedJobs, 18);

    final Offer submitted = await repo.submit(const OfferDraft(
      leadId: 301,
      priceKurus: 200000,
      estimatedDuration: '1 İş Günü',
      warrantyLabel: '12 Ay İşçilik Garantisi',
      proposalNote: 'Tüm bağlantı parçaları dahil.',
    ));
    expect(adapter.requests.last.method, 'POST');
    expect(submitted.offerId, 12);
  });

  test('real API: ApiJobsRepository.dispute parses per-party evidence quota',
      () async {
    final (ApiClient api, _) =
        _api((RequestOptions _) => _jsonResponse(<String, Object?>{
              'status': 'ok',
              'jobId': 88,
              'escrowStatus': 'DISPUTED',
              'myEvidenceCount': 0,
              'evidenceMax': 5,
              'evidenceRemaining': 5,
              'case': <String, Object?>{
                'id': 5,
                'jobId': 88,
                'openedByUserId': 1,
                'reasonCode': 'INCOMPLETE',
                'description': 'Montaj eksik bırakıldı.',
                'status': 'RESOLVED_PRO',
                'decisionNote': 'Müşteri onayladı.',
                'resolvedAt': '2026-12-20 12:00:00',
                'createdAt': '2026-12-19 12:00:00',
              },
              'evidence': <Object?>[],
              'decision': null,
            }));
    final DisputeDetail d = await ApiJobsRepository(api).dispute(88);
    expect(d.myEvidenceCount, 0);
    expect(d.evidenceMax, 5);
    expect(d.remainingSlots, 5);
    expect(disputeTimeline(d)[2].done, isTrue);
    expect(disputeTimeline(d)[2].body, 'Müşteri onayladı.');
  });

  test('real API: ApiFeatureFlagsRepository fails closed on server error',
      () async {
    final (ApiClient okApi, _) = _api((RequestOptions _) => _jsonResponse(
          <String, Object?>{
            'status': 'ok',
            'flags': <String, Object?>{
              'gercek_odeme': false,
              'otomatik_aktarim': false,
              'canli_yayin': false,
              'hediye_jeton': false,
              'magaza_urun': false,
              'goruntulu_gorusme': false,
              'otomatik_iptal_bedeli': true,
              'kosullu_iptal_masrafi': true,
              'asamali_odeme_test': false,
              'sablon_motoru': false,
              'begeni': true,
            },
          },
        ));
    final FeatureFlags ok = await ApiFeatureFlagsRepository(okApi).fetch();
    expect(ok.isEnabled('gercek_odeme'), isFalse);
    expect(ok.isEnabled('otomatik_aktarim'), isFalse);
    expect(ok.isEnabled('otomatik_iptal_bedeli'), isFalse);
    expect(ok.isEnabled('kosullu_iptal_masrafi'), isFalse);
    expect(ok.isEnabled('asamali_odeme_test'), isFalse);
    expect(ok.isEnabled('sablon_motoru'), isFalse);
    expect(ok.isEnabled('begeni'), isTrue);
    expect(ok.isEnabled('unknown_flag'), isFalse);

    final (ApiClient errApi, _) = _api((RequestOptions _) =>
        _jsonResponse(<String, Object?>{'error': 'fail'}, status: 500));
    final FeatureFlags fallback =
        await ApiFeatureFlagsRepository(errApi).fetch();
    for (final String k in kRiskyFeatureFlagKeys) {
      expect(fallback.isEnabled(k), isFalse,
          reason: '$k must fail closed on HTTP 500');
    }
    expect(fallback.isEnabled('belge_zorunlu_boya'), isFalse);
    expect(fallback.isEnabled('belge_zorunlu_klima'), isFalse);
  });

  test('TG-07 commission invariant: 12% main scenario in integer kurus', () {
    final EscrowSplitResult s2000 =
        UstanomiDomain.calculateEscrowSplitKurus(200000);
    expect(s2000.platformFeeKurus, 24000); // 240.00 TL
    expect(s2000.proPayoutKurus, 176000); // 1,760.00 TL

    final EscrowSplitResult s15000 =
        UstanomiDomain.calculateEscrowSplitKurus(1500000);
    expect(s15000.platformFeeKurus, 180000); // 1,800.00 TL
    expect(s15000.proPayoutKurus, 1320000); // 13,200.00 TL
  });
}
