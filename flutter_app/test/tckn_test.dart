import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/tckn.dart';

void main() {
  test('valid synthetic numbers pass the checksum', () {
    for (final String t in <String>[
      '10000000146',
      '62601815964',
      '18301661332',
      '28609139020',
      '70308246202',
    ]) {
      expect(isValidTckn(t), isTrue, reason: t);
    }
    expect(isValidTckn('626 018 159 64'), isTrue, reason: 'spaces ignored');
  });

  test('invalid numbers are refused', () {
    expect(isValidTckn('10000000156'), isFalse, reason: '10th digit');
    expect(isValidTckn('10000000147'), isFalse, reason: '11th digit');
    expect(isValidTckn('01000000146'), isFalse, reason: 'leading zero');
    expect(isValidTckn('1000000014'), isFalse, reason: 'too short');
    expect(isValidTckn('100000001460'), isFalse, reason: 'too long');
    expect(isValidTckn('1000000014a'), isFalse, reason: 'letters');
    expect(isValidTckn('11111111111'), isFalse, reason: 'all ones');
    expect(isValidTckn(''), isFalse);
  });

  test('tcknError gives a Turkish hint per failure', () {
    expect(tcknError(''), 'T.C. Kimlik Numaranızı girin.');
    expect(tcknError('123'), 'T.C. Kimlik No 11 haneli olmalı.');
    expect(tcknError('10000000147'), 'Geçersiz T.C. Kimlik Numarası.');
    expect(tcknError('10000000146'), isNull);
  });

  test('ProApplication validates per step and serialises the payload', () {
    const ProApplication empty = ProApplication();
    expect(empty.validateIdentity().keys,
        containsAll(<String>['fullName', 'tckn']));
    expect(empty.validateProfession().keys,
        containsAll(<String>['professionTitle', 'city', 'handle']));
    expect(empty.validateDocuments().keys,
        containsAll(<String>['documentIds', 'escrowConsent']));

    const ProApplication ok = ProApplication(
      fullName: ' Mehmet Usta ',
      tckn: '626 018 159 64',
      professionTitle: 'Örn. Elektrikçi, Fotoğrafçı',
      city: 'İzmir',
      handle: '@Mehmet_Elektrik',
      documents: <KycDocument>[
        KycDocument(id: 12, category: 'ID_CARD', localPath: 'a.jpg'),
        KycDocument(id: 13, category: 'CERTIFICATE', localPath: 'b.jpg'),
      ],
      escrowConsent: true,
    );
    expect(ok.validate(), isEmpty);
    final Map<String, Object?> j = ok.toJson();
    expect(j['action'], 'become_pro');
    expect(j['fullName'], 'Mehmet Usta');
    expect(j['tckn'], '62601815964');
    expect(j['handle'], 'mehmet_elektrik');
    expect(j['documentIds'], <int>[12, 13]);
    expect(j['escrowConsent'], isTrue);

    final ProApplication certOnly = ok.copyWith(documents: <KycDocument>[
      const KycDocument(id: 13, category: 'CERTIFICATE', localPath: 'b.jpg')
    ]);
    expect(certOnly.validateDocuments()['documentIds'],
        'Kimlik belgenizi yükleyin.');
    expect(ok.copyWith(handle: 'a.b').validateProfession(), contains('handle'));
  });

  test('KycStatus labels', () {
    expect(KycStatus.label(KycStatus.pending), 'Bekliyor');
    expect(KycStatus.label(KycStatus.approved), 'Onaylı');
    expect(KycStatus.label(KycStatus.rejected), 'Reddedildi');
    expect(KycStatus.label('X'), 'Başvuru yok');
  });
}
