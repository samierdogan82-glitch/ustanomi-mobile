import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../feed/feed_models.dart';
import '../feed/feed_screen.dart';
import '../feed/poster_image.dart';

/// 3-column grid of video tiles (Instagram/TikTok profile style).
class VideoGrid extends StatelessWidget {
  const VideoGrid(
      {super.key,
      required this.videos,
      this.emptyText = 'Henüz video yok.',
      this.onOptions});

  final List<FeedVideo> videos;
  final String emptyText;

  /// When set (own posts), each tile gets a "⋯" button and a long-press
  /// that call this with the video.
  final void Function(FeedVideo video)? onOptions;

  @override
  Widget build(BuildContext context) {
    if (videos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
            child: Text(emptyText,
                style: const TextStyle(color: UstanomiTokens.textMuted))),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
        childAspectRatio: 9 / 14,
      ),
      itemCount: videos.length,
      itemBuilder: (BuildContext context, int i) => EntranceAnimation(
          index: i,
          child: Pressable(
              child: _Tile(
            video: videos[i],
            onTap: () => openVideoList(context, videos, i),
            onOptions: onOptions == null ? null : () => onOptions!(videos[i]),
          ))),
    );
  }
}

/// Full-screen vertical player over [videos], starting at [index].
void openVideoList(BuildContext context, List<FeedVideo> videos, int index) {
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    builder: (BuildContext context) => Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
          backgroundColor: Colors.transparent, foregroundColor: Colors.white),
      body: FeedPager(videos: videos, initialIndex: index),
    ),
  ));
}

class _Tile extends StatelessWidget {
  const _Tile({required this.video, required this.onTap, this.onOptions});
  final FeedVideo video;
  final VoidCallback onTap;
  final VoidCallback? onOptions;

  @override
  Widget build(BuildContext context) {
    final int hue = video.category.hashCode % 360;
    return Semantics(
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
                UstanomiTokens.bgSurface,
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
                    Text(video.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Row(children: <Widget>[
                      // Views first, as on TikTok's grid; likes after.
                      const Icon(Icons.play_arrow_outlined,
                          size: 12, color: Colors.white70),
                      const SizedBox(width: 2),
                      Text(formatCompactCount(video.viewsCount),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white70)),
                      const SizedBox(width: 8),
                      const Icon(Icons.favorite,
                          size: 11, color: Colors.white70),
                      const SizedBox(width: 3),
                      Text(formatCompactCount(video.likesCount),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white70)),
                    ]),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}
