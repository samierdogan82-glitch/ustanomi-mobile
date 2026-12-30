import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/request_form_screen.dart';

import 'schedule_form_helper.dart';

void main() {
  group('LeadDraft.validate', () {
    LeadDraft d(
            {String t = 'Banyo bataryası',
            String det = 'Mutfak ve banyo, iki adet.',
            String c = 'Tesisat'}) =>
        LeadDraft(
            serviceTitle: t,
            category: c,
            city: 'İstanbul',
            district: 'Kadıköy',
            slotStart: visitEpoch('02.01.2099', '14:00'),
            slotEnd: visitEpoch('02.01.2099', '15:00'),
            privateAddress: 'Örnek Sokak No 15',
            details: det,
            urgency: 'Esnek');

    test('valid draft has no errors', () => expect(d().validate(), isEmpty));
    test('mirrors backend minimums', () {
      final Map<String, String> e = d(t: 'abc', det: 'kısa', c: '').validate();
      expect(e.keys, containsAll(<String>['title', 'details', 'category']));
    });
    test('toJson publishes immediately and trims', () {
      final Map<String, Object?> j = d(t: '  Boya  ').toJson();
      expect(j['serviceTitle'], 'Boya');
      expect(j['publishImmediately'], isTrue);
    });
  });

  test('Lead.fromJson reads leads.php shape', () {
    final Lead l = Lead.fromJson(<String, Object?>{
      'leadId': 12,
      'serviceTitle': 'Kombi bakımı',
      'category': 'Klima & Kombi',
      'city': 'Ankara',
      'state': 'OPEN_FOR_OFFERS',
    });
    expect(l.leadId, 12);
    expect(l.stateLabel, 'Teklif bekleniyor');
  });

  test('LeadsController.create puts new lead first', () async {
    final ProviderContainer c = ProviderContainer(overrides: [
      leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    ]);
    addTearDown(c.dispose);
    final List<Lead> before = await c.read(leadsProvider.future);
    await c.read(leadsProvider.notifier).create(const LeadDraft(
          serviceTitle: 'Kombi bakımı',
          category: 'Klima & Kombi',
          city: 'Ankara',
          details: 'Yıllık bakım ve petek temizliği.',
          urgency: 'Esnek',
        ));
    final List<Lead> after = c.read(leadsProvider).value!;
    expect(after.length, before.length + 1);
    expect(after.first.serviceTitle, 'Kombi bakımı');
  });

  testWidgets('form blocks invalid submit, then creates lead',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    Lead? created;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository())
      ],
      child: MaterialApp(
        home: RequestFormScreen(
            initialTitle: 'Banyo', onCreated: (Lead l) => created = l),
      ),
    ));

    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request-review-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Bir kategori seçin.'), findsOneWidget);
    expect(created, isNull);

    await tester.tap(find.byKey(const Key('general-service-tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tesisat'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sheet-service-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('general-details-tile')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Ayrıntılar'),
        'Batarya değişimi, 2 adet, hafta sonu uygun.');
    await tester.tap(find.byKey(const Key('sheet-details-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('general-area-tile')));
    await tester.pumpAndSettle();
    await fillSchedule(tester, 'Meram');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('request-review-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Talebini kontrol et'), findsOneWidget);
    await tester.tap(find.byKey(const Key('request-review-submit')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(created?.district, 'Meram');
    expect(created?.budgetKurus, 250050);
    expect(created?.summary, contains('14:30–15:30'));
    expect(created?.category, 'Tesisat');
    expect(created?.serviceTitle, 'Banyo');
  });

  test('markOfferAccepted updates the lead state immediately', () async {
    final ProviderContainer c = ProviderContainer(overrides: [
      leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    ]);
    addTearDown(c.dispose);
    final List<Lead> before = await c.read(leadsProvider.future);
    await c.read(leadsProvider.notifier).markOfferAccepted(before.first.leadId);
    final Lead after = c.read(leadsProvider).value!.first;
    expect(after.state, 'OFFER_ACCEPTED');
    expect(after.stateLabel, 'Uzman atandı');
  });

  test('every urgency has a short label', () {
    for (final String u in kLeadUrgencies) {
      expect(kUrgencyShortLabels[u], isNotNull, reason: u);
      expect(kUrgencyShortLabels[u]!.length, lessThanOrEqualTo(10));
    }
  });

  test('LeadDraft enforces 30-day maximum slot duration', () {
    final int start =
        (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 7200;
    LeadDraft makeDraft(int durationSeconds) => LeadDraft(
          serviceTitle: 'Klima bakımı',
          category: 'Klima & İklimlendirme',
          city: 'Konya',
          district: 'Selçuklu',
          serviceLocation: 'WORKSHOP',
          visitKind: 'SURVEY',
          slotStart: start,
          slotEnd: start + durationSeconds,
          details: 'Çok günlü keşif randevusu denemesi.',
          urgency: kLeadUrgencies.first,
        );
    expect(makeDraft(30 * 86400).validate(), isEmpty);
    expect(makeDraft(30 * 86400 + 60).validate().keys, contains('slot'));
  });
}
