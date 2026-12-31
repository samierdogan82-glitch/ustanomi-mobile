import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/ustanomi_domain.dart';
import '../requests/offer_models.dart';
import 'document_library.dart';
import 'legal_texts.dart';

/// Renders one legal document from [kLegalDocs] (`/legal/:slug`).
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.slug, this.offer});
  final Offer? offer;

  String _fill(String body) {
    final Offer? o = offer;
    if (o == null) return body;
    final EscrowSplitResult split =
        UstanomiDomain.calculateEscrowSplitKurus(o.priceKurus);
    final Map<String, String> values = <String, String>{
      kPhGaranti: '${o.warrantyLabel}. ${warrantyDetails(o.warrantyLabel)}',
      kPhUsta: o.proDisplayName,
      kPhTutar: UstanomiDomain.formatMoneyFromKurus(split.totalKurus),
      kPhUstaPayi: UstanomiDomain.formatMoneyFromKurus(split.proPayoutKurus),
      kPhPlatformPayi:
          UstanomiDomain.formatMoneyFromKurus(split.platformFeeKurus),
      kPhSure: o.estimatedDuration,
      if (o.leadTitle != null) kPhHizmet: o.leadTitle!,
    };
    return body.replaceAllMapped(
        RegExp(r'\[[^\]]+\]'), (Match m) => values[m[0]] ?? m[0]!);
  }

  final String slug;

  @override
  Widget build(BuildContext context) {
    if (slug == librarySlug || slug == exampleSlug) {
      return DocumentLibrary(example: slug == exampleSlug);
    }
    final LegalDoc? doc = LegalDoc.bySlug(slug);
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        actions: [
          IconButton(
              tooltip: 'Sözleşmeler ve gizlilik',
              icon: const Icon(Icons.folder_open_outlined),
              onPressed: () => context.push('/legal/$librarySlug'))
        ],
        title: Text(doc?.title ?? 'Belge'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: doc == null
          ? Center(
              child: Text('Belge bulunamadı.',
                  style: TextStyle(color: context.colors.textMuted)))
          : SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: <Widget>[
                  Text(_fill(doc.intro),
                      style: TextStyle(
                          color: context.colors.textMuted, height: 1.5)),
                  for (final LegalSection s in doc.sections) ...<Widget>[
                    const SizedBox(height: 20),
                    Text(s.heading,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    for (final String p in _fill(s.body).split('\n\n'))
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
