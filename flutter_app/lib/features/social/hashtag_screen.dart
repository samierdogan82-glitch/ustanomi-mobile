import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../messages/inbox_screen.dart' show kInboxPath;
import 'linked_text.dart';
import 'video_grid.dart';

const List<FeedVideo> _kLocalSixTagSamples = <FeedVideo>[
  FeedVideo(
    id: 'tag_s1',
    videoUrl: '',
    photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
    posterUrl: 'assets/brand/ustanomi_sample_dolap.png',
    proName: 'Emre Yılmaz',
    handle: 'emre_marangoz',
    category: 'Marangoz',
    caption: 'Özel ölçü mutfak dolabı #dolapmontajı',
    city: 'Selçuklu',
    rating: 4.9,
    likesCount: 141,
    viewsCount: 141,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'tag_s2',
    videoUrl: '',
    proName: 'Burak Kaya',
    handle: 'burak_usta',
    category: 'Dolap',
    caption: 'Ray dolap kapak ayarı #dolapmontajı',
    city: 'Selçuklu',
    rating: 4.8,
    likesCount: 312,
    viewsCount: 312,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'tag_s3',
    videoUrl: '',
    proName: 'Hasan Demir',
    handle: 'hasan_ahsap',
    category: 'Mobilya',
    caption: 'Menteşe yenileme işi #dolapmontajı',
    city: 'Meram',
    rating: 4.9,
    likesCount: 483,
    viewsCount: 483,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'tag_s4',
    videoUrl: '',
    proName: 'Kemal Arslan',
    handle: 'kemal_ustam',
    category: 'Marangoz',
    caption: 'Banyo dolabı montajı #dolapmontajı',
    city: 'Karatay',
    rating: 4.7,
    likesCount: 654,
    viewsCount: 654,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'tag_s5',
    videoUrl: '',
    photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
    posterUrl: 'assets/brand/ustanomi_sample_dolap.png',
    proName: 'Selim Çelik',
    handle: 'selim_dekor',
    category: 'Montaj',
    caption: 'Ankastre modül uyarlama #dolapmontajı',
    city: 'Selçuklu',
    rating: 4.8,
    likesCount: 825,
    viewsCount: 825,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'tag_s6',
    videoUrl: '',
    proName: 'Murat Şahin',
    handle: 'murat_marangoz',
    category: 'Dolap',
    caption: 'Yüklük ve vestiyer teslimi #dolapmontajı',
    city: 'Meram',
    rating: 4.9,
    likesCount: 996,
    viewsCount: 996,
    verifiedKyc: true,
  ),
];

/// First page of videos carrying #tag (talent_feed.php ?tag=).
final hashtagFeedProvider = FutureProvider.autoDispose.family<FeedPage, String>(
    (Ref ref, String tag) =>
        ref.watch(feedRepositoryProvider).fetchPage(tag: tag));

/// `/tag/:tag` — UST-150 Ekran 018 (`#dolapmontajı`): hashtag videos +
/// surrounding area masters + direct "Talep oluştur" CTA above bottom nav.
class HashtagScreen extends ConsumerWidget {
  HashtagScreen({super.key, required String tag})
      : tag = normalizeHashtag(tag.replaceFirst('#', ''));
  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final AsyncValue<FeedPage> page = ref.watch(hashtagFeedProvider(tag));

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: Text('#$tag'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '#$tag',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Etiketten iş örneklerine ve ilgili hizmet talebine geçilir.',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: page.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object e, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      e is ApiException ? e.message : 'Videolar yüklenemedi.',
                      style: TextStyle(color: c.textMuted),
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(hashtagFeedProvider(tag)),
                      child: const Text('Tekrar dene'),
                    ),
                  ],
                ),
              ),
              data: (FeedPage p) {
                final bool localSample = ref.watch(localSampleMediaProvider);
                final List<FeedVideo> items =
                    localSample && p.items.length < 6
                        ? _kLocalSixTagSamples
                        : p.items;
                final String area =
                    items.isNotEmpty && items.first.city.isNotEmpty
                        ? items.first.city
                        : 'Selçuklu';
                return LayoutBuilder(
                  builder:
                      (BuildContext context, BoxConstraints constraints) {
                    final double minHeight = (constraints.maxHeight - 24)
                        .clamp(0.0, double.infinity);
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minHeight),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  p.hasMore
                                      ? '${items.length}+ video'
                                      : '${items.length} video',
                                  style:
                                      TextStyle(color: c.textMuted, fontSize: 13),
                                ),
                                const SizedBox(height: 10),
                                VideoGrid(
                                  videos: items,
                                  emptyText:
                                      'Bu etiketle henüz video paylaşılmadı.',
                                  tileRadius: 12,
                                  childAspectRatio: 0.92,
                                  spacing: 6,
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  '$area çevresinde paylaşılan işler',
                                  style: t.titleMedium?.copyWith(
                                    color: c.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Material(
                                  color: c.bgSurface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(color: c.borderSubtle),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => context.go('/explore'),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16, vertical: 16),
                                      child: Row(
                                        children: <Widget>[
                                          Icon(Icons.search_rounded,
                                              color: c.textMuted),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Text(
                                              'Ustaları keşfet',
                                              style: TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Icon(Icons.chevron_right_rounded,
                                              color: c.textMuted),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: FilledButton(
                                onPressed: () => startQuoteFlow(
                                  context,
                                  loggedIn: ref
                                      .read(authControllerProvider)
                                      .isLoggedIn,
                                  serviceTitle: '#$tag işi',
                                  city: area,
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52),
                                  backgroundColor: c.cta,
                                  foregroundColor: c.onCta,
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                child: const Text('Talep oluştur'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 0,
        onSelect: (int idx) {
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}
