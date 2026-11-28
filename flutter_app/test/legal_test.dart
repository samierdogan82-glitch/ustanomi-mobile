import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/legal/legal_screen.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';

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

  test('published legal/*.html pages are generated from these texts', () {
    // Regenerate with: dart run tool/legal/gen_legal_html.dart
    for (final LegalDoc d in kLegalDocs) {
      final File f = File('../legal/${d.slug}.html');
      expect(f.existsSync(), isTrue, reason: '${f.path} missing');
      final String html = f.readAsStringSync();
      expect(html, contains('<h1>${d.title}</h1>'));
      for (final LegalSection s in d.sections) {
        expect(html, contains('<h2>${s.heading}</h2>'),
            reason: '${d.slug}: regenerate the HTML');
      }
    }
    expect(File('../legal/legal.css').existsSync(), isTrue);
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
