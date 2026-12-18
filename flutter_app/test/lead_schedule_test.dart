import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/areas.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';

void main() {
  test('city and district choices match the API', () {
    final Object? areas =
        jsonDecode(File('../includes/lead-areas.json').readAsStringSync());
    expect(areas, <String, List<String>>{
      for (final String c in kTurkeyCities) c: districtsOf(c)
    });
  });
  test('budget in kuruş, no rounding or silent omission', () {
    expect(parseBudget(''), isNull);
    expect(parseBudget('123,45'), 12345);
    expect(parseBudget('1.5'), 150);
    expect(parseBudget('12,001'), -1);
    expect(parseBudget('-30'), -1);
  });
  test('Turkish times are independent of device time zone', () {
    expect(visitEpoch('31.02.2099', '11:30'), isNull);
    expect(visitEpoch('01.02.2099', '24:10'), isNull);
    expect(visitEpoch('01.02.2099', '11:30'),
        DateTime.utc(2099, 2, 1, 8, 30).millisecondsSinceEpoch ~/ 1000);
  });
  test('draft sends private address, public model and copies never display it',
      () {
    final LeadDraft draft = LeadDraft(
        serviceTitle: 'Özel ölçü mutfak',
        category: 'Özel Mobilya & İç Mimari',
        city: 'Konya',
        district: 'Selçuklu',
        details: 'Mutfak için ölçü alınacak',
        urgency: 'Esnek',
        slotStart: visitEpoch('11.04.2099', '14:00'),
        slotEnd: visitEpoch('11.04.2099', '15:00'),
        privateAddress: 'Saklı sokak 12');
    expect(draft.validate(), isEmpty);
    expect(draft.toJson(), isNot(contains('budgetKurus')));
    expect(draft.toJson()['privateAddress'], 'Saklı sokak 12');
    final Lead lead =
        Lead.fromJson(draft.toJson()).copyWith(state: 'OPEN_FOR_OFFERS');
    expect(lead.summary, contains('Selçuklu / Konya'));
    expect(lead.summary, contains('14:00–15:00'));
    expect(lead.summary, isNot(contains('Saklı')));
  });
  test('job address retained at start, cleared upon refund', () {
    final EscrowJob job = EscrowJob.fromJson(<String, Object?>{
      'escrow_status': 'FUNDS_HELD_IN_POOL',
      'private_address': 'Örnek sokak 40',
      'visit': <String, Object?>{
        'at': '2026-12-20T08:00:00Z',
        'end_at': '2026-12-20T10:00:00Z'
      },
    });
    expect(job.visit.endAt!.difference(job.visit.at!).inMinutes, 120);
    expect(job.withStatus('WORK_IN_PROGRESS').privateAddress, 'Örnek sokak 40');
    expect(job.withStatus('REFUNDED').privateAddress, isNull);
  });
}
