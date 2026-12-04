import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_models.dart';
import '../gifts/post_gifts.dart';
import '../live/live_gifts.dart' show formatJeton, kLiveGiftsPath;
import '../messages/messages_models.dart';
import '../moderation/report_sheet.dart';
import '../reviews/review_models.dart' show formatRating;
import '../reviews/reviews_section.dart';
import 'block_actions.dart';
import 'business_card.dart';
import 'pro_details.dart';
import 'social_models.dart';
import '../stories/highlights.dart';
import '../stories/stories_models.dart';
import '../stories/stories_repository.dart';
import '../stories/story_ring.dart';
import '../stories/story_viewer_screen.dart';
import 'social_controller.dart';
import 'social_repository.dart';
import 'video_grid.dart';

final proProfileProvider = FutureProvider.autoDispose
    .family<ProProfile, String>((Ref ref, String handle) =>
        ref.watch(socialRepositoryProvider).profile(handle));

class ProProfileScreen extends ConsumerStatefulWidget {
  const ProProfileScreen({super.key, required this.handle, this.heroTag});
  final String handle;

  /// Matches the avatar the user tapped in the feed, for the hero flight.
  final String? heroTag;

  @override
  ConsumerState<ProProfileScreen> createState() => _ProProfileScreenState();
}

class _ProProfileScreenState extends ConsumerState<ProProfileScreen> {
  /// Local follow state so the button flips at once; null = use server value.
  bool? _following;
  int _followerDelta = 0;
  bool _busy = false;

  /// Local block state; null = use server value.
  bool? _blocked;

  Future<void> _setBlocked(ProProfile p, {required bool on}) async {
    if (_busy) return;
    if (on) {
      final bool? ok = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (BuildContext context) => AlertDialog(
          title: Text('${p.displayName} engellensin mi?'),
          content:
              const Text('Videolarını, hikâyelerini ve yorumlarını görmezsin; '
                  'birbirinize mesaj gönderemezsiniz. Takip varsa kaldırılır.'),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Vazgeç')),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                  backgroundColor: context.colors.accentCoral),
              child: const Text('Engelle'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final SocialRepository repo = ref.read(socialRepositoryProvider);
      await (on ? repo.block(p.userId) : repo.unblock(p.userId));
      if (!mounted) return;
      setState(() {
        _blocked = on;
        if (on && (_following ?? p.isFollowing)) {
          _following = false;
          _followerDelta -= 1;
        }
      });
      if (on) {
        ref.read(followedProsProvider.notifier).mark('${p.userId}', on: false);
      }
      // Feed, Explore, stories and the blocked list forget this account
      // (or get it back) right away; this screen keeps its local state.
      afterBlockChange(ref);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(on ? 'Hesap engellendi.' : 'Engel kaldırıldı.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleFollow(ProProfile p) async {
    if (_busy) return;
    final bool was = _following ?? p.isFollowing;
    setState(() {
      _busy = true;
      _following = !was;
      _followerDelta += was ? -1 : 1;
    });
    HapticFeedback.selectionClick();
    try {
      await ref.read(socialRepositoryProvider).setFollow(p.userId, on: !was);
      // The feed's + badge on this pro's videos follows along.
      ref.read(followedProsProvider.notifier).mark('${p.userId}', on: !was);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _following = was;
        _followerDelta += was ? 1 : -1;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<ProProfile> profile =
        ref.watch(proProfileProvider(widget.handle));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: context.colors.bgPrimary,
        title: Text('@${widget.handle}'),
        leading: backOrHome(context),
        actions: <Widget>[
          if (profile.value case final ProProfile p when !p.isMe)
            IconButton(
              tooltip: 'Profili şikâyet et',
              icon: const Icon(Icons.flag_outlined),
              onPressed: () => showReportSheet(context,
                  targetType: 'PROFILE', targetId: '${p.userId}'),
            ),
          if (profile.value case final ProProfile p when !p.isMe)
            PopupMenuButton<String>(
              tooltip: 'Daha fazla',
              icon: const Icon(Icons.more_vert),
              onSelected: (String v) => _setBlocked(p, on: v == 'block'),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (_blocked ?? p.isBlocked)
                  const PopupMenuItem<String>(
                      value: 'unblock', child: Text('Engeli kaldır'))
                else
                  const PopupMenuItem<String>(
                      value: 'block', child: Text('Engelle')),
              ],
            ),
        ],
      ),
      body: profile.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(e is ApiException ? e.message : 'Profil yüklenemedi.',
                style: TextStyle(color: context.colors.textMuted)),
            TextButton(
              onPressed: () =>
                  ref.invalidate(proProfileProvider(widget.handle)),
              child: const Text('Tekrar dene'),
            ),
          ]),
        ),
        data: (ProProfile p) => _ProfileBody(
          profile: p,
          heroTag: widget.heroTag ?? 'pro-avatar-${p.handle}',
          following: _following ?? p.isFollowing,
          followers: p.followersCount + _followerDelta,
          blocked: _blocked ?? p.isBlocked,
          busy: _busy,
          onFollow: () => _toggleFollow(p),
          onUnblock: () => _setBlocked(p, on: false),
        ),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({
    required this.profile,
    required this.heroTag,
    required this.following,
    required this.followers,
    required this.blocked,
    required this.busy,
    required this.onFollow,
    required this.onUnblock,
  });

  final ProProfile profile;
  final String heroTag;
  final bool following;
  final int followers;
  final bool blocked;
  final bool busy;
  final VoidCallback onFollow;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ProProfile p = profile;
    return ListView(children: <Widget>[
      const SizedBox(height: 20),
      Center(
        child: _StoryAwareAvatar(
          proUserId: p.userId,
          child: Hero(
              tag: heroTag,
              child: CircleAvatar(
                radius: 42,
                backgroundColor: context.colors.accentAmber,
                child: Text(
                  p.displayName.isEmpty ? '?' : p.displayName.characters.first,
                  style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: context.colors.onAccent),
                ),
              )),
        ),
      ),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
        Flexible(
          child: Text(p.displayName,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        if (p.isVerifiedPro) ...<Widget>[
          const SizedBox(width: 4),
          const Icon(Icons.verified, size: 18, color: UstanomiTokens.verified),
        ],
      ]),
      const SizedBox(height: 2),
      Text(
        <String>[p.professionTitle, p.city]
            .where((String s) => s.isNotEmpty)
            .join(' · '),
        textAlign: TextAlign.center,
        style: TextStyle(color: context.colors.amberText),
      ),
      if (p.ratingCount > 0) ...<Widget>[
        const SizedBox(height: 4),
        Semantics(
          label:
              '${formatRating(p.ratingAvg)} puan, ${p.ratingCount} değerlendirme',
          child: ExcludeSemantics(
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.star_rounded,
                      size: 18, color: context.colors.accentAmber),
                  const SizedBox(width: 2),
                  Text(formatRating(p.ratingAvg),
                      style: UstanomiTokens.tabularMono
                          .copyWith(fontSize: 14, fontWeight: FontWeight.w800)),
                  Text(' (${p.ratingCount})',
                      style: TextStyle(
                          color: context.colors.textMuted, fontSize: 13)),
                ]),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: <Widget>[
        _Stat(value: p.postsCount, label: 'Video'),
        _Stat(value: followers, label: 'Takipçi'),
        _Stat(value: p.likesTotal, label: 'Beğeni'),
      ]),
      _GiftSummary(
          level: postGiftLevelFromCode(p.giftLevel),
          coins: p.giftCoinsTotal,
          isMe: p.isMe),
      const SizedBox(height: 16),
      if (!p.isMe && blocked)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: <Widget>[
            Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
              Icon(Icons.block, size: 18, color: context.colors.textMuted),
              const SizedBox(width: 6),
              Text('Bu hesabı engellediniz',
                  style: TextStyle(color: context.colors.textMuted)),
            ]),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: busy ? null : onUnblock,
              child: const Text('Engeli kaldır'),
            ),
          ]),
        )
      else if (!p.isMe)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: <Widget>[
            Expanded(
              child: following
                  ? OutlinedButton(
                      onPressed: busy ? null : onFollow,
                      child: const Text('Takip ediliyor'),
                    )
                  : FilledButton(
                      onPressed: busy ? null : onFollow,
                      child: const Text('Takip et'),
                    ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Mesaj gönder',
              onPressed: () => context.push('/messages/new/${p.userId}',
                  extra: ChatPerson(
                      userId: p.userId,
                      name: p.displayName,
                      handle: '@${p.handle}',
                      isPro: p.isPro,
                      isVerified: p.isVerifiedPro)),
              icon: const Icon(Icons.chat_bubble_outline, size: 20),
            ),
            // Only a pro takes quote requests.
            if (p.isPro) const SizedBox(width: 8),
            if (p.isPro)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => startQuoteFlow(
                    context,
                    loggedIn: ref.read(authControllerProvider).isLoggedIn,
                    serviceTitle: '${p.professionTitle} – ${p.displayName}',
                    category: p.professionTitle,
                    city: p.city,
                    // Direct hire: the lead goes to this pro alone.
                    proUserId: p.userId > 0 ? p.userId : null,
                    handle: p.handle,
                  ),
                  icon: const Icon(Icons.handshake_outlined, size: 18),
                  label: const Text('Teklif al'),
                ),
              ),
          ]),
        ),
      // A blocked account's content stays hidden until the block is lifted.
      if (!p.isMe && blocked)
        Padding(
          key: const Key('profile-blocked-hidden'),
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Text(
              'Engellediğin hesabın paylaşımları, öne çıkanları ve yorumları gizli.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
        )
      else ...<Widget>[
        if (p.business != null)
          BusinessCard(
            business: p.business!,
            canRequest: !p.isMe,
            onRequest: (BusinessCategory c) => startQuoteFlow(
              context,
              loggedIn: ref.read(authControllerProvider).isLoggedIn,
              serviceTitle: '${c.label} – ${p.business!.displayName}',
              category: c.requestCategory,
              city: p.city,
              // Direct hire: the lead goes to this business's account alone.
              proUserId: p.userId > 0 ? p.userId : null,
              handle: p.handle,
            ),
          ),
        if (p.userId > 0) ...<Widget>[
          const SizedBox(height: 8),
          HighlightsRow(userId: p.userId, isMe: p.isMe),
        ],
        const SizedBox(height: 16),
        if (p.isPro)
          if (p.details case final ProDetails d) ProDetailsSection(details: d),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Icon(Icons.grid_on, color: context.colors.textMuted),
        ),
        VideoGrid(videos: p.posts),
        if (p.isPro) ReviewsSection(proUserId: p.userId),
      ],
    ]);
  }
}

/// "✦ Gümüş · 1.250 jeton hediye aldı" under the counters; the owner without
/// a level sees what unlocks it. Tap opens the gifts & levels page.
class _GiftSummary extends StatelessWidget {
  const _GiftSummary(
      {required this.level, required this.coins, required this.isMe});
  final PostGiftLevel? level;
  final int coins;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    if (level == null && !isMe) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Semantics(
        button: true,
        label: level == null
            ? 'Hediye seviyesi: henüz yok'
            : '${level!.label} seviye, ${formatJeton(coins)} hediye aldı',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('profile-gift-summary'),
          onTap: () => context.push(kLiveGiftsPath),
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: context.colors.bgSurface,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              border: Border.all(color: context.colors.borderSubtle),
            ),
            child: Row(children: <Widget>[
              if (level != null)
                PostGiftLevelBadge(level: level!)
              else
                Icon(Icons.card_giftcard_outlined,
                    size: 18, color: context.colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    level == null
                        ? 'Hediye almak için 100 beğeni ya da 5 tamamlanan iş'
                        : coins > 0
                            ? '${formatJeton(coins)} hediye aldı'
                            : 'Hediye alabilir',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary)),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: context.colors.textMuted),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(children: <Widget>[
        AnimatedCount(
            value: value,
            format: formatCompactCount,
            style: UstanomiTokens.tabularMono.copyWith(fontSize: 18)),
        Text(label,
            style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
      ]);
}

/// Shows the stories ring when this pro has active stories; tap plays them.
class _StoryAwareAvatar extends ConsumerWidget {
  const _StoryAwareAvatar({required this.proUserId, required this.child});
  final int proUserId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<StoryGroup> groups =
        ref.watch(storiesFeedProvider).value ?? const <StoryGroup>[];
    final int gi =
        groups.indexWhere((StoryGroup g) => g.proUserId == proUserId);
    if (gi < 0) return child;
    final StoryGroup g = groups[gi];
    return Semantics(
      button: true,
      label: g.hasUnseen ? 'Yeni hikâye' : 'Hikâyeler',
      child: GestureDetector(
        onTap: () => openStoryViewer(context, groups, gi),
        child: StoryRing(
          size: 96,
          state: storyRingStateOf(g.hasUnseen, g.hasUnseenCloseFriends),
          child: child,
        ),
      ),
    );
  }
}
