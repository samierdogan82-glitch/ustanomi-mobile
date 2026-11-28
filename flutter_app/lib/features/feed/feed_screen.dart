import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../moderation/report_sheet.dart';
import '../auth/auth_controller.dart';
import 'feed_models.dart';
import 'feed_repository.dart';
import 'video_pool.dart';

/// Liked video ids (local until the like API is wired).
final NotifierProvider<LikedVideos, Set<String>> likedVideosProvider =
    NotifierProvider<LikedVideos, Set<String>>(LikedVideos.new);

class LikedVideos extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  void toggle(String id) => state = state.contains(id)
      ? (<String>{...state}..remove(id))
      : <String>{...state, id};

  void like(String id) {
    if (!state.contains(id)) state = <String>{...state, id};
  }
}

class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<FeedVideo>> feed = ref.watch(feedProvider);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: Colors.black,
        child: feed.when(
          data: (List<FeedVideo> videos) => videos.isEmpty
              ? const _FeedMessage(text: 'Henüz video yok.')
              : _FeedPager(videos: videos),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object e, _) => _FeedMessage(
            text: 'Akış yüklenemedi.',
            onRetry: () => ref.invalidate(remoteFeedProvider),
          ),
        ),
      ),
    );
  }
}

class _FeedPager extends StatefulWidget {
  const _FeedPager({required this.videos});
  final List<FeedVideo> videos;

  @override
  State<_FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<_FeedPager> with WidgetsBindingObserver {
  late final VideoPool _pool = VideoPool(widget.videos);
  final PageController _page = PageController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pool.focus(0);
  }

  @override
  void didUpdateWidget(covariant _FeedPager old) {
    super.didUpdateWidget(old);
    // A fresh upload lands on top: show it right away.
    final bool newTop = widget.videos.isNotEmpty &&
        (old.videos.isEmpty || widget.videos.first.id != old.videos.first.id);
    _pool.updateVideos(widget.videos, focusIndex: newTop ? 0 : null);
    if (newTop && _page.hasClients) _page.jumpToPage(0);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _pool.setActive(state == AppLifecycleState.resumed);
  }

  /// IndexedStack tabs stay mounted; TickerMode turns false when this tab is hidden.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pool.setActive(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _page.dispose();
    _pool.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _pool,
      builder: (BuildContext context, _) => PageView.builder(
        controller: _page,
        scrollDirection: Axis.vertical,
        itemCount: widget.videos.length,
        onPageChanged: _pool.focus,
        itemBuilder: (BuildContext context, int i) => FeedVideoPage(
          video: widget.videos[i],
          controller: _pool.controllerFor(i),
          muted: _pool.muted,
          onTogglePlay: _pool.togglePlay,
          onToggleMute: _pool.toggleMute,
        ),
      ),
    );
  }
}

class FeedVideoPage extends ConsumerStatefulWidget {
  const FeedVideoPage({
    super.key,
    required this.video,
    required this.controller,
    required this.muted,
    required this.onTogglePlay,
    required this.onToggleMute,
  });

  final FeedVideo video;
  final VideoPlayerController? controller;
  final bool muted;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleMute;

  @override
  ConsumerState<FeedVideoPage> createState() => _FeedVideoPageState();
}

class _FeedVideoPageState extends ConsumerState<FeedVideoPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _heart = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  void _doubleTapLike() {
    HapticFeedback.lightImpact();
    ref.read(likedVideosProvider.notifier).like(widget.video.id);
    _heart.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final FeedVideo v = widget.video;
    final bool liked = ref
        .watch(likedVideosProvider.select((Set<String> s) => s.contains(v.id)));
    final VideoPlayerController? c = widget.controller;
    final bool ready = c != null && c.value.isInitialized;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        GestureDetector(
          onTap: widget.onTogglePlay,
          onDoubleTap: _doubleTapLike,
          child: ready
              ? FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: c.value.size.width,
                    height: c.value.size.height,
                    child: VideoPlayer(c),
                  ),
                )
              : Center(
                  child: c != null && c.value.hasError
                      ? const Icon(Icons.wifi_off,
                          color: Colors.white54, size: 48)
                      : const CircularProgressIndicator(strokeWidth: 2),
                ),
        ),
        if (ready && !c.value.isPlaying)
          const IgnorePointer(
            child: Center(
                child: Icon(Icons.play_arrow_rounded,
                    size: 84, color: Colors.white70)),
          ),
        IgnorePointer(
          child: Center(
            child: ScaleTransition(
              scale: CurvedAnimation(parent: _heart, curve: Curves.elasticOut),
              child: FadeTransition(
                opacity: Tween<double>(begin: 1, end: 0).animate(
                    CurvedAnimation(
                        parent: _heart, curve: const Interval(0.6, 1))),
                child: const Icon(Icons.favorite,
                    size: 110, color: UstanomiTokens.accentCoral),
              ),
            ),
          ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: <double>[0.55, 1],
                colors: <Color>[Colors.transparent, Color(0xCC000000)],
              ),
            ),
          ),
        ),
        if (ready)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              c,
              allowScrubbing: true,
              padding: EdgeInsets.zero,
              colors: const VideoProgressColors(
                playedColor: Colors.white,
                bufferedColor: Colors.white24,
                backgroundColor: Colors.white10,
              ),
            ),
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(child: _VideoInfo(video: v)),
                const SizedBox(width: 8),
                _ActionRail(
                  liked: liked,
                  likes: v.likesCount + (liked ? 1 : 0),
                  muted: widget.muted,
                  onLike: () {
                    HapticFeedback.selectionClick();
                    ref.read(likedVideosProvider.notifier).toggle(v.id);
                  },
                  onShare: () => SharePlus.instance.share(
                    ShareParams(
                        text:
                            '${v.proName} (@${v.handle}) • ${v.caption}\nUstanomi'),
                  ),
                  onMute: widget.onToggleMute,
                  // Own uploads (not yet on the server) cannot be reported.
                  onReport: v.id.startsWith('local_')
                      ? null
                      : () => showReportSheet(context,
                          targetType: 'TALENT_POST', targetId: v.id),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoInfo extends ConsumerWidget {
  const _VideoInfo({required this.video});
  final FeedVideo video;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme t = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(children: <Widget>[
          Flexible(
            child: Text('@${video.handle}',
                overflow: TextOverflow.ellipsis,
                style: t.titleMedium?.copyWith(
                    color: Colors.white, fontWeight: FontWeight.w700)),
          ),
          if (video.verifiedKyc) ...<Widget>[
            const SizedBox(width: 4),
            const Icon(Icons.verified,
                size: 16, color: UstanomiTokens.accentPrimary),
          ],
          const SizedBox(width: 8),
          const Icon(Icons.star_rounded,
              size: 16, color: UstanomiTokens.accentAmber),
          Text(video.rating.toStringAsFixed(1),
              style: t.labelMedium?.copyWith(color: Colors.white)),
        ]),
        const SizedBox(height: 4),
        Text('${video.category} · ${video.city}',
            style: t.labelLarge?.copyWith(color: UstanomiTokens.accentAmber)),
        const SizedBox(height: 4),
        Text(video.caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium?.copyWith(color: Colors.white)),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () => startQuoteFlow(
            context,
            loggedIn: ref.read(authControllerProvider).isLoggedIn,
            serviceTitle: '${video.category} – ${video.proName}',
            category: video.category,
          ),
          icon: const Icon(Icons.handshake_outlined, size: 18),
          label: const Text('Teklif al'),
          style: FilledButton.styleFrom(
            backgroundColor: UstanomiTokens.accentAmber,
            foregroundColor: UstanomiTokens.bgPrimary,
            textStyle: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _ActionRail extends StatelessWidget {
  const _ActionRail({
    required this.liked,
    required this.likes,
    required this.muted,
    required this.onLike,
    required this.onShare,
    required this.onMute,
    this.onReport,
  });

  final bool liked;
  final int likes;
  final bool muted;
  final VoidCallback onLike;
  final VoidCallback onShare;
  final VoidCallback onMute;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _RailButton(
          icon: liked ? Icons.favorite : Icons.favorite_border,
          color: liked ? UstanomiTokens.accentCoral : Colors.white,
          label: formatCompactCount(likes),
          semantic: liked ? 'Beğeniyi kaldır' : 'Beğen',
          onTap: onLike,
        ),
        _RailButton(
            icon: Icons.reply,
            label: 'Paylaş',
            semantic: 'Paylaş',
            onTap: onShare,
            mirror: true),
        _RailButton(
          icon: muted ? Icons.volume_off : Icons.volume_up,
          label: muted ? 'Sessiz' : 'Ses',
          semantic: 'Sesi aç veya kapat',
          onTap: onMute,
        ),
        if (onReport != null)
          _RailButton(
            icon: Icons.flag_outlined,
            label: 'Şikâyet',
            semantic: 'Bu videoyu şikâyet et',
            onTap: onReport!,
          ),
      ],
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.label,
    required this.semantic,
    required this.onTap,
    this.color = Colors.white,
    this.mirror = false,
  });

  final IconData icon;
  final String label;
  final String semantic;
  final VoidCallback onTap;
  final Color color;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    Widget i = Icon(icon,
        size: 34, color: color, shadows: const <Shadow>[Shadow(blurRadius: 8)]);
    if (mirror) i = Transform.flip(flipX: true, child: i);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        button: true,
        label: semantic,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: Column(children: <Widget>[
            i,
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({required this.text, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Text(text, style: const TextStyle(color: Colors.white70)),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
      ]),
    );
  }
}
