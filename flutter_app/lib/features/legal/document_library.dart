import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import 'legal_texts.dart';

const librarySlug = 'belgeler';
const exampleSlug = 'ornek-on-bilgilendirme';

Future<void> showDocumentNote(
        BuildContext context, String heading, String body) =>
    showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
              scrollable: true,
              title: Text(heading),
              content: SelectableText(body),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Kapat'))
              ],
            ));

void showDocumentSupport(BuildContext context) {
  showDocumentNote(
      context,
      'Destek al',
      'Kişisel verilerinle ilgili başvuru yolları KVKK aydınlatmasında yer alır. '
          'Ödeme bilgilerini, şifreni veya kimlik belgeni mesajla paylaşma. '
          'Bu ekrandan destek talebi gönderilmez.');
}

class DocumentLibrary extends StatelessWidget {
  const DocumentLibrary({super.key, required this.example});
  final bool example;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? Colors.white70 : const Color(0xff6c635a);
    final accent = dark ? const Color(0xffffbe61) : const Color(0xff994500);
    final line = dark ? Colors.white24 : const Color(0xffe8dcd0);
    void open(String slug) => context.push('/legal/$slug');
    void back() {
      if (example && !Navigator.canPop(context)) {
        context.go('/legal/$librarySlug');
      } else {
        goBackOrHome(context);
      }
    }

    Widget row(IconData icon, String title,
            {String? detail, VoidCallback? tap}) =>
        Semantics(
            button: tap != null,
            child: InkWell(
              onTap: tap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: example ? 82 : 76),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(children: [
                    Icon(icon, size: 21, color: example ? muted : accent),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 16)),
                          if (detail != null) ...[
                            const SizedBox(height: 3),
                            Text(detail,
                                style: TextStyle(color: muted, fontSize: 14)),
                          ],
                        ])),
                    if (tap != null)
                      Icon(Icons.chevron_right, color: muted, size: 19),
                  ]),
                ),
              ),
            ));

    final terms = kTerms.sections.where((s) =>
        s.heading == 'İçerik kuralları' || s.heading == 'Yasaklı davranışlar');
    final items = example
        ? [
            row(Icons.person_outline, 'Hizmet sağlayıcı',
                detail: 'Yılmaz Ahşap'),
            row(Icons.build_outlined, 'Hizmet', detail: 'Dolap montajı'),
            row(Icons.credit_card, 'Ödenecek toplam', detail: '2.500 TL'),
            row(Icons.schedule, 'Hizmet zamanı', detail: 'Yarın 10.00'),
            row(Icons.chat_bubble_outline, 'İptal ve itiraz',
                tap: () =>
                    showDocumentNote(context, 'İptal ve itiraz', kVisitTerms)),
          ]
        : [
            row(Icons.description_outlined, 'Üyelik sözleşmesi',
                tap: () => open(kTerms.slug)),
            row(Icons.description_outlined, 'Ön bilgilendirme formu',
                tap: () => open(exampleSlug)),
            row(Icons.description_outlined, 'Mesafeli hizmet sözleşmesi',
                tap: () => open(kDistanceContract.slug)),
            row(Icons.lock_outline, 'KVKK aydınlatması',
                tap: () => open(kKvkkNotice.slug)),
            row(Icons.description_outlined, 'Topluluk kuralları', tap: () {
              if (terms.isEmpty) return open(kTerms.slug);
              showDocumentNote(context, 'Topluluk kuralları',
                  terms.map((s) => s.body).join('\n\n'));
            }),
            row(Icons.person_outline, 'Hesap silme',
                tap: () => open(kAccountDeletion.slug)),
          ];
    return Scaffold(
      backgroundColor: dark ? null : const Color(0xfffcf9f5),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
              child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
            child: Row(children: [
              IconButton(
                  tooltip: 'Geri',
                  onPressed: back,
                  icon: const Icon(Icons.arrow_back_ios_new, size: 20)),
              Expanded(
                  child: Semantics(
                      header: true,
                      child: Text(
                          example
                              ? 'Belgeyi incele'
                              : 'Sözleşmeler ve gizlilik',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 21)))),
              IconButton(
                  tooltip: 'Belge bilgisi',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (dialog) => AlertDialog(
                              scrollable: true,
                              title: const Text('Belge bilgisi'),
                              content: const Text(
                                  'Bu dizin örnektir. İşlemine ait belgeleri ödeme öncesinde incele. Bu sayfayı açmak onay vermez. Metin sürümü $kLegalVersion.'),
                              actions: [
                                TextButton(
                                    onPressed: () {
                                      Navigator.pop(dialog);
                                      open(example
                                          ? kPreInfoForm.slug
                                          : kPrivacyPolicy.slug);
                                    },
                                    child: Text(example
                                        ? 'Form şablonunu aç'
                                        : 'Gizlilik politikası')),
                                TextButton(
                                    onPressed: () => Navigator.pop(dialog),
                                    child: const Text('Kapat')),
                              ]))),
            ]),
          )),
          SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.list(children: [
                if (example)
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                              color: accent.withValues(alpha: .09),
                              borderRadius: BorderRadius.circular(18)),
                          child: Text('TEMSİLİ BELGE',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: accent)))),
                Text(example ? 'Örnek ön bilgilendirme' : 'Örnek belge dizini',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 20),
                Material(
                  color: example
                      ? Colors.transparent
                      : (dark
                          ? Theme.of(context).colorScheme.surface
                          : Colors.white),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side:
                          example ? BorderSide.none : BorderSide(color: line)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Divider(
                            height: 1, indent: 12, endIndent: 12, color: line),
                      items[i],
                    ],
                  ]),
                ),
              ])),
          SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xfffaa925),
                            foregroundColor: const Color(0xff211b15),
                            minimumSize: const Size(double.infinity, 50)),
                        onPressed:
                            example ? back : () => showDocumentSupport(context),
                        child: Text(example ? 'Belgelere dön' : 'Destek al',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800)),
                      )))),
        ]),
      ))),
    );
  }
}
