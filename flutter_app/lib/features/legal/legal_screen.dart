import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import 'legal_texts.dart';

/// Renders one legal document from [kLegalDocs] (`/legal/:slug`).
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.slug});
  final String slug;

  @override
  Widget build(BuildContext context) {
    final LegalDoc? doc = LegalDoc.bySlug(slug);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => backOrHome(context)),
        title: Text(doc?.title ?? 'Belge'),
        backgroundColor: UstanomiTokens.bgPrimary,
      ),
      body: doc == null
          ? const Center(
              child: Text('Belge bulunamadı.',
                  style: TextStyle(color: UstanomiTokens.textMuted)))
          : SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: <Widget>[
                  Text(doc.intro,
                      style: const TextStyle(
                          color: UstanomiTokens.textMuted, height: 1.5)),
                  for (final LegalSection s in doc.sections) ...<Widget>[
                    const SizedBox(height: 20),
                    Text(s.heading,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    for (final String p in s.body.split('\n\n'))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(p, style: const TextStyle(height: 1.5)),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
