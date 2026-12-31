import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../auth/auth_controller.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../social/comments_sheet.dart';
import 'feed_models.dart';
import 'feed_screen.dart';
import 'photo_carousel.dart';

/// Sample post used when `/before-after` is opened directly without extras.
const FeedVideo kDefaultBeforeAfterPost = FeedVideo(
  id: 'd1',
  videoUrl: '',
  photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
  posterUrl: 'assets/brand/ustanomi_sample_dolap.png',
  proName: 'Emre Yılmaz',
  handle: 'emre_marangoz',
  category: 'Marangoz',
  title: 'Dolap montajı',
  caption: 'Menteşeler yenilendi, kapak hizaları düzeltildi.',
  city: 'Selçuklu',
  rating: 4.9,
  likesCount: 412,
  commentsCount: 28,
  verifiedKyc: true,
);

/// UST-150 Ekran 014 (`Öncesi ve sonrası`): photo post detail linking cleanly
/// back to the source master profile, post comments, and direct quote CTA.
class BeforeAfterScreen extends ConsumerWidget {
  const BeforeAfterScreen({super.key, this.post});

  final FeedVideo? post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final FeedVideo item = post ?? kDefaultBeforeAfterPost;
    final List<String> photos = item.photos.isNotEmpty
        ? item.photos
        : <String>[
            if (item.posterUrl != null && item.posterUrl!.isNotEmpty)
              item.posterUrl!
            else if (ref.watch(localSampleMediaProvider))
              'assets/brand/ustanomi_sample_dolap.png'
          ];
    final String proInitial = item.proName.trim().isEmpty
        ? 'U'
        : item.proName.trim()[0].toUpperCase();
    final String locationLine = item.city.isNotEmpty
        ? '${item.category} · ${item.city}'
        : item.category;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Öncesi ve sonrası'),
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
                          'Öncesi ve sonrası',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Fotoğraf dizisinde gönderi ile kaynak usta bağlantısı korunur. Ustayı inceleyebilir, yorumları açabilir veya doğrudan teklif isteyebilirsiniz.',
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
                            ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: AspectRatio(
                                aspectRatio: 1.38,
                                child: ColoredBox(
                                  color: c.bgElevated,
                                  child: photos.isNotEmpty
                                      ? PhotoCarousel(photos: photos)
                                      : Image.asset(
                                          'assets/brand/ustanomi_sample_dolap.png',
                                          fit: BoxFit.cover,
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              item.caption,
                              style: t.titleMedium?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Material(
                              color: c.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: c.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: <Widget>[
                                  InkWell(
                                    onTap: item.handle.isNotEmpty
                                        ? () =>
                                            context.push('/pro/${item.handle}')
                                        : null,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 12),
                                      child: Row(
                                        children: <Widget>[
                                          CircleAvatar(
                                            radius: 22,
                                            backgroundColor: c.bgElevated,
                                            child: Text(
                                              proInitial,
                                              style: TextStyle(
                                                color: c.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Text(
                                                  item.proName,
                                                  style: TextStyle(
                                                    color: c.textPrimary,
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  locationLine,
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
                                  Divider(height: 1, color: c.borderSubtle),
                                  InkWell(
                                    onTap: () => showCommentsSheet(
                                      context,
                                      item.id,
                                      subtitle: item.title.isNotEmpty
                                          ? item.title
                                          : item.category,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16, vertical: 16),
                                      child: Row(
                                        children: <Widget>[
                                          Icon(Icons.mode_comment_outlined,
                                              size: 20, color: c.textMuted),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Text(
                                              '${item.commentsCount} yorum',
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
                                ],
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton(
                            onPressed: () => startQuoteFlow(
                              context,
                              loggedIn:
                                  ref.read(authControllerProvider).isLoggedIn,
                              serviceTitle:
                                  '${item.category} – ${item.proName}',
                              category: item.category,
                              city: item.city,
                              proUserId: item.proUserId,
                              handle: item.handle,
                              postId: int.tryParse(item.id),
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
                            child: const Text('Teklif al'),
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
