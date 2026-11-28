import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../feed/feed_models.dart';
import '../feed/feed_screen.dart';
import '../feed/poster_image.dart';

/// 3-column grid of video tiles (Instagram/TikTok profile style).
class VideoGrid extends StatelessWidget {
  const VideoGrid(
      {super.key, required this.videos, this.emptyText = 'Henüz video yok.'});

  final List<FeedVideo> videos;
  final String emptyText;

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
  const _Tile({required this.video, required this.onTap});
  final FeedVideo video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int hue = video.category.hashCode % 360;
    return Semantics(
      button: true,
      label: '${video.caption}, ${video.likesCount} beğeni',
      child: InkWell(
        onTap: onTap,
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
            const Center(
                child: Icon(Icons.play_arrow_rounded,
                    size: 36, color: Colors.white70)),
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
