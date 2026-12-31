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

/// Local-only test/preview media flag (`--dart-define=USTANOMI_LOCAL_SAMPLE_MEDIA=true`).
/// Production/real builds keep this false so real API/video behavior never changes.
const bool kLocalSampleMedia =
    bool.fromEnvironment('USTANOMI_LOCAL_SAMPLE_MEDIA');

final Provider<bool> localSampleMediaProvider =
    Provider<bool>((Ref ref) => kLocalSampleMedia);

/// Local-only synthetic following feed sample (`UST-150 012` dolu takip durumu).
const String kLocalFollowingSampleId = 'sample_following_012';
const FeedVideo kLocalFollowingSamplePost = FeedVideo(
  id: kLocalFollowingSampleId,
  videoUrl: '',
  proName: 'Emre Yılmaz',
  handle: 'emre_marangoz',
  category: 'Marangoz',
  caption: 'Atölyede son rötuşlar #dolapmontajı #marangoz',
  city: 'Selçuklu, Konya',
  rating: 4.9,
  likesCount: 412,
  commentsCount: 28,
  verifiedKyc: true,
  proUserId: 101,
);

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
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool isLoggedIn =
        ref.watch(authControllerProvider.select((AuthState a) => a.isLoggedIn));
    final bool needsLogin =
        _scope == FeedScope.following && !isLoggedIn && !localSample;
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
                : (_scope == FeedScope.following && localSample && !isLoggedIn
                    ? const FeedPager(
                        videos: <FeedVideo>[kLocalFollowingSamplePost],
                        isFollowingTab: true,
                      )
                    : ScopeFeed(
                        key: ValueKey<FeedScope>(_scope), scope: _scope)),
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
              isFollowingTab: scope == FeedScope.following,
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
                      height: 3,
                      width: s == selected ? 32 : 0,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF6B21C),
                        borderRadius: BorderRadius.circular(2),
                      ),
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
      {super.key,
      required this.videos,
      this.initialIndex = 0,
      this.isFollowingTab = false,
      this.isGridViewer = false,
      this.onNearEnd});
  final List<FeedVideo> videos;
  final int initialIndex;
  final bool isFollowingTab;
  final bool isGridViewer;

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
          isFollowingTab: widget.isFollowingTab,
          isGridViewer: widget.isGridViewer,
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
    this.isFollowingTab = false,
    this.isGridViewer = false,
    this.onRetry,
  });

  final FeedVideo video;
  final VideoPlayerController? controller;
  final bool muted;
  final bool isFollowingTab;
  final bool isGridViewer;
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

  /// The rail's "⋯": UST-150 Ekran 013 ("Diğer işlemler") sheet.
  /// Opens on the root navigator so it covers the tab bar.
  Future<void> _showMore({
    required bool own,
    required bool saved,
    required bool giftsVisible,
    required PostGiftLevel? giftLevel,
  }) async {
    final FeedVideo v = widget.video;
    final bool muted = widget.muted;
    final ThemeData rootTheme =
        Theme.of(Navigator.of(context, rootNavigator: true).context);
    final UstanomiColors c =
        rootTheme.extension<UstanomiColors>() ?? context.colors;
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: c.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) => Theme(
        data: rootTheme,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Diğer işlemler',
                  style:
                      Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${v.proName} — ${v.category.toLowerCase()} paylaşımı.',
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                _MoreTile(
                  value: 'save',
                  icon: saved ? Icons.star_rounded : Icons.star_border_rounded,
                  iconColor: saved ? c.cta : c.amberText,
                  title: saved ? 'Kaydedildi' : 'Kaydet',
                  subtitle: 'Koleksiyonuma ekle',
                ),
                Divider(height: 1, color: c.borderSubtle),
                _MoreTile(
                  value: 'share',
                  icon: Icons.share_outlined,
                  iconColor: c.amberText,
                  title: 'Paylaş',
                ),
                Divider(height: 1, color: c.borderSubtle),
                _MoreTile(
                  value: 'not_interested',
                  icon: Icons.visibility_off_outlined,
                  iconColor: c.amberText,
                  title: 'İlgilenmiyorum',
                ),
                if (giftsVisible) ...<Widget>[
                  Divider(height: 1, color: c.borderSubtle),
                  _MoreTile(
                    value: 'gift',
                    icon: giftLevel == null
                        ? Icons.card_giftcard_outlined
                        : Icons.card_giftcard_rounded,
                    iconColor: c.amberText,
                    title: 'Hediye',
                    subtitle: giftLevel == null
                        ? 'Hediye seçenekleri'
                        : '${giftLevel.label} seviye',
                  ),
                ],
                Divider(height: 1, color: c.borderSubtle),
                _MoreTile(
                  value: 'mute',
                  icon: muted ? Icons.volume_up : Icons.volume_off,
                  iconColor: c.amberText,
                  title: muted ? 'Sesi aç' : 'Sesi kapat',
                ),
                // Own posts get edit / delete instead of report.
                if (own) ...<Widget>[
                  Divider(height: 1, color: c.borderSubtle),
                  _MoreTile(
                    value: 'edit',
                    icon: Icons.edit_outlined,
                    iconColor: c.amberText,
                    title: 'Düzenle',
                    subtitle: 'Başlık, açıklama ve başlangıç fiyatı',
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  _MoreTile(
                    value: 'delete',
                    icon: Icons.delete_outline,
                    title: 'Sil',
                    color: c.accentCoral,
                  ),
                ] else ...<Widget>[
                  Divider(height: 1, color: c.borderSubtle),
                  _MoreTile(
                    value: 'report',
                    icon: Icons.flag_outlined,
                    title: 'Gönderiyi bildir',
                    color: c.accentCoral,
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('Kapat'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'save':
        if (!own && _needsLogin()) return;
        await _guard(ref.read(savedPostsProvider.notifier).toggle(v.id));
      case 'share':
        await showSharePostSheet(context, v);
      case 'not_interested':
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Bu tür paylaşımlar daha az gösterilecek.')),
        );
      case 'gift':
        if (!kGiftsEnabled) return;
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
    final bool giftsVisible = kGiftsEnabled && !isLocal;
    final bool useLocalSample = ref.watch(localSampleMediaProvider) &&
        (widget.video.id == demoFeed.first.id ||
            widget.video.id == kLocalFollowingSampleId);
    final VideoPlayerController? c = useLocalSample ? null : widget.controller;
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
                        if (useLocalSample)
                          DecoratedBox(
                            decoration:
                                const BoxDecoration(color: Color(0xFF15120E)),
                            child: Align(
                              alignment: const Alignment(0, -0.58),
                              child: SizedBox(
                                width: double.infinity,
                                height:
                                    MediaQuery.sizeOf(context).height * 0.56,
                                child: ShaderMask(
                                  shaderCallback: (Rect bounds) =>
                                      const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: <double>[0.0, 0.72, 1.0],
                                    colors: <Color>[
                                      Colors.white,
                                      Colors.white,
                                      Colors.transparent,
                                    ],
                                  ).createShader(bounds),
                                  blendMode: BlendMode.dstIn,
                                  child: Image.asset(
                                    'assets/brand/ustanomi_hero_marangoz.png',
                                    key: const Key('feed-local-sample-media'),
                                    fit: BoxFit.cover,
                                    alignment: const Alignment(-0.08, -0.15),
                                  ),
                                ),
                              ),
                            ),
                          )
                        else if (v.posterUrl != null)
                          PosterImage(
                              url: v.posterUrl,
                              fallback: const ColoredBox(color: Colors.black)),
                        if (!useLocalSample)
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
                                : const CircularProgressIndicator(
                                    strokeWidth: 2),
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
                Expanded(
                    child: _VideoInfo(
                  video: v,
                  own: own,
                  isFollowingTab: widget.isFollowingTab,
                  isGridViewer: widget.isGridViewer,
                )),
                const SizedBox(width: 8),
                _ActionRail(
                  video: v,
                  own: own,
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
                      : () => showCommentsSheet(context, v.id,
                          isOwner: own,
                          subtitle: v.title.isNotEmpty ? v.title : v.category),
                  onSave: isLocal
                      ? null
                      : () {
                          if (_needsLogin()) return;
                          _guard(ref
                              .read(savedPostsProvider.notifier)
                              .toggle(v.id));
                        },
                  onShare: () => showSharePostSheet(context, v),
                  onMore: () => _showMore(
                      own: own,
                      saved: saved,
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

/// UST-150 Ekran 020 (`Gönderiyi paylaş`) sheet: shares only public post URL
/// and pro attribution — never private quote request text or home address.
Future<void> showSharePostSheet(BuildContext context, FeedVideo v) {
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  final String shareUrl = 'https://ustanomi.com/p/${v.id}';
  final String proInitial =
      v.proName.trim().isEmpty ? 'U' : v.proName.trim()[0].toUpperCase();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheetContext) => Theme(
      data: rootTheme,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: c.textPrimary),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Gönderiyi paylaş',
                  style:
                      Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Bir bağlantı veya konuşma seç.',
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: CircleAvatar(
                    backgroundColor: c.bgElevated,
                    child: Text(
                      proInitial,
                      style: TextStyle(
                          color: c.textPrimary, fontWeight: FontWeight.w700),
                    ),
                  ),
                  title: Text(
                    v.proName,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: c.textPrimary),
                  ),
                  subtitle: Text(
                    v.category,
                    style: TextStyle(color: c.textMuted),
                  ),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    SharePlus.instance.share(
                      ShareParams(
                        text:
                            '${v.proName} (@${v.handle}) • ${v.caption}\n$shareUrl',
                      ),
                    );
                  },
                ),
                Divider(height: 1, color: c.borderSubtle),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(Icons.share_outlined, color: c.amberText),
                  title: Text(
                    'Bağlantıyı kopyala',
                    style: TextStyle(
                        fontWeight: FontWeight.w600, color: c.textPrimary),
                  ),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: shareUrl));
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Bağlantı kopyalandı.')),
                      );
                    }
                  },
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('Vazgeç'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// One row of the feed's "⋯" sheet; pops the sheet with [value].
class _MoreTile extends StatelessWidget {
  const _MoreTile({
    required this.value,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.iconColor,
  });

  final String value;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon, color: color ?? iconColor),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: color ?? context.colors.textPrimary,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle!,
                style: TextStyle(color: context.colors.textMuted)),
        trailing: Icon(Icons.chevron_right_rounded,
            size: 20, color: context.colors.textMuted),
        onTap: () => Navigator.of(context).pop(value),
      );
}

class _VideoInfo extends ConsumerWidget {
  const _VideoInfo({
    required this.video,
    required this.own,
    this.isFollowingTab = false,
    this.isGridViewer = false,
  });
  final FeedVideo video;

  /// The signed-in user's own video: no follow badge.
  final bool own;
  final bool isFollowingTab;
  final bool isGridViewer;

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
          Flexible(
            child: InkWell(
              onTap: canOpenProfile ? openProfile : null,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: Text(
                video.proName.isNotEmpty ? video.proName : '@${video.handle}',
                overflow: TextOverflow.ellipsis,
                style: t.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (video.verifiedKyc) ...<Widget>[
            const SizedBox(width: 6),
            const Icon(Icons.verified, size: 17, color: Color(0xFF2E8BFF)),
          ],
          if (video.rating > 0) ...<Widget>[
            const SizedBox(width: 8),
            const Icon(Icons.star_rounded,
                size: 16, color: UstanomiTokens.accentAmber),
            Text(video.rating.toStringAsFixed(1),
                style: t.labelMedium?.copyWith(color: Colors.white)),
          ],
        ]),
        if (video.handle.isNotEmpty) ...<Widget>[
          const SizedBox(height: 2),
          InkWell(
            onTap: canOpenProfile ? openProfile : null,
            child: Text(
              '@${video.handle}',
              style: t.labelMedium?.copyWith(color: Colors.white70),
            ),
          ),
        ],
        const SizedBox(height: 6),
        LinkedText(video.caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium?.copyWith(color: Colors.white)),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            const Icon(Icons.pin_drop_outlined,
                size: 15, color: Colors.white70),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${video.city} · ${video.category}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.labelMedium?.copyWith(color: Colors.white70),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Not on your own post or on unverified/non-pro posts (server rejects).
        if (isGridViewer && canOpenProfile)
          FilledButton(
            onPressed: openProfile,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: const Color(0xFFF6B21C),
              foregroundColor: const Color(0xFF1C1710),
              shape: const StadiumBorder(),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            child: const Text('Ustayı gör'),
          )
        else if (isFollowingTab && canOpenProfile)
          FilledButton(
            onPressed: openProfile,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: const Color(0xFFF6B21C),
              foregroundColor: const Color(0xFF1C1710),
              shape: const StadiumBorder(),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            child: const Text('Profili incele'),
          )
        else if (!own && video.verifiedKyc)
          FilledButton(
            onPressed: () => startQuoteFlow(
              context,
              loggedIn: ref.read(authControllerProvider).isLoggedIn,
              serviceTitle: '${video.category} – ${video.proName}',
              category: video.category,
              city: video.city,
              // Direct hire: server items carry the owner's id, demo ones do not.
              proUserId: video.proUserId,
              handle: video.handle,
              proName: video.proName,
              postId: int.tryParse(video.id),
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: const Color(0xFFF6B21C),
              foregroundColor: const Color(0xFF1C1710),
              shape: const StadiumBorder(),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            child: const Text('Teklif al'),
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
    required this.video,
    required this.own,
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

  final FeedVideo video;
  final bool own;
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
    final bool canOpenProfile =
        video.handle.isNotEmpty && !video.id.startsWith('local_');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (canOpenProfile) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                InkWell(
                  onTap: () => context.push('/pro/${video.handle}',
                      extra: 'pro-avatar-${video.id}'),
                  customBorder: const CircleBorder(),
                  child: Hero(
                    tag: 'pro-avatar-${video.id}',
                    child: CircleAvatar(
                      radius: 21,
                      backgroundColor: const Color(0xFFF6B21C),
                      child: Text(
                        video.proName.isEmpty
                            ? '?'
                            : video.proName.characters.first,
                        style: const TextStyle(
                            color: Color(0xFF1C1710),
                            fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                if (video.verifiedKyc)
                  const Positioned(
                    right: -2,
                    bottom: -2,
                    child: Icon(Icons.verified,
                        size: 16, color: Color(0xFF2E8BFF)),
                  ),
                if (video.proUserId != null && !own)
                  Positioned(
                    left: -10,
                    bottom: -10,
                    child: FollowBadge(proUserId: video.proUserId!),
                  ),
              ],
            ),
          ),
        ],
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
            icon: saved ? Icons.star_rounded : Icons.star_border_rounded,
            color: saved ? const Color(0xFFF6B21C) : Colors.white,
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
          circleBackdrop: true,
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
    this.circleBackdrop = false,
    this.count,
  });

  final IconData icon;
  final String label;
  final String semantic;
  final VoidCallback onTap;
  final Color color;
  final bool mirror;
  final bool circleBackdrop;

  /// When set, shown as an animated compact number instead of [label].
  final int? count;

  @override
  Widget build(BuildContext context) {
    Widget i = Icon(icon,
        size: circleBackdrop ? 22 : 30,
        color: color,
        shadows: circleBackdrop ? null : const <Shadow>[Shadow(blurRadius: 8)]);
    if (mirror) i = Transform.flip(flipX: true, child: i);
    // Pops when the icon flips (liked / saved), not on first build.
    i = PopOnChange(trigger: icon, child: i);
    if (circleBackdrop) {
      i = Container(
        width: 40,
        height: 40,
        decoration: const BoxDecoration(
          color: Color(0x731C1710),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: i,
      );
    }
    const TextStyle labelStyle = TextStyle(
        color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: semantic,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                i,
                if (!circleBackdrop) ...<Widget>[
                  const SizedBox(height: 2),
                  if (count != null)
                    AnimatedCount(
                        value: count!,
                        format: formatCompactCount,
                        style: labelStyle)
                  else
                    Text(label, style: labelStyle),
                ],
              ],
            ),
          ),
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
