import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/social/business_card.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';

const Map<String, Object?> _json = <String, Object?>{
  'legalName': 'Örnek Endüstriyel Mutfak San. Tic. Ltd. Şti.',
  'brandMark': 'örnek | MARKA',
  'categories': <Object?>[
    <String, Object?>{
      'code': 'TEA_BOILER',
      'label': 'Çay Kazanı & Semaver',
      'requestCategory': 'Çay Kazanı & Semaver'
    },
    <String, Object?>{
      'code': 'WATER_TREATMENT',
      'label': 'Su Arıtma',
      'requestCategory': 'Su Arıtma'
    },
  ],
  'serviceArea': 'Türkiye geneli',
  'websiteUrl': 'https://www.example.com',
  'verified': true,
  'externalServiceLinked': false,
};

Future<void> _host(WidgetTester tester, Widget child, double width) async {
  tester.view.physicalSize = Size(width * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: ListView(children: <Widget>[child]))));
  await tester.pumpAndSettle();
}

void main() {
  test('parses the server view; profile without business is null', () {
    final ProProfile withB = ProProfile.fromJson(
        <String, Object?>{'userId': 3, 'business': _json}, const []);
    expect(withB.business!.categories.map((BusinessCategory c) => c.code),
        <String>['TEA_BOILER', 'WATER_TREATMENT']);
    expect(withB.business!.externalServiceLinked, isFalse);
    expect(withB.copyWith(isFollowing: true).business, isNotNull);
    expect(
        ProProfile.fromJson(<String, Object?>{'userId': 3}, const []).business,
        isNull);
  });

  testWidgets('unapproved brand mark: card leads with the legal name only',
      (WidgetTester tester) async {
    final BusinessProfile b = BusinessProfile.fromJson(
        <String, Object?>{..._json, 'brandMark': null});
    expect(b.brandMark, isNull);
    expect(b.displayName, b.legalName);
    await _host(tester, BusinessCard(business: b, onRequest: (_) {}), 390);
    expect(find.text(b.legalName), findsOneWidget);
    expect(find.textContaining('MARKA'), findsNothing);
  });

  test('non-https website is dropped', () {
    final BusinessProfile b = BusinessProfile.fromJson(
        <String, Object?>{..._json, 'websiteUrl': 'javascript:alert(1)'});
    expect(b.websiteUrl, isNull);
  });

  testWidgets('card: says the request stays in Ustanomi, picks a category',
      (WidgetTester tester) async {
    final List<BusinessCategory> asked = <BusinessCategory>[];
    await _host(
        tester,
        BusinessCard(
            business: BusinessProfile.fromJson(_json), onRequest: asked.add),
        390);
    expect(find.text('Doğrulanmış işletme'), findsOneWidget);
    expect(find.textContaining('otomatik aktarılmaz'), findsOneWidget);
    expect(find.textContaining('fiyat ve stok'), findsOneWidget);
    expect(find.textContaining('₺'), findsNothing);
    await tester.tap(find.text('Servis talebi oluştur'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Su Arıtma').last);
    await tester.pumpAndSettle();
    expect(asked.single.requestCategory, 'Su Arıtma');
  });

  testWidgets('own profile: no request button', (WidgetTester tester) async {
    await _host(
        tester,
        BusinessCard(
            business: BusinessProfile.fromJson(_json),
            canRequest: false,
            onRequest: (_) {}),
        390);
    expect(find.text('Servis talebi oluştur'), findsNothing);
  });

  for (final double w in <double>[320, 390, 430]) {
    testWidgets('card fits at ${w.toInt()} px', (WidgetTester tester) async {
      await _host(
          tester,
          BusinessCard(
              business: BusinessProfile.fromJson(<String, Object?>{
                ..._json,
                'legalName':
                    'Çok Uzun Bir Endüstriyel Mutfak Sanayi Ticaret Limited '
                        'Şirketi Unvanı Örneği',
              }),
              onRequest: (_) {}),
          w);
      expect(find.text('Servis talebi oluştur'), findsOneWidget);
    });
  }
}
