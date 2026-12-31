import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/areas.dart';
import 'package:ustanomi_flutter/core/professions.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/profile/service_fields.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/lead_schedule_fields.dart';

// K3 d2f2fc8 + D-1812: old labels remain readable but are not duplicate options.
void main() {
  test(
      'Konya and the pilot services have priority without shrinking the catalogue',
      () {
    expect(kTurkeyCities.first, 'Konya');
    expect(kTurkeyCities.toSet(), hasLength(81));
    final districts = prioritizedDistricts('Konya');
    expect(districts.take(3), ['Selçuklu', 'Meram', 'Karatay']);
    expect(districts.toSet(), districtsOf('Konya').toSet());
    expect(kPopularServices.map((s) => s.$1).toSet(), {
      'Özel Mobilya & İç Mimari',
      'Tadilat & Dekorasyon',
      'Klima & İklimlendirme',
      'Oto Detailing & Kaplama',
    });
    expect(clusterOfProfession('Oto Detailing & Kaplama'), 'AUTO_LOGISTICS');
    expect(kLeadCategories,
        containsAll([...kPilotProfessions, 'Elektrik', 'Özel Ders']));
    expect(kLeadCategories, isNot(contains('Klima & Kombi')));
    expect(clusterOfProfession('Klima & Kombi'), 'HOME_TECH');
  });

  testWidgets(
      'a pro can add two districts and remove one without losing the other',
      (tester) async {
    var selected = <String>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, update) => ServiceDistrictField(
                    city: 'Konya',
                    selected: selected,
                    onChanged: (next) => update(() => selected = next))))));
    for (final d in ['Meram', 'Karatay']) {
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(d).last);
      await tester.pumpAndSettle();
    }
    expect(selected, ['Meram', 'Karatay']);
    final payload = ProfileUpdate(
            fullName: 'Test Usta', city: 'Konya', serviceDistricts: selected)
        .toJson();
    expect(payload['serviceDistricts'], selected);
    tester.widget<InputChip>(find.byType(InputChip).first).onDeleted!();
    await tester.pumpAndSettle();
    expect(selected, ['Karatay']);
  });

  testWidgets(
      'switching to workshop clears the customer address and permits a survey',
      (tester) async {
    final fields = ScheduleInputs();
    addTearDown(fields.dispose);
    fields.address.text = 'Özel müşteri adresi';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LeadScheduleFields(
                    fields: fields,
                    city: 'Konya',
                    errors: const {},
                    direct: false)))));
    await tester.tap(find.text('Keşif'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('service-location')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usta atölyesi').last);
    await tester.pumpAndSettle();
    expect(fields.serviceLocation, 'WORKSHOP');
    expect(fields.visitKind, 'SURVEY');
    expect(fields.address.text, isEmpty);
    expect(find.text('Özel adres'), findsNothing);
  });

  test('multi-day workshop survey round trips without a private address', () {
    final draft = LeadDraft(
        serviceTitle: 'PPF kaplama',
        category: 'Oto Detailing & Kaplama',
        city: 'Konya',
        district: 'Meram',
        details: 'Araç yüzeyine film uygulanacak.',
        urgency: 'Esnek',
        visitKind: 'SURVEY',
        serviceLocation: 'WORKSHOP',
        slotStart: visitEpoch('11.04.2099', '10:00'),
        slotEnd: visitEpoch('13.04.2099', '16:00'));
    expect(draft.validate(), isEmpty);
    final payload = draft.toJson();
    expect(payload.containsKey('privateAddress'), isFalse);
    final lead = Lead.fromJson(payload).copyWith(state: 'OPEN_FOR_OFFERS');
    for (final part in [
      'Meram / Konya',
      'Keşif',
      'Usta atölyesi',
      '11.04.2099',
      '13.04.2099'
    ]) {
      expect(lead.summary, contains(part));
    }
  });

  test(
      'job copies retain location and purpose but remove the address on refund',
      () {
    final job = EscrowJob.fromJson(<String, Object?>{
      'escrow_status': 'FUNDS_HELD_IN_POOL',
      'private_address': 'Örnek atölye 4',
      'service_location': 'WORKSHOP',
      'visit_kind': 'SURVEY',
    }).withStatus('REFUNDED');
    expect(job.privateAddress, isNull);
    expect(job.serviceLocation, 'WORKSHOP');
    expect(job.visitKind, 'SURVEY');
  });
}
