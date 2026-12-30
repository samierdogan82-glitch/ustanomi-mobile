import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart' show AuthUser;
import '../feed/poster_image.dart';
import '../gifts/post_gifts.dart';
import '../live/live_gifts.dart' show formatJeton, kLiveGiftsPath;
import '../messages/inbox_screen.dart' show kInboxPath;
import '../messages/messages_models.dart';
import '../moderation/report_sheet.dart';
import '../reviews/review_models.dart' show formatRating;
import '../reviews/reviews_section.dart';
import 'block_actions.dart';
import 'follow_list_screen.dart' show kFollowListPath;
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
        builder: (BuildContext dialogContext) {
          final UstanomiColors c = dialogContext.colors;
          return Dialog(
            backgroundColor: c.bgSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: c.accentCoral.withAlpha(32),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.info_outline_rounded,
                          size: 28, color: c.accentCoral),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Bu kişiyi engelle?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${p.displayName} engellensin mi?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Yeni mesaj ve paylaşımlarını görmeyeceksin. Açık işlerde destek yolu korunur.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 20,
                      backgroundColor: c.bgElevated,
                      child: _AvatarContent(
                        avatarUrl: p.avatarUrl,
                        displayName: p.displayName,
                        onAccent: c.textPrimary,
                        size: 40,
                        fontSize: 16,
                      ),
                    ),
                    title: Text(p.displayName,
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: c.textPrimary)),
                    subtitle: Text(
                      <String>[p.professionTitle, p.city]
                          .where((String s) => s.isNotEmpty)
                          .join(' · '),
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.chat_bubble_outline, color: c.textMuted),
                    title: Text('Aktif işim var',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, color: c.textPrimary)),
                    trailing:
                        Icon(Icons.chevron_right_rounded, color: c.textMuted),
                    onTap: () {
                      Navigator.of(dialogContext).pop(false);
                      if (mounted) context.push('/jobs');
                    },
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const Key('pro-block-confirm'),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: c.accentCoral,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    child: const Text('Engelle'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    key: const Key('pro-block-cancel'),
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Vazgeç'),
                  ),
                ],
              ),
            ),
          );
        },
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

  Future<void> _showProfileActions(ProProfile p) async {
    final ThemeData rootTheme =
        Theme.of(Navigator.of(context, rootNavigator: true).context);
    final UstanomiColors c =
        rootTheme.extension<UstanomiColors>() ?? context.colors;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: c.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheet) => Theme(
        data: rootTheme,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Profil işlemleri',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary)),
                const SizedBox(height: 4),
                Text(p.displayName,
                    style: TextStyle(color: c.textMuted, fontSize: 13)),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.share_outlined, color: c.amberText),
                  title: Text('Profili paylaş',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: c.textPrimary)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () => Navigator.of(sheet).pop('share'),
                ),
                Divider(height: 1, color: c.borderSubtle),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading:
                      Icon(Icons.visibility_off_outlined, color: c.amberText),
                  title: Text('Sessize al',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: c.textPrimary)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () => Navigator.of(sheet).pop('mute'),
                ),
                Divider(height: 1, color: c.borderSubtle),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.flag_outlined, color: c.accentCoral),
                  title: Text('Profili bildir',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: c.accentCoral)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () => Navigator.of(sheet).pop('report'),
                ),
                Divider(height: 1, color: c.borderSubtle),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.close_rounded, color: c.accentCoral),
                  title: Text(
                      (_blocked ?? p.isBlocked) ? 'Engeli kaldır' : 'Engelle',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: c.accentCoral)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () => Navigator.of(sheet).pop('block_toggle'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(sheet).pop(),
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
    switch (action) {
      case 'share':
        await SharePlus.instance.share(
          ShareParams(
              text:
                  '${p.displayName} (@${p.handle}) • ${p.professionTitle}\nUstanomi'),
        );
      case 'mute':
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${p.displayName} sessize alındı.')),
        );
      case 'report':
        await showReportSheet(context,
            targetType: 'PROFILE', targetId: '${p.userId}');
      case 'block_toggle':
        await _setBlocked(p, on: !(_blocked ?? p.isBlocked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<ProProfile> profile =
        ref.watch(proProfileProvider(widget.handle));
    final AuthUser? me =
        ref.watch(authControllerProvider.select((AuthState a) => a.user));
    bool ownOf(ProProfile p) =>
        p.isMe ||
        (me != null &&
            ((p.userId > 0 && me.id == p.userId) ||
                ((me.handle ?? '').replaceFirst('@', '').toLowerCase() ==
                    p.handle.toLowerCase())));
    final GoRouter? router = GoRouter.maybeOf(context);

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(
        backgroundColor: context.colors.bgPrimary,
        title: Text(
          '@${profile.value?.handle ?? widget.handle}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        leading: backOrHome(context),
        actions: <Widget>[
          if (profile.value case final ProProfile p when !ownOf(p))
            IconButton(
              tooltip: 'Profil işlemleri',
              icon: const Icon(Icons.more_horiz_rounded),
              onPressed: () => _showProfileActions(p),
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
          isOwnProfile: ownOf(p),
          heroTag: widget.heroTag ?? 'pro-avatar-${p.handle}',
          following: _following ?? p.isFollowing,
          followers: p.followersCount + _followerDelta,
          blocked: _blocked ?? p.isBlocked,
          busy: _busy,
          onFollow: () => _toggleFollow(p),
          onUnblock: () => _setBlocked(p, on: false),
        ),
      ),
      bottomNavigationBar: router == null
          ? null
          : FloatingNavBar(
              items: UstanomiShell.tabs,
              selectedIndex: 1,
              onSelect: (int idx) {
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
              onAction: () => showCreateSheet(context),
              actionTooltip: 'Oluştur',
            ),
    );
  }
}

String _formatThousandsTr(int n) {
  final String s = n.toString();
  if (s.length <= 3) return s;
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write('.');
    out.write(s[i]);
  }
  return out.toString();
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({
    required this.profile,
    required this.isOwnProfile,
    required this.heroTag,
    required this.following,
    required this.followers,
    required this.blocked,
    required this.busy,
    required this.onFollow,
    required this.onUnblock,
  });

  final ProProfile profile;
  final bool isOwnProfile;
  final String heroTag;
  final bool following;
  final int followers;
  final bool blocked;
  final bool busy;
  final VoidCallback onFollow;
  final VoidCallback onUnblock;

  void _openMessage(BuildContext context, WidgetRef ref, ProProfile p) {
    final String msgPath = '/messages/new/${p.userId}';
    if (!ref.read(authControllerProvider).isLoggedIn) {
      context.push(
        Uri(path: '/login', queryParameters: <String, String>{'from': msgPath})
            .toString(),
      );
      return;
    }
    context.push(
      msgPath,
      extra: ChatPerson(
        userId: p.userId,
        name: p.displayName,
        handle: '@${p.handle}',
        isPro: p.isPro,
        isVerified: p.isVerifiedPro,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ProProfile p = profile;
    final UstanomiColors c = context.colors;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Row(
                          children: <Widget>[
                            _StoryAwareAvatar(
                              proUserId: p.userId,
                              child: Hero(
                                tag: heroTag,
                                child: CircleAvatar(
                                  radius: 36,
                                  backgroundColor: c.accentAmber,
                                  child: _AvatarContent(
                                    avatarUrl: p.avatarUrl,
                                    displayName: p.displayName,
                                    onAccent: c.onAccent,
                                    size: 72,
                                    fontSize: 28,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          p.displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (p.isVerifiedPro) ...<Widget>[
                                        const SizedBox(width: 5),
                                        const Icon(Icons.verified,
                                            size: 18,
                                            color: UstanomiTokens.verified),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    <String>[p.professionTitle, p.city]
                                        .where((String s) => s.isNotEmpty)
                                        .join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13, color: c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: _Stat(
                                valueText: _formatThousandsTr(
                                  p.completedJobsCount > 0
                                      ? p.completedJobsCount
                                      : p.postsCount,
                                ),
                                label: p.completedJobsCount > 0
                                    ? 'Biten iş'
                                    : 'Video',
                              ),
                            ),
                            Expanded(
                              child: _Stat(
                                valueText: p.ratingCount > 0
                                    ? formatRating(p.ratingAvg)
                                    : '—',
                                label: 'Puan',
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => context.push(
                                  '$kFollowListPath?tab=followers'
                                  '&pro=${Uri.encodeComponent(p.handle)}'
                                  '&name=${Uri.encodeComponent(p.displayName)}',
                                ),
                                child: _Stat(
                                  valueText: _formatThousandsTr(followers),
                                  label: 'Takipçi',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (kGiftsEnabled)
                        _GiftSummary(
                          level: postGiftLevelFromCode(p.giftLevel),
                          coins: p.giftCoinsTotal,
                          isMe: isOwnProfile,
                        ),
                      const SizedBox(height: 16),
                      if (!isOwnProfile && blocked)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(children: <Widget>[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Icon(Icons.block,
                                    size: 18, color: c.textMuted),
                                const SizedBox(width: 6),
                                Text('Bu hesabı engellediniz',
                                    style: TextStyle(color: c.textMuted)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: busy ? null : onUnblock,
                              child: const Text('Engeli kaldır'),
                            ),
                          ]),
                        )
                      else if (!isOwnProfile)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: FilledButton(
                                  onPressed: busy ? null : onFollow,
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size.fromHeight(44),
                                    backgroundColor:
                                        following ? c.bgSurface : c.bgElevated,
                                    foregroundColor: c.textPrimary,
                                    side: following
                                        ? BorderSide(color: c.borderSubtle)
                                        : BorderSide.none,
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                    textStyle: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  child: Text(
                                    following ? 'Takip ediliyor' : 'Takip et',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Tooltip(
                                  message: 'Mesaj gönder',
                                  child: FilledButton(
                                    key: const Key('pro-send-message'),
                                    onPressed: () =>
                                        _openMessage(context, ref, p),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(44),
                                      backgroundColor: c.bgElevated,
                                      foregroundColor: c.textPrimary,
                                      elevation: 0,
                                      shape: const StadiumBorder(),
                                      textStyle: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    child: const Text(
                                      'Mesaj gönder',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!isOwnProfile && blocked)
                        Padding(
                          key: const Key('profile-blocked-hidden'),
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                          child: Text(
                            'Engellediğin hesabın paylaşımları, öne çıkanları ve yorumları gizli.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: c.textMuted),
                          ),
                        )
                      else ...<Widget>[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: VideoGrid(
                            videos: p.posts.take(3).toList(growable: false),
                            tileRadius: 12,
                            spacing: 8,
                            childAspectRatio: 1.0,
                            showCaption: false,
                            compactViewsOnly: true,
                          ),
                        ),
                        if (p.isPro)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                            child: Material(
                              color: c.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                                side: BorderSide(color: c.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: <Widget>[
                                  ListTile(
                                    leading: Icon(Icons.build_outlined,
                                        color: c.textMuted),
                                    title: const Text('Hizmetler ve fiyatlar',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () => context
                                        .push('/pro/${p.handle}/services'),
                                  ),
                                  Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: c.borderSubtle),
                                  ListTile(
                                    leading: Icon(Icons.star_rounded,
                                        color: c.textMuted),
                                    title: Text(
                                      p.ratingCount > 0
                                          ? '${formatRating(p.ratingAvg)} · ${p.ratingCount} değerlendirme'
                                          : 'Değerlendirmeler',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () =>
                                        context.push('/pro/${p.handle}/reviews'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                  if (!isOwnProfile &&
                      !blocked &&
                      p.isPro &&
                      p.isVerifiedPro)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                      child: FilledButton(
                        key: const Key('pro-quote-cta'),
                        onPressed: () => startQuoteFlow(
                          context,
                          loggedIn:
                              ref.read(authControllerProvider).isLoggedIn,
                          serviceTitle:
                              '${p.professionTitle} – ${p.displayName}',
                          category: p.professionTitle,
                          city: p.city,
                          // Direct hire: the lead goes to this pro alone.
                          proUserId: p.userId > 0 ? p.userId : null,
                          handle: p.handle,
                          proName: p.displayName,
                          avatar: p.avatarUrl,
                          poster: p.posts.isNotEmpty
                              ? p.posts.first.posterUrl
                              : null,
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: c.cta,
                          foregroundColor: c.onCta,
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        child: const Text('Teklif al'),
                      ),
                    ),
                ],
              ),
            ),
            if (!(!isOwnProfile && blocked)) ...<Widget>[
              if (p.userId > 0) ...<Widget>[
                const SizedBox(height: 8),
                HighlightsRow(userId: p.userId, isMe: isOwnProfile),
              ],
              if (p.isPro)
                if (p.details case final ProDetails d)
                  ProDetailsSection(details: d),
              if (p.isPro) ReviewsSection(proUserId: p.userId),
            ],
          ],
        ),
      ),
    );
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

class _AvatarContent extends StatelessWidget {
  const _AvatarContent({
    required this.avatarUrl,
    required this.displayName,
    required this.onAccent,
    this.size = 72,
    this.fontSize = 28,
  });

  final String? avatarUrl;
  final String displayName;
  final Color onAccent;
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final Widget initial = Text(
      displayName.isEmpty ? '?' : displayName.characters.first,
      style: TextStyle(
          fontSize: fontSize, fontWeight: FontWeight.w900, color: onAccent),
    );
    final String? url = avatarUrl;
    if (url == null || url.isEmpty) return initial;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: PosterImage(
          url: url,
          alignment: Alignment.topCenter,
          fallback: Center(child: initial),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.valueText, required this.label});
  final String valueText;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        children: <Widget>[
          Text(
            valueText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UstanomiTokens.tabularMono.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.colors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.colors.textMuted, fontSize: 12),
          ),
        ],
      );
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
