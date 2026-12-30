import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';

/// Canned checkout.php: records the body, answers like a fresh escrow.
class _CheckoutServer implements HttpClientAdapter {
  final List<Map<String, Object?>> bodies = <Map<String, Object?>>[];
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    Map<String, Object?> body;
    if (options.path.contains('csrf')) {
      body = <String, Object?>{'status': 'ok', 'csrf_token': 'tok'};
    } else {
      if (options.data is Map) {
        bodies.add((options.data as Map).cast<String, Object?>());
      }
      body = <String, Object?>{
        'status': 'ok',
        'transactionId': 'tx_1',
        'totalAmount': 1650,
        'subMerchantShare': 1452,
        'platformCommission': 198,
        'escrowStatus': 'HAVUZ_HESAPTA',
      };
    }
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

const Map<String, Object?> _quote = <String, Object?>{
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
};
final Offer _offer = Offer(
  quote: OfferQuote.parse(_quote),
  offerId: 11,
  leadId: 1,
  subMerchantId: 'sm_1',
  proDisplayName: 'Mehmet Kaya',
  category: 'Elektrik',
  priceKurus: 165000,
  estimatedDuration: '1 İş Günü',
  warrantyLabel: 'Ek garanti yok',
  proposalNote: '',
  state: 'PENDING',
);

void main() {
  group('CheckoutConsent', () {
    test('complete only when both ticked on the current version', () {
      expect(CheckoutConsent.accepted.isComplete, isTrue);
      expect(CheckoutConsent.accepted.validate(), isEmpty);
      const CheckoutConsent half = CheckoutConsent(
          preInfoAccepted: true, distanceContractAccepted: false);
      expect(half.isComplete, isFalse);
      expect(half.validate().keys, <String>['distanceContractAccepted']);
      const CheckoutConsent stale = CheckoutConsent(
          preInfoAccepted: true,
          distanceContractAccepted: true,
          termsVersion: '2020-01-01');
      expect(stale.validate().keys, <String>['termsVersion']);
      expect(
          const CheckoutConsent(
                  preInfoAccepted: false, distanceContractAccepted: false)
              .validate()
              .length,
          2);
    });

    test('toJson matches the checkout.php field names', () {
      expect(CheckoutConsent.accepted.toJson(), <String, Object?>{
        'preInfoAccepted': true,
        'distanceContractAccepted': true,
        'termsVersion': kLegalVersion,
      });
    });
  });

  group('repositories', () {
    test('ApiOffersRepository.accept posts the consents object', () async {
      final _CheckoutServer server = _CheckoutServer();
      final ApiOffersRepository repo = ApiOffersRepository(ApiClient(
          Dio(BaseOptions(baseUrl: 'https://example.invalid'))
            ..httpClientAdapter = server,
          store: MemorySessionStore()));
      final CheckoutResult r = await repo.accept(_offer);
      expect(server.paths.last, kCheckoutPath);
      final Map<String, Object?> body = server.bodies.single;
      expect(body['leadId'], 1);
      expect(body['offerId'], 11);
      expect(body['offerVersion'], 3);
      expect(body['totalKurus'], 165000);
      expect(body['idempotencyKey'], 'chk_1_11_v3');
      expect(body['consents'], <String, Object?>{
        'preInfoAccepted': true,
        'distanceContractAccepted': true,
        'termsVersion': kLegalVersion,
      });
      expect(r.totalKurus, 165000);
    });

    test('revision and decision refer to distinct base and proposed versions',
        () async {
      final server = _CheckoutServer();
      final repo = ApiOffersRepository(ApiClient(
          Dio(BaseOptions(baseUrl: 'https://example.invalid'))
            ..httpClientAdapter = server,
          store: MemorySessionStore()));
      const change = OfferDraft(
          leadId: 1,
          priceKurus: 215000,
          materialKurus: 50000,
          estimatedDuration: '1 İş Günü',
          warrantyLabel: 'Ek garanti yok',
          proposalNote: 'Ek raf montajı');
      await repo.propose(_offer, change, messageId: 42);
      expect(server.paths.last, kRevisionPath);
      expect(server.bodies.single, containsPair('messageId', 42));
      expect(server.bodies.single['version'], 4);
      expect(server.bodies.single['baseVersion'], 3);
      expect(server.bodies.single['totalKurus'], 215000);
      expect(server.bodies.single['laborKurus'], 165000);
      final pending = _offer
          .copyWith(history: [_offer.quote!, change.demoQuote(4, base: 3)]);
      await expectLater(repo.accept(pending), throwsA(isA<ApiException>()));
      await repo.decide(pending, approve: true);
      expect(server.bodies.last['action'], 'approve');
      expect(server.bodies.last['version'], 4);
      expect(server.bodies.last['totalKurus'], 215000);
      expect(server.bodies.length, 2);
    });

    test('DemoOffersRepository refuses an incomplete consent', () async {
      final DemoOffersRepository repo = DemoOffersRepository();
      await expectLater(
        repo.accept(_offer,
            consent: const CheckoutConsent(
                preInfoAccepted: true, distanceContractAccepted: false)),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.statusCode, 'status', 400)
            .having(
                (ApiException e) => e.errorCode, 'code', 'CONSENT_REQUIRED')),
      );
      final List<Offer> after = await repo.offersFor(1);
      expect(after.any((Offer o) => o.isAccepted), isFalse);
    });
  });

  group('CheckoutConsentSheet', () {
    testWidgets('pay button is disabled until both boxes are ticked',
        (WidgetTester tester) async {
      CheckoutConsent? popped;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async {
                popped = await showCheckoutConsentSheet(context, _offer);
              },
              child: const Text('aç'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();

      expect(find.text('Ödeme onayı'), findsOneWidget);
      expect(find.textContaining('Mehmet Kaya'), findsOneWidget);
      expect(find.text('Uzmana aktarılacak (%88)'), findsOneWidget);
      expect(find.text('Ustanomi hizmet bedeli (%12)'), findsOneWidget);
      expect(find.text('Ön Bilgilendirme Formu\'nu'), findsOneWidget);
      expect(find.text('Mesafeli Hizmet Sözleşmesi\'ni'), findsOneWidget);

      FilledButton button() => tester
          .widget<FilledButton>(find.byKey(const Key('checkout-confirm')));
      expect(button().onPressed, isNull);
      expect(find.textContaining('Sürüm 3'), findsOneWidget);
      expect(find.textContaining('Kapsam dışı işler: Boya'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('checkout-confirm')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('consent-pre-info')));
      await tester.pumpAndSettle();
      expect(button().onPressed, isNull, reason: 'one tick is not enough');

      await tester.tap(find.byKey(const Key('consent-contract')));
      await tester.pumpAndSettle();
      expect(button().onPressed, isNotNull);

      // Unticking disables it again.
      await tester.tap(find.byKey(const Key('consent-pre-info')));
      await tester.pumpAndSettle();
      expect(button().onPressed, isNull);
      expect(find.textContaining('Sürüm 3'), findsOneWidget);
      expect(find.textContaining('Kapsam dışı işler: Boya'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('checkout-confirm')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('consent-pre-info')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkout-confirm')));
      await tester.pumpAndSettle();
      expect(popped, isNotNull);
      expect(popped!.isComplete, isTrue);
      expect(find.text('Ödeme onayı'), findsNothing);
    });

    testWidgets('Vazgeç pops without a consent', (WidgetTester tester) async {
      CheckoutConsent? popped = CheckoutConsent.accepted;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async {
                popped = await showCheckoutConsentSheet(context, _offer);
              },
              child: const Text('aç'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(popped, isNull);
    });
  });

  testWidgets('OffersScreen sends the ticked consents to the API',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final _CheckoutServer server = _CheckoutServer();
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = _OffersAndCheckoutServer(server);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        offersRepositoryProvider.overrideWithValue(
            ApiOffersRepository(ApiClient(dio, store: MemorySessionStore()))),
      ],
      child:
          const MaterialApp(home: OffersScreen(leadId: 1, leadTitle: 'Pano')),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('offer-inspect')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('offer-detail-checkout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent-pre-info')));
    await tester.tap(find.byKey(const Key('consent-contract')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('checkout-confirm')));
    await tester.pumpAndSettle();

    final Map<String, Object?> body = server.bodies.single;
    expect(body['offerId'], 11);
    expect(body['offerVersion'], 3);
    expect(body['totalKurus'], 165000);
    expect(body['idempotencyKey'], 'chk_1_11_v3');
    expect((body['consents'] as Map)['preInfoAccepted'], isTrue);
    expect((body['consents'] as Map)['distanceContractAccepted'], isTrue);
    expect((body['consents'] as Map)['termsVersion'], kLegalVersion);
    expect(
        find.textContaining(
            "ödeme alındı. Ödemen iş onaylanana kadar PayTR'de bekler."),
        findsOneWidget);
  });
}

/// Serves pro_offers.php with one offer and delegates checkout to [inner].
class _OffersAndCheckoutServer implements HttpClientAdapter {
  _OffersAndCheckoutServer(this.inner);
  final _CheckoutServer inner;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    if (options.path.contains('pro_offers')) {
      final Map<String, Object?> body = <String, Object?>{
        'status': 'ok',
        'offers': <Object?>[
          <String, Object?>{
            'offerId': 11,
            'leadId': 1,
            'subMerchantId': 'sm_1',
            'proDisplayName': 'Mehmet Kaya',
            'category': 'Elektrik',
            'priceTl': 1650,
            'quote': _quote,
            'estimatedDuration': '1 İş Günü',
            'warrantyLabel': 'Ek garanti yok',
            'proposalNote': '',
            'state': 'PENDING',
          },
        ],
      };
      return Future<ResponseBody>.value(ResponseBody.fromString(
          jsonEncode(body), 200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          }));
    }
    return inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
