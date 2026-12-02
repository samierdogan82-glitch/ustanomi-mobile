import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/motion.dart';
import '../../app/router.dart' show startQuoteFlow;
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_feedback.dart';
import '../feed/feed_models.dart';
import '../feed/feed_screen.dart' show FollowBadge;
import '../feed/like_burst.dart' show PopOnChange;
import '../feed/photo_carousel.dart';
import '../feed/poster_image.dart';
import '../gifts/post_gifts.dart';
import '../moderation/report_sheet.dart';
import '../social/block_actions.dart';
import '../social/comments_sheet.dart';
import '../social/linked_text.dart';
import '../social/own_posts.dart';
import '../social/social_controller.dart';
import '../social/video_grid.dart' show openVideoList;

/// One post on the home feed: who, the work (photo carousel or video cover),
/// like / comment / share / save, the caption and "Teklif al". Tapping a
/// video cover opens the full-screen player at this post.
class PostCard extends ConsumerWidget {
  const PostCard(
      {super.key,
      required this.video,
      required this.videos,
      required this.index});

  final FeedVideo video;

  /// The list this card belongs to (for the full-screen player).
  final List<FeedVideo> videos;
  final int index;

  /// With a server, liking / saving needs an account (demo keeps working).
  bool _needsLogin(BuildContext context, WidgetRef ref) {
    final bool guest = ref.read(apiClientProvider).isConfigured &&
        !ref.read(authControllerProvider).isLoggedIn;
    if (guest) context.push('/login');
    return guest;
  }

  Future<void> _guard(BuildContext context, Future<void> call) async {
    try {
      await call;
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  void _share() => SharePlus.instance.share(ShareParams(
      text:
          '${video.proName} (@${video.handle}) • ${video.caption}\nUstanomi'));

  Future<void> _more(BuildContext context, WidgetRef ref, bool own) async {
    if (own) {
      await showOwnPostSheet(context, ref, video);
      return;
    }
    final bool loggedIn = ref.read(authControllerProvider).isLoggedIn;
    final bool canBlock = video.proUserId != null && loggedIn;
    // Needs an account on a server; the demo always offers it.
    final bool canHide = loggedIn || !ref.read(apiClientProvider).isConfigured;
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Paylaş'),
              onTap: () => Navigator.of(sheet).pop('share')),
          ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Metni kopyala'),
              onTap: () => Navigator.of(sheet).pop('copy')),
          ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text('@${video.handle} profiline git'),
              onTap: () => Navigator.of(sheet).pop('profile')),
          if (canHide)
            ListTile(
                key: const Key('post-not-interested'),
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('İlgilenmiyorum'),
                onTap: () => Navigator.of(sheet).pop('hide')),
          ListTile(
              leading: const Icon(Icons.flag_outlined,
                  color: UstanomiTokens.accentCoral),
              title: const Text('Şikâyet et',
                  style: TextStyle(color: UstanomiTokens.accentCoral)),
              onTap: () => Navigator.of(sheet).pop('report')),
          if (canBlock)
            ListTile(
                key: const Key('post-block'),
                leading:
                    const Icon(Icons.block, color: UstanomiTokens.accentCoral),
                title: Text('@${video.handle} hesabını engelle',
                    style: const TextStyle(color: UstanomiTokens.accentCoral)),
                onTap: () => Navigator.of(sheet).pop('block')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'share':
        _share();
      case 'copy':
        await Clipboard.setData(ClipboardData(
            text: '${video.proName} (@${video.handle}) • ${video.caption}'));
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Metin kopyalandı.')));
        }
      case 'profile':
        context.push('/pro/${video.handle}');
      case 'report':
        showReportSheet(context, targetType: 'TALENT_POST', targetId: video.id);
      case 'hide':
        await _guard(
            context,
            ref
                .read(notInterestedPostsProvider.notifier)
                .set(video.id, on: true));
      case 'block':
        await confirmAndBlock(context, ref,
            userId: video.proUserId!, displayName: '@${video.handle}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FeedVideo v = video;
    if (ref.watch(notInterestedPostsProvider
        .select((Set<String> s) => s.contains(v.id)))) {
      return NotInterestedNotice(
          onUndo: () => _guard(
              context,
              ref
                  .read(notInterestedPostsProvider.notifier)
                  .set(v.id, on: false)));
    }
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
    final bool giftsVisible = ref.watch(giftsVisibleProvider);
    // Server level wins; the demo derives it from likes (no job count).
    final PostGiftLevel? giftLevel = postGiftLevelFromCode(v.giftLevel) ??
        (ref.watch(apiClientProvider).isConfigured
            ? null
            : postGiftLevelFor(
                likes: v.likesCount, jobs: 0, verified: v.verifiedKyc));
    final bool own = isOwnPost(
        v, ref.watch(authControllerProvider.select((AuthState a) => a.user)));
    final bool canOpenProfile = v.handle.isNotEmpty && !isLocal;
    void openProfile() => context.push('/pro/${v.handle}');

    return Material(
      color: UstanomiTokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        side: const BorderSide(color: UstanomiTokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
              child: Row(children: <Widget>[
                Stack(clipBehavior: Clip.none, children: <Widget>[
                  InkWell(
                    onTap: canOpenProfile ? openProfile : null,
                    customBorder: const CircleBorder(),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: UstanomiTokens.accentAmber,
                      child: Text(
                        v.proName.isEmpty ? '?' : v.proName.characters.first,
                        style: const TextStyle(
                            color: UstanomiTokens.bgPrimary,
                            fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  if (v.proUserId != null && !own)
                    Positioned(
                        right: -10,
                        bottom: -10,
                        child: FollowBadge(proUserId: v.proUserId!)),
                ]),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: canOpenProfile ? openProfile : null,
                    borderRadius:
                        BorderRadius.circular(UstanomiTokens.radiusSm),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(children: <Widget>[
                            Flexible(
                              child: Text('@${v.handle}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: UstanomiTokens.textPrimary)),
                            ),
                            if (v.verifiedKyc) ...<Widget>[
                              const SizedBox(width: 4),
                              const Tooltip(
                                message: 'Kimliği doğrulanmış profesyonel',
                                child: Icon(Icons.verified,
                                    size: 16, color: UstanomiTokens.verified),
                              ),
                            ],
                          ]),
                          const SizedBox(height: 2),
                          Row(children: <Widget>[
                            Flexible(
                              child: Text('${v.category} · ${v.city}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      color: UstanomiTokens.textMuted)),
                            ),
                            if (v.rating > 0) ...<Widget>[
                              const SizedBox(width: 6),
                              const Icon(Icons.star_rounded,
                                  size: 14, color: UstanomiTokens.accentAmber),
                              Text(v.rating.toStringAsFixed(1),
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: UstanomiTokens.textPrimary)),
                            ],
                            if (giftLevel != null) ...<Widget>[
                              const SizedBox(width: 6),
                              PostGiftLevelBadge(
                                  level: giftLevel, compact: true),
                            ],
                          ]),
                        ]),
                  ),
                ),
                IconButton(
                  tooltip: own ? 'Paylaşım seçenekleri' : 'Diğer seçenekler',
                  icon: const Icon(Icons.more_horiz),
                  color: UstanomiTokens.textMuted,
                  onPressed: isLocal ? null : () => _more(context, ref, own),
                ),
              ]),
            ),
            // Media
            _PostMedia(
                video: v,
                onOpen: () => openVideoList(context, videos, index),
                onDoubleTap: () {
                  if (_needsLogin(context, ref)) return;
                  HapticFeedback.lightImpact();
                  _guard(
                      context,
                      ref
                          .read(likedPostsProvider.notifier)
                          .set(v.id, on: true));
                }),
            // Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
              child: Row(children: <Widget>[
                _ActionButton(
                  icon: liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? UstanomiTokens.accentCoral : null,
                  count: likes,
                  semantic: liked ? 'Beğeniyi kaldır' : 'Beğen',
                  onTap: () {
                    if (_needsLogin(context, ref)) return;
                    HapticFeedback.selectionClick();
                    _guard(context,
                        ref.read(likedPostsProvider.notifier).toggle(v.id));
                  },
                ),
                _ActionButton(
                  icon: Icons.mode_comment_outlined,
                  count: comments,
                  semantic: 'Yorumlar',
                  onTap: isLocal
                      ? null
                      : () => showCommentsSheet(context, v.id, isOwner: own),
                ),
                _ActionButton(
                    icon: Icons.send_outlined,
                    semantic: 'Paylaş',
                    onTap: _share),
                if (giftsVisible && !isLocal)
                  _ActionButton(
                    icon: giftLevel == null
                        ? Icons.card_giftcard_outlined
                        : Icons.card_giftcard_rounded,
                    color: giftLevel?.color,
                    count: v.totalGiftCoins > 0 ? v.totalGiftCoins : null,
                    semantic: giftLevel == null
                        ? 'Hediye seviyesi'
                        : 'Hediye gönder (${giftLevel.label} seviye)',
                    onTap: own
                        ? () => showGiftSheet(context, v)
                        : () {
                            if (_needsLogin(context, ref)) return;
                            showGiftSheet(context, v);
                          },
                  ),
                const Spacer(),
                _ActionButton(
                  icon: saved ? Icons.bookmark : Icons.bookmark_border,
                  color: saved ? UstanomiTokens.accentAmber : null,
                  semantic: saved ? 'Kaydedilenlerden çıkar' : 'Kaydet',
                  onTap: isLocal
                      ? null
                      : () {
                          if (_needsLogin(context, ref)) return;
                          _guard(
                              context,
                              ref
                                  .read(savedPostsProvider.notifier)
                                  .toggle(v.id));
                        },
                ),
              ]),
            ),
            // Caption + CTA
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (v.caption.trim().isNotEmpty)
                      LinkedText(v.caption,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14.5,
                              height: 1.35,
                              color: UstanomiTokens.textPrimary)),
                    const SizedBox(height: 10),
                    // Not on your own post: you cannot hire yourself.
                    if (!own)
                      Row(children: <Widget>[
                        FilledButton.icon(
                          onPressed: () => startQuoteFlow(
                            context,
                            loggedIn:
                                ref.read(authControllerProvider).isLoggedIn,
                            serviceTitle: '${v.category} – ${v.proName}',
                            category: v.category,
                            city: v.city,
                            proUserId: v.proUserId,
                            handle: v.handle,
                            postId: int.tryParse(v.id),
                          ),
                          icon: const Icon(Icons.handshake_outlined, size: 18),
                          label: const Text('Teklif al'),
                          style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16)),
                        ),
                        if (v.startingPriceKurus > 0) ...<Widget>[
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                                '${UstanomiDomain.formatMoneyFromKurus(v.startingPriceKurus)} itibarıyla',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: UstanomiTokens.textMuted)),
                          ),
                        ],
                      ]),
                  ]),
            ),
          ]),
    );
  }
}

/// 4:5 media box: a photo carousel, or the video cover with a play button
/// and the view count. Double tap likes, like the full-screen player.
class _PostMedia extends StatelessWidget {
  const _PostMedia(
      {required this.video, required this.onOpen, required this.onDoubleTap});
  final FeedVideo video;
  final VoidCallback onOpen;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 5,
      child: GestureDetector(
        onTap: video.isPhoto ? null : onOpen,
        onDoubleTap: onDoubleTap,
        child: ColoredBox(
          color: Colors.black,
          child: video.isPhoto
              ? PhotoCarousel(photos: video.photos)
              : Stack(fit: StackFit.expand, children: <Widget>[
                  // No cover yet (old upload, demo): a category-tinted stage
                  // with the trade written on it instead of an empty box.
                  PosterImage(
                      url: video.posterUrl,
                      fallback: _CoverFallback(category: video.category)),
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: <double>[0.6, 1],
                          colors: <Color>[
                            Colors.transparent,
                            Color(0x99000000)
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Semantics(
                      button: true,
                      label: 'Videoyu oynat',
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.45),
                          border: Border.all(color: Colors.white70, width: 1.5),
                        ),
                        child: const Icon(Icons.play_arrow_rounded,
                            size: 40, color: Colors.white),
                      ),
                    ),
                  ),
                  if (video.viewsCount > 0)
                    Positioned(
                      left: 12,
                      bottom: 10,
                      child: Row(children: <Widget>[
                        const Icon(Icons.play_arrow,
                            size: 16, color: Colors.white),
                        const SizedBox(width: 2),
                        Text(formatCompactCount(video.viewsCount),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700)),
                      ]),
                    ),
                ]),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton(
      {required this.icon,
      required this.semantic,
      required this.onTap,
      this.count,
      this.color});
  final IconData icon;
  final String semantic;
  final VoidCallback? onTap;
  final int? count;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color c = onTap == null
        ? UstanomiTokens.textMuted.withValues(alpha: 0.5)
        : (color ?? UstanomiTokens.textPrimary);
    return Semantics(
      button: true,
      label: semantic,
      value: count != null && count! > 0 ? formatCompactCount(count!) : null,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
            PopOnChange(trigger: icon, child: Icon(icon, size: 26, color: c)),
            if (count != null && count! > 0) ...<Widget>[
              const SizedBox(width: 5),
              AnimatedCount(
                  value: count!,
                  format: formatCompactCount,
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: UstanomiTokens.textPrimary)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Stands in for a missing video cover: the same category hue the profile
/// grid uses, the trade name large and quiet, so the card never looks blank.
class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.category});
  final String category;

  @override
  Widget build(BuildContext context) {
    final int hue = category.hashCode % 360;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            HSLColor.fromAHSL(1, hue.toDouble(), 0.45, 0.30).toColor(),
            UstanomiTokens.bgElevated,
            UstanomiTokens.bgPrimary,
          ],
        ),
      ),
      child: Stack(children: <Widget>[
        Positioned(
          left: 16,
          top: 16,
          child: Text(
            category.isEmpty ? 'Usta videosu' : category,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ),
        Positioned(
          right: -24,
          bottom: -24,
          child: Icon(Icons.handyman_rounded,
              size: 160, color: Colors.white.withValues(alpha: 0.07)),
        ),
      ]),
    );
  }
}
