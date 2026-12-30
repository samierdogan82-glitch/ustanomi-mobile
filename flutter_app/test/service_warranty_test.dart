import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';
import 'package:ustanomi_flutter/features/jobs/service_support.dart';
import 'package:ustanomi_flutter/features/legal/legal_screen.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';

class _SupportApi extends Fake implements ApiClient {
  Map<String, Object?>? report;

  Object? _response() => jsonDecode(jsonEncode(<String, Object?>{
        'categories': <String, List<String>>{
          'DAMAGE': <String>['Hasar', 'Doğrulandı'],
          'INJURY': <String>['Yaralanma', 'İletildi'],
          'REWORK': <String>['Yeniden işçilik', 'Doğrulandı'],
        },
        'cases': <Object?>[
          if (report != null)
            <String, Object?>{
              'kind': report!['kind'],
              'id': 12,
              'opened_at': '2026-12-15'
            },
        ],
        'warranty': 'Ek garanti yok',
        'terms': 'İşin onaylanan koşulları',
      }));

  @override
  Future<Object?> get(String path, {Map<String, Object?>? query}) async {
    expect(query?['jobId'], 9);
    return _response();
  }

  @override
  Future<Object?> post(String path, Map<String, Object?> body) async {
    report = body;
    return _response();
  }
}

void main() {
  test('demo receipts use the current default without a platform promise',
      () async {
    final DemoJobsRepository jobs = DemoJobsRepository();
    final JobReceipt receipt =
        await jobs.receipt((await jobs.myJobs()).first.id);
    expect(receipt.warranty, kOfferWarranties.first);
    expect(receipt.warrantyTerms, kWarrantyTerms[kOfferWarranties.first]);
  });

  test('only the pro can opt in to an extra warranty', () {
    expect(kOfferWarranties.first, 'Ek garanti yok');
    expect(kOfferWarranties, hasLength(2));
    for (final String label in <String>[
      '12 Ay Ustanomi İşçilik Garantisi',
      '24 Ay Ustanomi İşçilik Garantisi'
    ]) {
      final OfferDraft bad = OfferDraft(
          leadId: 7,
          priceKurus: 10000,
          estimatedDuration: '1 gün',
          warrantyLabel: label,
          proposalNote: 'Montaj dahil');
      expect(bad.validate(), contains('warranty'));
      expect(
          Offer.fromJson(<String, Object?>{'warrantyLabel': label})
              .isAcceptable,
          isFalse);
    }
  });

  for (final String label in kOfferWarranties) {
    for (final LegalDoc doc in kCheckoutDocs) {
      testWidgets('${doc.slug} renders the offer terms for $label',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final Offer offer = Offer.fromJson(<String, Object?>{
          'warrantyLabel': label,
          'priceTl': 2500,
          'leadTitle': 'Seramik kaplama',
          'proDisplayName': 'Test Usta',
          'estimatedDuration': '1 gün',
        });
        await tester.pumpWidget(
            MaterialApp(home: LegalScreen(slug: doc.slug, offer: offer)));
        expect(find.text('$label. ${kWarrantyTerms[label]}'), findsOneWidget);
        expect(find.textContaining(kPhGaranti), findsNothing);
        expect(find.textContaining('Test Usta'), findsWidgets);
      });
    }
  }

  testWidgets('support shows the saved terms and confirms before reporting',
      (WidgetTester tester) async {
    final _SupportApi api = _SupportApi();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ServiceSupport(jobId: 9, api: api))));
    await tester.pumpAndSettle();
    expect(find.textContaining('İşin onaylanan koşulları'), findsOneWidget);
    expect(find.text('Yaralanma bildir'), findsOneWidget);
    expect(find.text('Yeniden işçilik bildir'), findsOneWidget);
    await tester.tap(find.text('Hasar bildir'));
    await tester.pumpAndSettle();
    expect(api.report, isNull);
    await tester.tap(find.text('Bildir'));
    await tester.pumpAndSettle();
    expect(api.report,
        <String, Object?>{'jobId': 9, 'kind': 'DAMAGE', 'previousId': 0});
    expect(find.text('Hasar · Başvuru açık'), findsOneWidget);
    expect(find.text('#12 · Hasar'), findsOneWidget);
  });
}
