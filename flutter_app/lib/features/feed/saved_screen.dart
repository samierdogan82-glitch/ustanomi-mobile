import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../social/social_controller.dart';
import '../social/video_grid.dart';
import 'feed_models.dart';
import 'feed_repository.dart';
import 'feed_screen.dart';

const List<FeedVideo> _kLocalSixSavedSamples = <FeedVideo>[
  FeedVideo(
    id: 'sav_1',
    videoUrl: '',
    photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
    posterUrl: 'assets/brand/ustanomi_sample_dolap.png',
    proName: 'Emre Yılmaz',
    handle: 'emre_marangoz',
    category: 'Marangoz',
    caption: 'Mutfak dolabı yenileme',
    city: 'Selçuklu',
    rating: 4.9,
    likesCount: 141,
    viewsCount: 141,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'sav_2',
    videoUrl: '',
    proName: 'Ayşe Boya',
    handle: 'ayse_boya',
    category: 'Boya',
    caption: 'Salon saten alçı boya',
    city: 'Meram',
    rating: 4.8,
    likesCount: 312,
    viewsCount: 312,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'sav_3',
    videoUrl: '',
    proName: 'Mehmet Kaya',
    handle: 'mehmet_elektrik',
    category: 'Elektrik',
    caption: 'Sigorta panosu yenileme',
    city: 'Selçuklu',
    rating: 4.9,
    likesCount: 483,
    viewsCount: 483,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'sav_4',
    videoUrl: '',
    proName: 'Ali Çelik',
    handle: 'ali_tesisat',
    category: 'Tesisat',
    caption: 'Kameralı kaçak tespiti',
    city: 'Karatay',
    rating: 4.7,
    likesCount: 654,
    viewsCount: 654,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'sav_5',
    videoUrl: '',
    photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
    posterUrl: 'assets/brand/ustanomi_sample_dolap.png',
    proName: 'Selim Çelik',
    handle: 'selim_dekor',
    category: 'Dolap',
    caption: 'Gömme gardırop teslimi',
    city: 'Selçuklu',
    rating: 4.8,
    likesCount: 825,
    viewsCount: 825,
    verifiedKyc: true,
  ),
  FeedVideo(
    id: 'sav_6',
    videoUrl: '',
    proName: 'Burak Kaya',
    handle: 'burak_usta',
    category: 'Montaj',
    caption: 'Menteşe ve ray ayarı',
    city: 'Meram',
    rating: 4.9,
    likesCount: 996,
    viewsCount: 996,
    verifiedKyc: true,
  ),
];

/// `/saved` — UST-150 Ekran 021 (`Kaydettiklerim`): saved showcase posts grid,
/// inspiration collections card, and "Keşfetmeye dön" CTA above bottom nav.
class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final Set<String> savedIds = ref.watch(savedPostsProvider);
    final AsyncValue<FeedPage> feed =
        ref.watch(remoteFeedProvider(FeedScope.forYou));
    final List<FeedVideo> all = feed.value?.items ?? demoFeed;
    final List<FeedVideo> saved = <FeedVideo>[
      for (final FeedVideo v in all)
        if (savedIds.contains(v.id)) v
    ];
    final List<FeedVideo> display = saved.isNotEmpty
        ? saved
        : (ref.watch(localSampleMediaProvider)
            ? _kLocalSixSavedSamples
            : const <FeedVideo>[]);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Kaydettiklerim'),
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
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Kaydettiklerim',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Akışta yıldızlayarak kaydettiğin iş örnekleri burada toplanır.',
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
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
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
                            VideoGrid(
                              videos: display,
                              emptyText: 'Henüz kaydettiğin bir iş yok.',
                              tileRadius: 12,
                              childAspectRatio: 0.92,
                              spacing: 6,
                            ),
                            const SizedBox(height: 18),
                            Text(
                              'İlham aldığın işleri daha sonra karşılaştır.',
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
                                      horizontal: 16, vertical: 14),
                                  child: Row(
                                    children: <Widget>[
                                      Icon(Icons.star_border_rounded,
                                          color: c.textMuted),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              'Koleksiyonum',
                                              style: TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${saved.isNotEmpty ? saved.length : display.length} kayıt',
                                              style: TextStyle(
                                                color: c.textMuted,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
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
                            onPressed: () => context.go('/explore'),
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
                            child: const Text('Keşfetmeye dön'),
                          ),
                        ),
                      ],
                    ),
                  ),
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
