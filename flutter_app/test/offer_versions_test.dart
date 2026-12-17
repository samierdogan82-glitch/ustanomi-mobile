import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';
import 'package:ustanomi_flutter/features/requests/quote_panel.dart';

OfferDraft draft(int extra) => OfferDraft(
      leadId: 8,
      priceKurus: 250000 + extra,
      travelKurus: 15000,
      materialKurus: extra,
      estimatedDuration: '1 İş Günü',
      warrantyLabel: 'Ek garanti yok',
      proposalNote: 'Raf montajı',
    );

void main() {
  test('money input uses exact cents and rejects rounding and negative prices',
      () {
    expect(parseOfferMoney('1500,01'), 150001);
    expect(parseOfferMoney('0.09'), 9);
    for (final s in ['1.009', '-2', '10000000,01', '3e5', '', '1.000,00']) {
      expect(parseOfferMoney(s), isNull);
    }
    expect(draft(50000).pricing, <String, Object?>{
      'totalKurus': 300000,
      'laborKurus': 235000,
      'materialKurus': 50000,
      'travelKurus': 15000,
      'taxKurus': 0,
      'validHours': 24,
      'exclusions': 'Yok',
      'kind': 'FINAL',
    });
  });

  test('legacy, estimated, expired, malformed and closed offers cannot be paid',
      () {
    final base = <String, Object?>{
      'priceTl': 1,
      'warrantyLabel': 'Ek garanti yok'
    };
    final quote = <String, Object?>{
      ...draft(0).pricing,
      'version': 1,
      'status': 'CURRENT',
      'validUntil': 4102444800
    };
    Offer parse(Map<String, Object?> changes) =>
        Offer.fromJson({...base, 'quote': quote, ...changes});
    expect(parse({}).priceKurus, 250000);
    expect(parse({}).isAcceptable, isTrue);
    for (final changes in <Map<String, Object?>>[
      {'quote': null},
      {
        'quote': {...quote, 'kind': 'ESTIMATE'}
      },
      {
        'quote': {...quote, 'validUntil': 1}
      },
      {
        'quote': {...quote, 'version': '1'}
      },
      {
        'quote': {...quote, 'totalKurus': 250001}
      },
      {'leadState': 'CANCELLED'},
      {
        'proposal': {'status': 'PROPOSED'}
      },
      {'offerVersion': 2},
      {'totalKurus': 250001},
    ]) {
      expect(parse(changes).isAcceptable, isFalse, reason: changes.toString());
    }
  });

  test(
      'decline preserves v1, approval activates v3 and invalidates stale checkouts',
      () async {
    final repo = DemoOffersRepository();
    final initial = await repo.submit(draft(0));
    await repo.propose(initial, draft(50000));
    final pending = (await repo.myOffers()).single;
    expect(pending.isAcceptable, isFalse);
    await expectLater(repo.accept(initial), throwsA(isA<ApiException>()));
    await repo.decide(pending, approve: false);
    final original = (await repo.myOffers()).single;
    expect(original.isAcceptable, isTrue);
    expect(original.priceKurus, 250000);
    expect(original.nextVersion, 3);
    await repo.propose(original, draft(50000));
    await expectLater(
        repo.decide(pending, approve: true), throwsA(isA<ApiException>()));
    await repo.decide((await repo.myOffers()).single, approve: true);
    final latest = (await repo.myOffers()).single;
    expect(latest.versions.map((q) => q.status),
        ['REPLACED', 'DECLINED', 'CURRENT']);
    expect(latest.quote!.version, 3);
    await expectLater(repo.accept(initial), throwsA(isA<ApiException>()));
    expect((await repo.accept(latest)).totalKurus, 300000);
  });

  testWidgets('customer sees the difference and can approve without paying',
      (tester) async {
    final repo = DemoOffersRepository();
    final pending = (await tester.runAsync(() async {
      final initial = await repo.submit(draft(0));
      await repo.propose(initial, draft(50000));
      return (await repo.myOffers()).single;
    }))!;
    await tester.pumpWidget(ProviderScope(
        overrides: [offersRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: QuotePanel(offer: pending, customer: true))))));
    expect(find.textContaining('Fark +500,00'), findsOneWidget);
    expect(find.textContaining('2.500,00'), findsOneWidget);
    expect(find.textContaining('3.000,00'), findsOneWidget);
    expect(find.text('Değişikliği reddet'), findsOneWidget);
    await tester.ensureVisible(find.text('Yeni fiyatı onayla'));
    await tester.tap(find.text('Yeni fiyatı onayla'));
    await tester.pumpAndSettle();
    final updated = (await tester.runAsync(repo.myOffers))!.single;
    expect(updated.priceKurus, 300000);
    expect(updated.isPending, isTrue);
  });
}
