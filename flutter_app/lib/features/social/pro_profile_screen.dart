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
import '../messages/messages_models.dart';
import '../moderation/report_sheet.dart';
import 'social_models.dart';
import '../stories/stories_models.dart';
import '../stories/stories_repository.dart';
import '../stories/story_ring.dart';
import '../stories/story_viewer_screen.dart';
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
        backgroundColor: UstanomiTokens.bgPrimary,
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
        ],
      ),
      body: profile.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(e is ApiException ? e.message : 'Profil yüklenemedi.',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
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
          busy: _busy,
          onFollow: () => _toggleFollow(p),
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
    required this.busy,
    required this.onFollow,
  });

  final ProProfile profile;
  final String heroTag;
  final bool following;
  final int followers;
  final bool busy;
  final VoidCallback onFollow;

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
                backgroundColor: UstanomiTokens.accentAmber,
                child: Text(
                  p.displayName.isEmpty ? '?' : p.displayName.characters.first,
                  style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: UstanomiTokens.bgPrimary),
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
          const Icon(Icons.verified,
              size: 18, color: UstanomiTokens.accentPrimary),
        ],
      ]),
      const SizedBox(height: 2),
      Text(
        <String>[p.professionTitle, p.city]
            .where((String s) => s.isNotEmpty)
            .join(' · '),
        textAlign: TextAlign.center,
        style: const TextStyle(color: UstanomiTokens.accentAmber),
      ),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: <Widget>[
        _Stat(value: p.postsCount, label: 'Video'),
        _Stat(value: followers, label: 'Takipçi'),
        _Stat(value: p.likesTotal, label: 'Beğeni'),
      ]),
      const SizedBox(height: 16),
      if (!p.isMe)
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
                      isPro: true,
                      isVerified: p.isVerifiedPro)),
              icon: const Icon(Icons.chat_bubble_outline, size: 20),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => startQuoteFlow(
                  context,
                  loggedIn: ref.read(authControllerProvider).isLoggedIn,
                  serviceTitle: '${p.professionTitle} – ${p.displayName}',
                  category: p.professionTitle,
                ),
                icon: const Icon(Icons.handshake_outlined, size: 18),
                label: const Text('Teklif al'),
              ),
            ),
          ]),
        ),
      const SizedBox(height: 16),
      const Divider(height: 1),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Icon(Icons.grid_on, color: UstanomiTokens.textMuted),
      ),
      VideoGrid(videos: p.posts),
    ]);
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
            style:
                const TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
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
          state: g.hasUnseen ? StoryRingState.unseen : StoryRingState.seen,
          child: child,
        ),
      ),
    );
  }
}
