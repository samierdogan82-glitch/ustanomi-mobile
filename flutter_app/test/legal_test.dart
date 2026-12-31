import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/legal/legal_screen.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';

import '../tool/legal/gen_legal_html.dart' as generator;

void main() {
  test('every document has a slug, title and sections', () {
    final Set<String> slugs = <String>{};
    for (final LegalDoc d in kLegalDocs) {
      expect(slugs.add(d.slug), isTrue, reason: 'duplicate slug ${d.slug}');
      expect(d.title, isNotEmpty);
      expect(d.sections, isNotEmpty);
      expect(LegalDoc.bySlug(d.slug), same(d));
    }
    expect(LegalDoc.bySlug('yok'), isNull);
    expect(kKvkkNotice.sections.last.heading, contains('m.11'));
  });

  test('KVKK notice explains application routes and response time', () {
    final String rights = kKvkkNotice.sections.last.body;
    for (final String phrase in <String>[
      'yalnızca otomatik sistemlerle',
      'itiraz',
      'Veri Sorumlusuna Başvuru Usul ve Esasları Hakkında Tebliğ',
      'yazılı olarak $kLegalAddress',
      'kayıtlı elektronik posta (KEP)',
      'güvenli elektronik imza',
      'mobil imza',
      kLegalEmail,
      'daha önce bildirdiğiniz',
      'sistemimizde kayıtlı e-posta',
      'en geç 30 gün içinde ücretsiz',
    ]) {
      expect(rights, contains(phrase));
    }
  });

  test('the public profile notice describes visibility and removal', () {
    final String profile = kPrivacyPolicy.sections
        .singleWhere(
            (LegalSection s) => s.heading == 'Açık usta profilleri (/pro)')
        .body;
    for (final String phrase in <String>[
      'tam kullanıcı adıyla',
      'görünen ad',
      'pilotta kullanıcı adı',
      'meslek başlığı',
      'il ve ilçe',
      'çalışma saatleri',
      'onay rozeti',
      'ortalama yanıt süresi',
      'vitrin fiyat listesi',
      'Telefon numarası, tam adres, IBAN, kimlik ve belge bilgileri gösterilmez',
      'arama motorlarına kapalıdır',
      'silindiğinde veya askıya alındığında profil yayından kalkar',
    ]) {
      expect(profile, contains(phrase));
    }
  });

  test('retention distinguishes tax records from commercial records', () {
    final String deletion = kAccountDeletion.sections.last.body;
    for (final String body in <String>[
      deletion,
      kPrivacyPolicy.sections
          .singleWhere((LegalSection s) => s.heading == 'Saklama süresi')
          .body,
    ]) {
      expect(body, contains('Vergi Usul Kanunu (VUK)'));
      expect(body, contains('5 yıl'));
      expect(body, contains('Türk Ticaret Kanunu (TTK)'));
      expect(body, contains('VUK ve TTK gereği 10 yıl'));
      expect(body, contains('en fazla 2 yıl'));
    }
    expect(deletion, contains('aktif hesabınızdan ayrılarak'));
    expect(deletion, isNot(contains('kimliğinizle ilişkilendirilmeden')));
  });

  test('published legal/*.html pages are generated from these texts', () {
    // Regenerate with: dart run tool/legal/gen_legal_html.dart
    for (final LegalDoc d in kLegalDocs) {
      final File f = File('../legal/${d.slug}.html');
      expect(f.existsSync(), isTrue, reason: '${f.path} missing');
      final String html = f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(html, generator.page(d), reason: 'Regenerate ${d.slug}.html');
      expect(html, contains('<h1>${d.title}</h1>'));
      expect(html, contains('<footer>Metin sürümü $kLegalVersion</footer>'));
      expect(html.toLowerCase(), isNot(contains('escrow')), reason: d.slug);
      if (<String>['kvkk', 'gizlilik', 'hesap-silme', 'kullanim-kosullari']
          .contains(d.slug)) {
        expect(html, contains('PayTR'), reason: d.slug);
      }
      for (final LegalSection s in d.sections) {
        expect(html, contains('<h2>${s.heading}</h2>'),
            reason: '${d.slug}: regenerate the HTML');
      }
    }
    expect(File('../legal/legal.css').existsSync(), isTrue);
  });

  test('checkout documents exist with the slugs checkout.php expects', () {
    expect(kCheckoutDocs.map((LegalDoc d) => d.slug),
        <String>['on-bilgilendirme', 'mesafeli-sozlesme']);
    expect(LegalDoc.bySlug('on-bilgilendirme'), same(kPreInfoForm));
    expect(LegalDoc.bySlug('mesafeli-sozlesme'), same(kDistanceContract));
    expect(kLegalDocs, containsAll(kCheckoutDocs));
    for (final LegalDoc d in kCheckoutDocs) {
      final String all =
          d.intro + d.sections.map((LegalSection s) => s.body).join();
      expect(all, contains('Mesafeli Sözleşmeler Yönetmeliği m.15'));
      expect(all, isNot(contains('m.15/1')));
      expect(all, contains("Ödeme, iş onaylanana kadar PayTR'de bekler."));
      expect(all, isNot(contains('15/1-(ğ)')));
      expect(all, contains('Usta gelmedi'));
      // Placeholder-aware: the offer's values are filled in on the sheet.
      expect(all, contains(kPhTutar));
      expect(all, contains(kPhUsta));
      expect(all, contains('%88'));
      expect(all, contains('%12'));
      expect(all, contains('Tüketici Hakem Heyet'));
    }
    expect(kPreInfoForm.sections.map((LegalSection s) => s.heading),
        containsAll(<String>['Fiyat ve ödeme', 'Cayma ve iptal']));
    expect(kDistanceContract.sections.map((LegalSection s) => s.heading),
        containsAll(<String>['Cayma hakkı ve iptal', 'Uyuşmazlık çözümü']));
  });

  testWidgets('LegalScreen renders the checkout documents',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        const MaterialApp(home: LegalScreen(slug: 'on-bilgilendirme')));
    expect(find.text('Ön Bilgilendirme Formu'), findsOneWidget);
    expect(find.text('Fiyat ve ödeme'), findsOneWidget);
    await tester.pumpWidget(
        const MaterialApp(home: LegalScreen(slug: 'mesafeli-sozlesme')));
    expect(find.text('Mesafeli Hizmet Sözleşmesi'), findsOneWidget);
  });

  testWidgets('LegalScreen renders a document and handles unknown slugs',
      (WidgetTester tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: LegalScreen(slug: 'kullanim-kosullari')));
    expect(find.text('Kullanım Koşulları'), findsOneWidget);
    expect(find.text('Platformun rolü'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: LegalScreen(slug: 'x')));
    expect(find.text('Belge bulunamadı.'), findsOneWidget);
  });
}
