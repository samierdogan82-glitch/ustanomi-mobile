import 'package:material_ui/material_ui.dart';

import '../features/profile/avatar_repository.dart';
import 'theme.dart';
import 'ui_kit.dart';

/// Route of the component catalogue. Registered in debug builds only.
const String kUiCatalogPath = '/debug/ui';
const String kUiCatalogTitle = 'Bileşen kataloğu';

/// One group of `ui_kit` components. [slug] names its golden file.
class UiCatalogSection {
  const UiCatalogSection(this.slug, this.title, this.builder);

  final String slug;
  final String title;
  final WidgetBuilder builder;
}

/// Every `ui_kit` component, with sample content that needs no network.
/// The golden tests render these same sections in both themes.
const List<UiCatalogSection> kUiCatalogSections = <UiCatalogSection>[
  UiCatalogSection('dugmeler', 'Düğmeler', _buttons),
  UiCatalogSection('yuzeyler', 'Kart ve liste', _surfaces),
  UiCatalogSection('giris', 'Giriş ve seçim', _inputs),
  UiCatalogSection('gezinme', 'Gezinme ve alt pencere', _navigation),
  UiCatalogSection('durumlar', 'Durumlar', _states),
];

const SizedBox _gap = SizedBox(height: UstanomiTokens.space4);

Widget _column(List<Widget> children) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );

Widget _wrap(List<Widget> children) => Wrap(
      spacing: UstanomiTokens.space2,
      runSpacing: UstanomiTokens.space2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );

Widget _buttons(BuildContext context) => _column(<Widget>[
      _wrap(<Widget>[
        AppButton('Teklif al', onPressed: () {}),
        AppButton('Mesaj yaz',
            kind: AppButtonKind.secondary,
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: () {}),
        AppButton('Vazgeç', kind: AppButtonKind.text, onPressed: () {}),
        AppButton('Talebi iptal et',
            kind: AppButtonKind.danger, onPressed: () {}),
        const AppButton('Kapalı', onPressed: null),
        AppButton('Gönderiliyor', loading: true, onPressed: () {}),
        AppIconButton(Icons.tune_rounded,
            tooltip: 'Filtrele', onPressed: () {}),
      ]),
      _gap,
      AppButton('Ödemeye geç', expand: true, onPressed: () {}),
    ]);

Widget _surfaces(BuildContext context) => _column(<Widget>[
      AppCard(
        onTap: () {},
        child: _column(<Widget>[
          const Text('Banyo yenileme', style: UstanomiType.titleM),
          const SizedBox(height: UstanomiTokens.space2),
          _wrap(const <Widget>[
            PriceText(1250000, note: 'başlayan fiyat'),
            RatingLabel(rating: 4.8, count: 126),
          ]),
        ]),
      ),
      _gap,
      AppListRow(
        leading: const UserAvatar(url: null, radius: 24, name: 'Mehmet Usta'),
        title: 'Mehmet Usta',
        subtitle: 'Seramik ve fayans · Kadıköy',
        onTap: () {},
      ),
      const AppListRow(
        leading: UserAvatar(url: null, radius: 24),
        title: 'Yeni teklifler',
        subtitle: 'Mutfak dolabı talebine gelenler',
        trailing: CountBadge(3),
      ),
      _gap,
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Expanded(
          child: ShortcutTile(
              icon: Icons.handyman_outlined,
              title: 'İşlerim',
              subtitle: '2 iş sürüyor',
              badge: 2,
              onTap: () {}),
        ),
        const SizedBox(width: UstanomiTokens.space3),
        Expanded(
          child: ShortcutTile(
              icon: Icons.receipt_long_outlined,
              title: 'Taleplerim',
              onTap: () {}),
        ),
      ]),
      _gap,
      const CoverImage(
          url: null, aspectRatio: 16 / 9, semanticLabel: 'Kapak yer tutucusu'),
    ]);

Widget _inputs(BuildContext context) => _column(<Widget>[
      const AppTextField(label: 'Ad soyad', hint: 'Örn. Ayşe Yılmaz'),
      _gap,
      const AppTextField(
          label: 'Telefon',
          hint: '5XX XXX XX XX',
          errorText: 'Telefon numarası 10 haneli olmalı.'),
      _gap,
      _wrap(<Widget>[
        AppChip('Boya badana', selected: true, onSelected: (_) {}),
        AppChip('Elektrik', selected: false, onSelected: (_) {}),
        const AppChip('Kapalı', selected: false, onSelected: null),
      ]),
      _gap,
      _wrap(<Widget>[
        for (final StatusTone t in StatusTone.values)
          StatusChip(_toneLabels[t.index], tone: t),
      ]),
      _gap,
      _wrap(const <Widget>[
        CountBadge(3),
        CountBadge(120),
        PriceText(48000),
        RatingLabel(rating: 0, count: 0),
      ]),
    ]);

const List<String> _toneLabels = <String>[
  'Taslak',
  'Bilgi',
  'Sürüyor',
  'Tamamlandı',
  'Onay bekliyor',
  'Reddedildi',
];

Widget _navigation(BuildContext context) {
  const AppTabs tabs = AppTabs(<String>['Açık', 'Teklifli', 'Biten']);
  final AppTopBar bar = AppTopBar(
    title: 'Talepler',
    showBack: false,
    actions: <Widget>[
      AppIconButton(Icons.tune_rounded, tooltip: 'Filtrele', onPressed: () {}),
      const SizedBox(width: UstanomiTokens.space2),
    ],
    bottom: tabs,
  );
  return _column(<Widget>[
    // The status-bar inset belongs to the page's own bar, not to this sample.
    MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: DefaultTabController(
        length: tabs.labels.length,
        child: SizedBox(height: bar.preferredSize.height, child: bar),
      ),
    ),
    _gap,
    const DefaultTabController(
      length: 5,
      child:
          AppTabs(<String>['Tümü', 'Tadilat', 'Elektrik', 'Tesisat', 'Boya']),
    ),
    _gap,
    Material(
      color: context.colors.bgSurface,
      borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg),
      clipBehavior: Clip.antiAlias,
      child: const AppSheet(title: 'Sırala', child: _SheetSample()),
    ),
    _gap,
    AppButton('Alt pencereyi aç',
        kind: AppButtonKind.secondary,
        onPressed: () => showAppSheet<void>(context,
            title: 'Sırala', builder: (_) => const _SheetSample())),
  ]);
}

class _SheetSample extends StatelessWidget {
  const _SheetSample();

  @override
  Widget build(BuildContext context) => Text(
        'Tutamaç, başlık ve Kapat düğmesi her alt pencerede aynıdır.',
        style: UstanomiType.bodyM.copyWith(color: context.colors.textMuted),
      );
}

Widget _states(BuildContext context) => _column(<Widget>[
      Center(
        child: EmptyState(
            icon: Icons.inbox_outlined,
            title: 'Henüz talebin yok',
            message: 'İlk talebini aç, ustalar teklif göndersin.',
            actionLabel: 'Talep aç',
            onAction: () {},
            compact: true),
      ),
      Center(
        child: ErrorState(
            message: 'Teklifler alınamadı.', onRetry: () {}, compact: true),
      ),
      Center(child: OfflineState(onRetry: () {}, compact: true)),
      const SkeletonRow(),
      const SkeletonRow(),
    ]);

/// Debug-only page that shows every `ui_kit` component. The sun/moon button
/// flips the theme for this page alone, so both can be checked side by side
/// with the design without touching the app's setting.
class UiCatalogScreen extends StatefulWidget {
  const UiCatalogScreen({super.key});

  @override
  State<UiCatalogScreen> createState() => _UiCatalogScreenState();
}

class _UiCatalogScreenState extends State<UiCatalogScreen> {
  Brightness? _brightness;

  @override
  Widget build(BuildContext context) {
    final Brightness b = _brightness ?? Theme.of(context).brightness;
    final bool dark = b == Brightness.dark;
    return Theme(
      data: buildUstanomiTheme(brightness: b),
      child: Scaffold(
        appBar: AppTopBar(title: kUiCatalogTitle, actions: <Widget>[
          IconButton(
            tooltip: dark ? 'Açık temayı göster' : 'Koyu temayı göster',
            icon: Icon(
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () => setState(
                () => _brightness = dark ? Brightness.light : Brightness.dark),
          ),
        ]),
        body: ListView(
          padding: const EdgeInsets.only(bottom: UstanomiTokens.space8),
          children: <Widget>[
            for (final UiCatalogSection s in kUiCatalogSections) ...<Widget>[
              SectionHeader(s.title),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: UstanomiTokens.space4),
                child: Builder(builder: s.builder),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
