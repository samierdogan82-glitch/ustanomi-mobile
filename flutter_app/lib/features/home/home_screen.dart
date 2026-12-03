import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand_mark.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../feed/feed_screen.dart';
import '../messages/inbox_badges.dart';
import '../stories/stories_bar.dart';
import '../stories/stories_repository.dart';
import 'post_card.dart';

/// The three views of the first tab. "Akış" is the default: a scrolling home
/// of stories, quick actions and post cards (what people expect a home page
/// to be); "Videolar" is the full-screen vertical player; "Takip" the videos
/// of the pros you follow.
enum HomeTab {
  akis('Akış'),
  videolar('Videolar'),
  takip('Takip');

  const HomeTab(this.label);
  final String label;
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.initialTab = HomeTab.akis});
  final HomeTab initialTab;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late HomeTab _tab = widget.initialTab;

  void _select(HomeTab t) {
    HapticFeedback.selectionClick();
    if (t == _tab) {
      // Tapping the open tab again refreshes it.
      switch (t) {
        case HomeTab.akis:
          ref.invalidate(remoteFeedProvider(FeedScope.forYou));
          ref.invalidate(storiesFeedProvider);
        case HomeTab.videolar:
          ref.invalidate(remoteFeedProvider(FeedScope.forYou));
        case HomeTab.takip:
          ref.invalidate(remoteFeedProvider(FeedScope.following));
      }
      return;
    }
    setState(() => _tab = t);
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = _tab != HomeTab.akis;
    final bool loggedIn =
        ref.watch(authControllerProvider.select((AuthState a) => a.isLoggedIn));
    final Widget body = switch (_tab) {
      HomeTab.akis => const _HomeFeed(),
      HomeTab.videolar => const ScopeFeed(
          key: ValueKey<FeedScope>(FeedScope.forYou), scope: FeedScope.forYou),
      HomeTab.takip => loggedIn
          ? const ScopeFeed(
              key: ValueKey<FeedScope>(FeedScope.following),
              scope: FeedScope.following)
          : FeedMessage(
              text: 'Takip ettiğin uzmanların paylaşımlarını görmek için '
                  'giriş yap.',
              actionLabel: 'Giriş yap',
              onAction: () => context.push('/login'),
            ),
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // Material: ink on the cards also when this screen is shown alone.
      child: Material(
        color: dark ? Colors.black : UstanomiTokens.bgPrimary,
        child: Stack(children: <Widget>[
          Positioned.fill(
            // The scrolling home leaves room for the fixed header; the video
            // player runs under it like a stage.
            child: dark
                ? body
                : Padding(
                    padding: EdgeInsets.only(
                        top: MediaQuery.paddingOf(context).top +
                            _HomeHeader.height),
                    child: body),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child:
                _HomeHeader(selected: _tab, onSelect: _select, overVideo: dark),
          ),
        ]),
      ),
    );
  }
}

/// Brand mark, the three tabs and the inbox badges in one fixed row.
class _HomeHeader extends StatelessWidget {
  const _HomeHeader(
      {required this.selected,
      required this.onSelect,
      required this.overVideo});
  final HomeTab selected;
  final ValueChanged<HomeTab> onSelect;

  /// Over the video player: translucent, white text with shadows.
  final bool overVideo;

  static const double height = 52;

  @override
  Widget build(BuildContext context) {
    const Color on = Colors.white;
    final Color off = overVideo ? Colors.white60 : UstanomiTokens.textMuted;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: overVideo
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0x99000000), Colors.transparent])
            : null,
        color: overVideo ? null : UstanomiTokens.bgPrimary,
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: height,
          child: Row(children: <Widget>[
            const SizedBox(width: UstanomiTokens.space4),
            Semantics(
              label: 'Ustanomi',
              child: const SizedBox(
                  width: 28,
                  height: 28,
                  child: CustomPaint(
                      painter: UstanomiMarkPainter(highlight: false))),
            ),
            Expanded(
              // Scales down on narrow phones instead of overflowing.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final HomeTab t in HomeTab.values)
                      Semantics(
                        button: true,
                        selected: t == selected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(t),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(t.label,
                                      style: TextStyle(
                                        color: t == selected ? on : off,
                                        fontSize: 16,
                                        fontWeight: t == selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        letterSpacing: -0.2,
                                        shadows: overVideo
                                            ? const <Shadow>[
                                                Shadow(blurRadius: 6)
                                              ]
                                            : null,
                                      )),
                                  const SizedBox(height: 4),
                                  AnimatedContainer(
                                    duration: Motion.of(context, Motion.fast),
                                    height: 2.5,
                                    width: t == selected ? 22 : 0,
                                    decoration: BoxDecoration(
                                      color: overVideo
                                          ? Colors.white
                                          : UstanomiTokens.accentAmber,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const InboxBadges(),
            const SizedBox(width: UstanomiTokens.space1),
          ]),
        ),
      ),
    );
  }
}

/// The scrolling home: stories, what you can do right now, then the posts.
class _HomeFeed extends ConsumerStatefulWidget {
  const _HomeFeed();

  @override
  ConsumerState<_HomeFeed> createState() => _HomeFeedState();
}

class _HomeFeedState extends ConsumerState<_HomeFeed> {
  List<String> _hydratedIds = const <String>[];

  Future<void> _refresh() {
    ref.invalidate(storiesFeedProvider);
    ref.invalidate(remoteFeedProvider(FeedScope.forYou));
    return ref.read(remoteFeedProvider(FeedScope.forYou).future);
  }

  void _hydrateOnce(List<FeedVideo> videos) {
    final List<String> ids = <String>[for (final FeedVideo v in videos) v.id];
    if (ids.length == _hydratedIds.length &&
        (ids.isEmpty || ids.first == _hydratedIds.first) &&
        ids.last == (_hydratedIds.isEmpty ? null : _hydratedIds.last)) {
      return;
    }
    _hydratedIds = ids;
    Future<void>.microtask(() {
      if (mounted) hydrateSocialState(ref, videos);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<FeedVideo>> feed =
        ref.watch(feedProvider(FeedScope.forYou));
    final List<FeedVideo>? videos = feed.value;
    if (videos != null && videos.isNotEmpty) _hydrateOnce(videos);
    return RefreshIndicator(
      onRefresh: _refresh,
      color: UstanomiTokens.accentAmber,
      backgroundColor: UstanomiTokens.bgElevated,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          const SliverToBoxAdapter(child: StoriesBar()),
          const SliverToBoxAdapter(child: QuickActions()),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(UstanomiTokens.space4,
                  UstanomiTokens.space4, UstanomiTokens.space4, 4),
              child: Text('Uzmanlardan',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: UstanomiTokens.textPrimary)),
            ),
          ),
          ...switch (feed) {
            AsyncValue<List<FeedVideo>>(hasValue: true, :final value)
                when value != null && value.isNotEmpty =>
              <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                      UstanomiTokens.space4, 8, UstanomiTokens.space4, 120),
                  sliver: SliverList.separated(
                    itemCount: value.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: UstanomiTokens.space4),
                    itemBuilder: (BuildContext context, int i) {
                      if (i >= value.length - kFeedPrefetchThreshold) {
                        // Not during build: the notifier may set state.
                        Future<void>.microtask(() => ref
                            .read(remoteFeedProvider(FeedScope.forYou).notifier)
                            .loadMore());
                      }
                      return EntranceAnimation(
                        index: i,
                        child:
                            PostCard(video: value[i], videos: value, index: i),
                      );
                    },
                  ),
                ),
              ],
            AsyncValue<List<FeedVideo>>(hasValue: true) => <Widget>[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Henüz paylaşım yok.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: UstanomiTokens.textMuted)),
                  ),
                ),
              ],
            AsyncValue<List<FeedVideo>>(hasError: true, :final error) =>
              <Widget>[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(children: <Widget>[
                      Text(userMessage(error),
                          textAlign: TextAlign.center,
                          style:
                              const TextStyle(color: UstanomiTokens.textMuted)),
                      TextButton(
                          onPressed: _refresh,
                          child: const Text('Tekrar dene')),
                    ]),
                  ),
                ),
              ],
            _ => <Widget>[
                const SliverToBoxAdapter(
                    child: Padding(
                        padding: EdgeInsets.all(0),
                        child: SkeletonList(count: 3, itemHeight: 320))),
              ],
          },
        ],
      ),
    );
  }
}

/// What this person most likely came to do, one tap away. Customers: ask for
/// quotes, find a pro, follow their jobs. Pros: open requests, their jobs,
/// a story.
class QuickActions extends ConsumerWidget {
  const QuickActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState auth = ref.watch(authControllerProvider);
    final List<_QuickAction> items = auth.isPro
        ? const <_QuickAction>[
            _QuickAction(Icons.assignment_outlined, 'Açık talepler',
                'Teklif ver', '/requests'),
            _QuickAction(
                Icons.handshake_outlined, 'İşlerim', 'Güvenli ödeme', '/jobs'),
            _QuickAction(Icons.amp_stories_outlined, 'Hikâye paylaş', '24 saat',
                '/stories/new'),
          ]
        : const <_QuickAction>[
            _QuickAction(Icons.add_task_rounded, 'Talep oluştur', 'Teklif al',
                '/requests/new'),
            _QuickAction(
                Icons.search_rounded, 'Uzman bul', 'Şehrinde', '/explore'),
            _QuickAction(Icons.verified_user_outlined, 'İşlerim',
                'Güvenli ödeme', '/jobs'),
          ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          UstanomiTokens.space4, 4, UstanomiTokens.space4, 0),
      child: Row(children: <Widget>[
        for (int i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: UstanomiTokens.space3),
          Expanded(child: _QuickActionCard(items[i])),
        ],
      ]),
    );
  }
}

class _QuickAction {
  const _QuickAction(this.icon, this.label, this.hint, this.route);
  final IconData icon;
  final String label;
  final String hint;
  final String route;
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard(this.a);
  final _QuickAction a;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${a.label}, ${a.hint}',
      child: Pressable(
        child: Material(
          color: UstanomiTokens.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
            side: const BorderSide(color: UstanomiTokens.borderSubtle),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
            onTap: () {
              HapticFeedback.selectionClick();
              a.route == '/explore' || a.route == '/requests'
                  ? context.go(a.route)
                  : context.push(a.route);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: UstanomiTokens.accentAmber.withValues(alpha: 0.16),
                    ),
                    child: Icon(a.icon,
                        size: 20, color: UstanomiTokens.accentAmber),
                  ),
                  const SizedBox(height: 10),
                  Text(a.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: UstanomiTokens.textPrimary)),
                  Text(a.hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11.5, color: UstanomiTokens.textMuted)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
