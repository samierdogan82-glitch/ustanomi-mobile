import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../moderation/report_sheet.dart';
import '../auth/auth_controller.dart';
import '../gifts/post_gifts.dart';
import '../social/comments_sheet.dart';
import '../social/linked_text.dart';
import '../social/own_posts.dart';
import '../social/social_controller.dart';
import '../social/social_repository.dart';
import '../../core/network/api_client.dart';
import 'package:go_router/go_router.dart';
import '../../app/motion.dart';
import 'feed_models.dart';
import 'like_burst.dart';
import 'photo_carousel.dart';
import 'poster_image.dart';
import 'feed_repository.dart';
import 'video_pool.dart';

/// Videos left before the end of the loaded list when the next page is fetched.
const int kFeedPrefetchThreshold = 3;

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  FeedScope _scope = FeedScope.forYou;

  /// Tapping the open tab again refreshes it, as on TikTok.
  void _select(FeedScope scope) {
    if (scope == _scope) {
      ref.invalidate(remoteFeedProvider(scope));
    } else {
      setState(() => _scope = scope);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool needsLogin = _scope == FeedScope.following &&
        !ref.watch(
            authControllerProvider.select((AuthState a) => a.isLoggedIn));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(children: <Widget>[
          Positioned.fill(
            child: needsLogin
                ? FeedMessage(
                    text: 'Takip ettiğin uzmanların videolarını görmek için '
                        'giriş yap.',
                    actionLabel: 'Giriş yap',
                    onAction: () => context.push('/login'),
                  )
                : ScopeFeed(key: ValueKey<FeedScope>(_scope), scope: _scope),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Center(
                child: FeedScopeTabs(selected: _scope, onSelect: _select),
              ),
            ),
          ),
          // Unread counts live in the "Gelen kutusu" tab; here search wins.
          Positioned(
            top: 0,
            right: 4,
            child: SafeArea(
              child: IconButton(
                tooltip: 'Ara',
                onPressed: () => context.go('/explore'),
                icon: const Icon(Icons.search,
                    color: Colors.white,
                    shadows: <Shadow>[Shadow(blurRadius: 8)]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One tab's list: loading / error / empty states and the paged pager.
class ScopeFeed extends ConsumerWidget {
  const ScopeFeed({super.key, required this.scope});
  final FeedScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<FeedVideo>> feed = ref.watch(feedProvider(scope));
    return feed.when(
      data: (List<FeedVideo> videos) => videos.isEmpty
          ? (scope == FeedScope.following
              ? FeedMessage(
                  text: 'Henüz kimseyi takip etmiyorsun.\n'
                      'Beğendiğin uzmanları takip et, videoları burada çıksın.',
                  actionLabel: 'Keşfet\'te uzman bul',
                  onAction: () => context.go('/explore'),
                )
              : const FeedMessage(text: 'Henüz video yok.'))
          : FeedPager(
              videos: videos,
              onNearEnd: () =>
                  ref.read(remoteFeedProvider(scope).notifier).loadMore(),
            ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, _) => FeedMessage(
        text: 'Akış yüklenemedi.',
        actionLabel: 'Tekrar dene',
        onAction: () => ref.invalidate(remoteFeedProvider(scope)),
      ),
    );
  }
}

/// Asks the server which of [videos] the signed-in user already liked /
/// saved and which authors they follow, so the buttons start in the right
/// state. Shared by the vertical pager and the home cards. Failures are
/// silent: counts fall back to the server numbers, toggles still work.
Future<void> hydrateSocialState(WidgetRef ref, List<FeedVideo> videos) async {
  if (!ref.read(authControllerProvider).isLoggedIn) return;
  final List<String> ids =
      videos.map((FeedVideo v) => v.id).toList(growable: false);
  try {
    final SocialState st = await ref.read(socialRepositoryProvider).state(ids);
    if (!ref.context.mounted) return;
    ref.read(likedPostsProvider.notifier).hydrate(ids, st.liked);
    ref.read(savedPostsProvider.notifier).hydrate(ids, st.saved);
    // Authors on these pages: the ones followed lose the + badge.
    final Set<String> authors = <String>{
      for (final FeedVideo v in videos)
        if (v.proUserId != null) '${v.proUserId}'
    };
    ref
        .read(followedProsProvider.notifier)
        .hydrate(authors, <String>{for (final int id in st.following) '$id'});
  } on ApiException {
    // Counts fall back to the server numbers; toggles still work.
  }
}

/// "Takip | Senin için" switch over the video, TikTok style.
class FeedScopeTabs extends StatelessWidget {
  const FeedScopeTabs(
      {super.key, required this.selected, required this.onSelect});
  final FeedScope selected;
  final ValueChanged<FeedScope> onSelect;

  static const Map<FeedScope, String> labels = <FeedScope, String>{
    FeedScope.following: 'Takip',
    FeedScope.forYou: 'Senin için',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final FeedScope s in labels.keys)
            Semantics(
              button: true,
              selected: s == selected,
              child: GestureDetector(
                onTap: () => onSelect(s),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child:
                      Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                    Text(
                      labels[s]!,
                      style: TextStyle(
                        color: s == selected ? Colors.white : Colors.white60,
                        fontSize: 16,
                        fontWeight:
                            s == selected ? FontWeight.w800 : FontWeight.w600,
                        shadows: const <Shadow>[Shadow(blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 2,
                      width: s == selected ? 24 : 0,
                      color: Colors.white,
                    ),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Vertical full-screen video pager; also used for a pro's videos and saved items.
class FeedPager extends ConsumerStatefulWidget {
  const FeedPager(
      {super.key, required this.videos, this.initialIndex = 0, this.onNearEnd});
  final List<FeedVideo> videos;
  final int initialIndex;

  /// Called when the user is within [kFeedPrefetchThreshold] videos of the
  /// end, so the owner can append the next page.
  final VoidCallback? onNearEnd;

  @override
  ConsumerState<FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends ConsumerState<FeedPager>
    with WidgetsBindingObserver {
  late final VideoPool _pool = VideoPool(widget.videos);
  late final PageController _page =
      PageController(initialPage: widget.initialIndex);

  /// Turns a video that stays on screen into a view (see [ViewWatch]).
  /// Read once: the last watch is reported from dispose(), where `ref` must
  /// not be used any more.
  late final ViewRecorder _recorder;
  late final ViewWatch _views = ViewWatch((String id) => _recorder.record(id),
      onWatched: (String id, Duration d) => _recorder.recordWatch(id, d));

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(viewRecorderProvider);
    WidgetsBinding.instance.addObserver(this);
    _pool.focus(widget.initialIndex);
    _showView(widget.initialIndex);
    Future<void>.microtask(_hydrate);
  }

  void _showView(int i) =>
      _views.show(i < widget.videos.length ? widget.videos[i].id : null);

  void _setVisible(bool visible) {
    _pool.setActive(visible);
    _views.setVisible(visible);
  }

  /// Ask the server which of these videos I already liked / saved.
  Future<void> _hydrate() async {
    if (!mounted) return;
    await hydrateSocialState(ref, widget.videos);
  }

  @override
  void didUpdateWidget(covariant FeedPager old) {
    super.didUpdateWidget(old);
    // A fresh upload lands on top: show it right away.
    final bool newTop = widget.videos.isNotEmpty &&
        (old.videos.isEmpty || widget.videos.first.id != old.videos.first.id);
    _pool.updateVideos(widget.videos, focusIndex: newTop ? 0 : null);
    if (newTop && _page.hasClients) _page.jumpToPage(0);
    if (!identical(old.videos, widget.videos)) _hydrate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setVisible(state == AppLifecycleState.resumed);
  }

  /// IndexedStack tabs stay mounted; TickerMode turns false when this tab is hidden.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setVisible(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _views.dispose();
    _page.dispose();
    _pool.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      DarkSurface(child: Builder(builder: _dark));

  Widget _dark(BuildContext context) {
    return ListenableBuilder(
      listenable: _pool,
      builder: (BuildContext context, _) => PageView.builder(
        controller: _page,
        scrollDirection: Axis.vertical,
        itemCount: widget.videos.length,
        onPageChanged: (int i) {
          _pool.focus(i);
          _showView(i);
          if (i >= widget.videos.length - kFeedPrefetchThreshold) {
            widget.onNearEnd?.call();
          }
        },
        itemBuilder: (BuildContext context, int i) => FeedVideoPage(
          video: widget.videos[i],
          controller: _pool.controllerFor(i),
          muted: _pool.muted,
          onTogglePlay: _pool.togglePlay,
          onToggleMute: _pool.toggleMute,
          onRetry: () => _pool.retry(i),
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
    this.onRetry,
  });

  final FeedVideo video;
  final VideoPlayerController? controller;
  final bool muted;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleMute;

  /// Reloads a clip whose controller failed (network hiccup).
  final VoidCallback? onRetry;

  @override
  ConsumerState<FeedVideoPage> createState() => _FeedVideoPageState();
}

class _FeedVideoPageState extends ConsumerState<FeedVideoPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _heart = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  /// With a server, liking / saving needs an account: send guests to sign in
  /// instead of showing them the 401 text. Demo mode keeps working as is.
  bool _needsLogin() {
    final bool guest = ref.read(apiClientProvider).isConfigured &&
        !ref.read(authControllerProvider).isLoggedIn;
    if (guest) context.push('/login');
    return guest;
  }

  void _doubleTapLike() {
    if (_needsLogin()) return;
    HapticFeedback.lightImpact();
    _heart.forward(from: 0);
    _guard(
        ref.read(likedPostsProvider.notifier).set(widget.video.id, on: true));
  }

  /// Runs a social call; local-only videos and failures surface as a snackbar.
  Future<void> _guard(Future<void> call) async {
    try {
      await call;
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// The rail's "⋯": the rarely used actions, so the rail stays at five.
  /// Opens on the root navigator so it covers the tab bar.
  Future<void> _showMore({
    required bool own,
    required bool giftsVisible,
    required PostGiftLevel? giftLevel,
  }) async {
    final FeedVideo v = widget.video;
    final bool muted = widget.muted;
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          if (giftsVisible)
            _MoreTile(
              value: 'gift',
              icon: giftLevel == null
                  ? Icons.card_giftcard_outlined
                  : Icons.card_giftcard_rounded,
              title: 'Hediye',
              subtitle: giftLevel == null ? null : '${giftLevel.label} seviye',
            ),
          _MoreTile(
            value: 'mute',
            icon: muted ? Icons.volume_up : Icons.volume_off,
            title: muted ? 'Sesi aç' : 'Sesi kapat',
          ),
          // Own posts get edit / delete instead of report.
          if (own) ...<Widget>[
            const _MoreTile(
              value: 'edit',
              icon: Icons.edit_outlined,
              title: 'Düzenle',
              subtitle: 'Başlık, açıklama ve başlangıç fiyatı',
            ),
            _MoreTile(
              value: 'delete',
              icon: Icons.delete_outline,
              title: 'Sil',
              color: context.colors.accentCoral,
            ),
          ] else
            const _MoreTile(
              value: 'report',
              icon: Icons.flag_outlined,
              title: 'Şikâyet et',
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'gift':
        if (!own && _needsLogin()) return;
        await showGiftSheet(context, v);
      case 'mute':
        widget.onToggleMute();
      case 'edit':
        await showEditPostSheet(context, ref, v);
      case 'delete':
        await confirmDeletePost(context, ref, v);
      case 'report':
        await showReportSheet(context,
            targetType: 'TALENT_POST', targetId: v.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final FeedVideo v = widget.video;
    final bool liked = ref
        .watch(likedPostsProvider.select((Set<String> s) => s.contains(v.id)));
    final bool saved = ref
        .watch(savedPostsProvider.select((Set<String> s) => s.contains(v.id)));
    final int likes =
        ref.read(likedPostsProvider.notifier).adjust(v.id, v.likesCount);
    final int comments = v.commentsCount +
        ref.watch(
            commentDeltasProvider.select((Map<String, int> m) => m[v.id] ?? 0));
    final bool isLocal = v.id.startsWith('local_');
    final bool own = isOwnPost(
        v, ref.watch(authControllerProvider.select((AuthState a) => a.user)));
    // Gift level: the server's, or derived from likes in the demo.
    final PostGiftLevel? giftLevel = postGiftLevelFromCode(v.giftLevel) ??
        (ref.watch(apiClientProvider).isConfigured
            ? null
            : postGiftLevelFor(
                likes: v.likesCount, jobs: 0, verified: v.verifiedKyc));
    final bool giftsVisible = ref.watch(giftsVisibleProvider) && !isLocal;
    final VideoPlayerController? c = widget.controller;
    final bool ready = c != null && c.value.isInitialized;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Semantics(
          label: v.isPhoto
              ? 'Fotoğraf gönderisi'
              : (ready && c.value.isPlaying
                  ? 'Videoyu duraklat'
                  : 'Videoyu oynat'),
          button: !v.isPhoto,
          onTap: v.isPhoto ? null : widget.onTogglePlay,
          child: GestureDetector(
            onTap: widget.onTogglePlay,
            onDoubleTap: _doubleTapLike,
            child: v.isPhoto
                ? PhotoCarousel(photos: v.photos)
                : ready
                    ? FittedBox(
                        fit: BoxFit.cover,
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: c.value.size.width,
                          height: c.value.size.height,
                          child: VideoPlayer(c),
                        ),
                      )
                    : Stack(fit: StackFit.expand, children: <Widget>[
                        if (v.posterUrl != null)
                          PosterImage(
                              url: v.posterUrl,
                              fallback: const ColoredBox(color: Colors.black)),
                        Center(
                          child: c != null && c.value.hasError
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const Icon(Icons.wifi_off,
                                        color: Colors.white54, size: 48),
                                    const SizedBox(height: 8),
                                    const Text('Video yüklenemedi.',
                                        style:
                                            TextStyle(color: Colors.white70)),
                                    if (widget.onRetry != null)
                                      TextButton.icon(
                                        onPressed: widget.onRetry,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Tekrar dene'),
                                        style: TextButton.styleFrom(
                                            foregroundColor: Colors.white),
                                      ),
                                  ],
                                )
                              : const CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ]),
          ),
        ),
        if (ready && !c.value.isPlaying)
          const IgnorePointer(
            child: Center(
                child: Icon(Icons.play_arrow_rounded,
                    size: 84, color: Colors.white70)),
          ),
        Center(child: LikeBurst(animation: _heart)),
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
                Expanded(child: _VideoInfo(video: v, own: own)),
                const SizedBox(width: 8),
                _ActionRail(
                  liked: liked,
                  likes: likes,
                  saved: saved,
                  comments: comments,
                  onLike: () {
                    if (_needsLogin()) return;
                    HapticFeedback.selectionClick();
                    _guard(ref.read(likedPostsProvider.notifier).toggle(v.id));
                  },
                  onComment: isLocal
                      ? null
                      : () => showCommentsSheet(context, v.id, isOwner: own),
                  onSave: isLocal
                      ? null
                      : () {
                          if (_needsLogin()) return;
                          _guard(ref
                              .read(savedPostsProvider.notifier)
                              .toggle(v.id));
                        },
                  onShare: () => SharePlus.instance.share(
                    ShareParams(
                        text:
                            '${v.proName} (@${v.handle}) • ${v.caption}\nUstanomi'),
                  ),
                  onMore: () => _showMore(
                      own: own,
                      giftsVisible: giftsVisible,
                      giftLevel: giftLevel),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One row of the feed's "⋯" sheet; pops the sheet with [value].
class _MoreTile extends StatelessWidget {
  const _MoreTile({
    required this.value,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
  });

  final String value;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: color),
        title:
            Text(title, style: color == null ? null : TextStyle(color: color)),
        subtitle: subtitle == null ? null : Text(subtitle!),
        onTap: () => Navigator.of(context).pop(value),
      );
}

class _VideoInfo extends ConsumerWidget {
  const _VideoInfo({required this.video, required this.own});
  final FeedVideo video;

  /// The signed-in user's own video: no follow badge.
  final bool own;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme t = Theme.of(context).textTheme;
    final bool canOpenProfile =
        video.handle.isNotEmpty && !video.id.startsWith('local_');
    // The hero tag is per video: the same pro can appear on adjacent pages.
    void openProfile() =>
        context.push('/pro/${video.handle}', extra: 'pro-avatar-${video.id}');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(children: <Widget>[
          if (canOpenProfile) ...<Widget>[
            // Known web-preview limitation: over the <video> platform view some
            // overlay taps are not delivered. iOS/Android render video as a
            // texture, where this works (see test/app_nav_test.dart).
            Stack(clipBehavior: Clip.none, children: <Widget>[
              InkWell(
                onTap: openProfile,
                customBorder: const CircleBorder(),
                child: Hero(
                  tag: 'pro-avatar-${video.id}',
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: UstanomiTokens.accentAmber,
                    child: Text(
                      video.proName.isEmpty
                          ? '?'
                          : video.proName.characters.first,
                      style: const TextStyle(
                          color: UstanomiTokens.bgPrimary,
                          fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ),
              if (video.proUserId != null && !own)
                Positioned(
                  right: -12,
                  bottom: -12,
                  child: FollowBadge(proUserId: video.proUserId!),
                ),
            ]),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: InkWell(
              onTap: canOpenProfile ? openProfile : null,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: Text('@${video.handle}',
                  overflow: TextOverflow.ellipsis,
                  style: t.titleMedium?.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ),
          if (video.verifiedKyc) ...<Widget>[
            const SizedBox(width: 4),
            const Icon(Icons.verified,
                size: 16, color: UstanomiTokens.verified),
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
        LinkedText(video.caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium?.copyWith(color: Colors.white)),
        const SizedBox(height: 10),
        // Not on your own post: you cannot hire yourself.
        if (!own)
          FilledButton.icon(
            onPressed: () => startQuoteFlow(
              context,
              loggedIn: ref.read(authControllerProvider).isLoggedIn,
              serviceTitle: '${video.category} – ${video.proName}',
              category: video.category,
              city: video.city,
              // Direct hire: server items carry the owner's id, demo ones do not.
              proUserId: video.proUserId,
              handle: video.handle,
              postId: int.tryParse(video.id),
            ),
            icon: const Icon(Icons.handshake_outlined, size: 18),
            label: const Text('Teklif al'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              backgroundColor: UstanomiTokens.accentAmber,
              foregroundColor: UstanomiTokens.bgPrimary,
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
      ],
    );
  }
}

/// TikTok's + on the author's avatar: one tap follows. Shown until followed;
/// a signed-out tap goes to sign-in.
class FollowBadge extends ConsumerWidget {
  const FollowBadge({super.key, required this.proUserId});
  final int proUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String id = '$proUserId';
    final bool followed = ref
        .watch(followedProsProvider.select((Set<String> s) => s.contains(id)));
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (Widget child, Animation<double> a) =>
          ScaleTransition(scale: a, child: child),
      child: followed
          ? const SizedBox.shrink(key: ValueKey<bool>(true))
          : Semantics(
              key: const ValueKey<bool>(false),
              button: true,
              label: 'Takip et',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  if (!ref.read(authControllerProvider).isLoggedIn) {
                    context.push('/login');
                    return;
                  }
                  HapticFeedback.selectionClick();
                  try {
                    await ref
                        .read(followedProsProvider.notifier)
                        .set(id, on: true);
                  } on ApiException catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(e.message)));
                    }
                  }
                },
                // 6 px padding: a 30 px hit area around the 18 px dot.
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: UstanomiTokens.accentCoral,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: const Icon(Icons.add, size: 12, color: Colors.white),
                  ),
                ),
              ),
            ),
    );
  }
}

class _ActionRail extends StatelessWidget {
  const _ActionRail({
    required this.liked,
    required this.likes,
    required this.saved,
    required this.comments,
    required this.onLike,
    required this.onShare,
    required this.onMore,
    this.onComment,
    this.onSave,
  });

  final bool liked;
  final int likes;
  final bool saved;
  final int comments;
  final VoidCallback? onComment;
  final VoidCallback? onSave;
  final VoidCallback onLike;
  final VoidCallback onShare;

  /// Opens the sheet with gift, sound and report (own post: edit / delete).
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _RailButton(
          icon: liked ? Icons.favorite : Icons.favorite_border,
          color: liked ? UstanomiTokens.accentCoral : Colors.white,
          label: '',
          count: likes,
          semantic: liked ? 'Beğeniyi kaldır' : 'Beğen',
          onTap: onLike,
        ),
        if (onComment != null)
          _RailButton(
            icon: Icons.mode_comment_outlined,
            label: '',
            count: comments,
            semantic: 'Yorumlar',
            onTap: onComment!,
          ),
        if (onSave != null)
          _RailButton(
            icon: saved ? Icons.bookmark : Icons.bookmark_border,
            color: saved ? UstanomiTokens.accentAmber : Colors.white,
            label: saved ? 'Kaydedildi' : 'Kaydet',
            semantic: saved ? 'Kaydedilenlerden çıkar' : 'Kaydet',
            onTap: onSave!,
          ),
        _RailButton(
            icon: Icons.reply,
            label: 'Paylaş',
            semantic: 'Paylaş',
            onTap: onShare,
            mirror: true),
        _RailButton(
          icon: Icons.more_horiz,
          label: 'Diğer',
          semantic: 'Diğer seçenekler',
          onTap: onMore,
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
    this.count,
  });

  final IconData icon;
  final String label;
  final String semantic;
  final VoidCallback onTap;
  final Color color;
  final bool mirror;

  /// When set, shown as an animated compact number instead of [label].
  final int? count;

  @override
  Widget build(BuildContext context) {
    Widget i = Icon(icon,
        size: 34, color: color, shadows: const <Shadow>[Shadow(blurRadius: 8)]);
    if (mirror) i = Transform.flip(flipX: true, child: i);
    // Pops when the icon flips (liked / saved), not on first build.
    i = PopOnChange(trigger: icon, child: i);
    const TextStyle labelStyle = TextStyle(
        color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        button: true,
        label: semantic,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: Column(children: <Widget>[
            // Touch target: never narrower than 48.
            const SizedBox(width: 48),
            i,
            const SizedBox(height: 2),
            if (count != null)
              AnimatedCount(
                  value: count!, format: formatCompactCount, style: labelStyle)
            else
              Text(label, style: labelStyle),
          ]),
        ),
      ),
    );
  }
}

class FeedMessage extends StatelessWidget {
  const FeedMessage(
      {super.key, required this.text, this.actionLabel, this.onAction});
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70)),
          if (onAction != null && actionLabel != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ]),
      ),
    );
  }
}
