import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../feed/feed_models.dart';
import '../feed/feed_screen.dart';
import '../feed/poster_image.dart';
import '../messages/inbox_screen.dart' show kInboxPath;

/// 3-column grid of video tiles (Instagram/TikTok profile style).
class VideoGrid extends StatelessWidget {
  const VideoGrid({
    super.key,
    required this.videos,
    this.emptyText = 'Henüz video yok.',
    this.onOptions,
    this.tileRadius = 0,
    this.childAspectRatio = 9 / 14,
    this.spacing = 2,
    this.fallbackAsset,
    this.showCaption = true,
    this.compactViewsOnly = false,
  });

  final List<FeedVideo> videos;
  final String emptyText;
  final double tileRadius;
  final double childAspectRatio;
  final double spacing;
  final String? fallbackAsset;
  final bool showCaption;
  final bool compactViewsOnly;

  /// When set (own posts), each tile gets a "⋯" button and a long-press
  /// that call this with the video.
  final void Function(FeedVideo video)? onOptions;

  @override
  Widget build(BuildContext context) {
    if (videos.isEmpty) {
      return EmptyState(
          icon: Icons.video_library_outlined, title: emptyText, compact: true);
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.all(spacing),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        childAspectRatio: childAspectRatio,
      ),
      itemCount: videos.length,
      itemBuilder: (BuildContext context, int i) => EntranceAnimation(
          index: i,
          child: Pressable(
              child: _Tile(
            video: videos[i],
            tileRadius: tileRadius,
            fallbackAsset: fallbackAsset,
            showCaption: showCaption,
            compactViewsOnly: compactViewsOnly,
            onTap: () => openVideoList(context, videos, i),
            onOptions: onOptions == null ? null : () => onOptions!(videos[i]),
          ))),
    );
  }
}

/// Full-screen vertical player over [videos], starting at [index] (UST-150 019).
void openVideoList(BuildContext context, List<FeedVideo> videos, int index) {
  final GoRouter? router = GoRouter.maybeOf(context);
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    builder: (BuildContext sheetContext) => DarkSurface(
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          centerTitle: true,
          leading: IconButton(
            tooltip: 'Kapat',
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
          title: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(
                'İş örneği',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
        body: FeedPager(
            videos: videos, initialIndex: index, isGridViewer: true),
        bottomNavigationBar: router == null
            ? null
            : FloatingNavBar(
                items: UstanomiShell.tabs,
                selectedIndex: 0,
                onSelect: (int idx) {
                  Navigator.of(sheetContext).pop();
                  switch (idx) {
                    case 0:
                      router.go('/feed');
                    case 1:
                      router.go('/explore');
                    case 2:
                      router.go(kInboxPath);
                    case 3:
                      router.go('/profile');
                  }
                },
                onAction: () => showCreateSheet(sheetContext),
                actionTooltip: 'Oluştur',
              ),
      ),
    ),
  ));
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.video,
    required this.onTap,
    this.onOptions,
    this.tileRadius = 0,
    this.fallbackAsset,
    this.showCaption = true,
    this.compactViewsOnly = false,
  });
  final FeedVideo video;
  final VoidCallback onTap;
  final VoidCallback? onOptions;
  final double tileRadius;
  final String? fallbackAsset;
  final bool showCaption;
  final bool compactViewsOnly;

  @override
  Widget build(BuildContext context) {
    final int hue = video.category.hashCode % 360;
    final Widget tile = Semantics(
      button: true,
      label: '${video.caption}, ${video.viewsCount} izlenme, '
          '${video.likesCount} beğeni',
      child: InkWell(
        onTap: onTap,
        onLongPress: onOptions,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                HSLColor.fromAHSL(1, hue.toDouble(), 0.45, 0.28).toColor(),
                context.colors.bgSurface,
              ],
            ),
          ),
          child: Stack(fit: StackFit.expand, children: <Widget>[
            if (video.posterUrl != null) ...<Widget>[
              PosterImage(
                  url: video.posterUrl, fallback: const SizedBox.shrink()),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Colors.transparent, Colors.black87],
                  ),
                ),
              ),
            ] else if (!video.isPhoto && fallbackAsset != null) ...<Widget>[
              Image.asset(fallbackAsset!, fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Colors.transparent, Colors.black87],
                  ),
                ),
              ),
            ],
            if (!video.isPhoto)
              const Center(
                  child: Icon(Icons.play_arrow_rounded,
                      size: 36, color: Colors.white70)),
            // Photo post: its first photo is the tile, a stack icon says more.
            if (video.isPhoto) ...<Widget>[
              if (video.posterUrl == null)
                PosterImage(
                    url: video.photos.first, fallback: const SizedBox.shrink()),
              if (video.photos.length > 1)
                const Positioned(
                  top: 6,
                  left: 6,
                  child: Icon(Icons.collections_outlined,
                      size: 18,
                      color: Colors.white,
                      shadows: <Shadow>[Shadow(blurRadius: 6)]),
                ),
            ],
            if (onOptions != null)
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  tooltip: 'Seçenekler',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_horiz,
                      color: Colors.white,
                      shadows: <Shadow>[Shadow(blurRadius: 6)]),
                  onPressed: onOptions,
                ),
              ),
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (showCaption) ...<Widget>[
                      Text(video.caption,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                    ],
                    Row(children: <Widget>[
                      // Views first, as on TikTok's grid; likes after.
                      const Icon(Icons.play_arrow_outlined,
                          size: 12, color: Colors.white70),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(formatCompactCount(video.viewsCount),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white70)),
                      ),
                      if (!compactViewsOnly) ...<Widget>[
                        const SizedBox(width: 8),
                        const Icon(Icons.favorite,
                            size: 11, color: Colors.white70),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(formatCompactCount(video.likesCount),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.white70)),
                        ),
                      ],
                    ]),
                  ]),
            ),
          ]),
        ),
      ),
    );
    return tileRadius > 0
        ? ClipRRect(
            borderRadius: BorderRadius.circular(tileRadius), child: tile)
        : tile;
  }
}
