import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../auth/auth_controller.dart';
import 'stories_models.dart';
import 'stories_repository.dart';
import 'story_ring.dart';
import 'story_viewer_screen.dart';

/// Horizontal rail of pros with active stories; first tile adds your own.
class StoriesBar extends ConsumerWidget {
  const StoriesBar({super.key});

  static const double height = 112;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StoryGroup>> feed = ref.watch(storiesFeedProvider);
    // A cached feed can outlive its stories: never show one past expiresAt.
    final List<StoryGroup> groups =
        liveStoryGroups(feed.value ?? const <StoryGroup>[]);
    // First load: placeholder rings instead of an empty strip. Failure with
    // nothing cached: say so and offer a retry rather than a blank bar.
    if (!feed.hasValue && feed.isLoading) {
      return const _LoadingBar();
    }
    if (!feed.hasValue && feed.hasError) {
      return _ErrorBar(onRetry: () => ref.invalidate(storiesFeedProvider));
    }
    // Only pros publish stories (api/stories.php): customers and guests get
    // no "Hikâye ekle" tile that would end in a 403.
    final bool canAdd =
        ref.watch(authControllerProvider.select((AuthState a) => a.isPro));
    final int mine = canAdd ? groups.indexWhere((StoryGroup g) => g.isMe) : 0;

    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
            horizontal: UstanomiTokens.space4, vertical: UstanomiTokens.space2),
        itemCount: groups.length + (mine >= 0 ? 0 : 1),
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (BuildContext context, int i) {
          if (mine < 0 && i == 0) {
            return const _AddTile();
          }
          final int gi = mine < 0 ? i - 1 : i;
          final StoryGroup g = groups[gi];
          return EntranceAnimation(
            index: i,
            child: _GroupTile(
              group: g,
              onTap: () => openStoryViewer(context, groups, gi),
              onAdd: g.isMe ? () => context.push('/stories/new') : null,
            ),
          );
        },
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({required this.group, required this.onTap, this.onAdd});
  final StoryGroup group;
  final VoidCallback onTap;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final String label = group.isMe
        ? 'Hikâyen'
        : (group.handle ?? group.displayName).replaceFirst('@', '');
    return Semantics(
      button: true,
      label: group.isMe
          ? 'Hikâyen'
          : '${group.displayName} hikâyesi${group.hasUnseen ? ', yeni' : ''}',
      child: Pressable(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
          child: SizedBox(
            width: 68,
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              Stack(children: <Widget>[
                StoryRing(
                  size: 60,
                  state: storyRingStateOf(
                      group.hasUnseen, group.hasUnseenCloseFriends),
                  child: ColoredBox(
                    color: UstanomiTokens.bgElevated,
                    child: Center(
                      child: Text(
                        group.displayName.isEmpty
                            ? '?'
                            : group.displayName.characters.first,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                if (onAdd != null)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: _PlusBadge(onTap: onAdd!),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      color: group.hasUnseen
                          ? UstanomiTokens.textPrimary
                          : UstanomiTokens.textMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Hikâye ekle',
      child: Pressable(
        child: InkWell(
          onTap: () => context.push('/stories/new'),
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
          child: SizedBox(
            width: 68,
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              Stack(children: <Widget>[
                const StoryRing(
                  size: 60,
                  state: StoryRingState.none,
                  child: ColoredBox(
                    color: UstanomiTokens.bgElevated,
                    child: Icon(Icons.person_outline,
                        color: UstanomiTokens.textMuted, size: 30),
                  ),
                ),
                Positioned(
                    right: 0,
                    bottom: 0,
                    child:
                        _PlusBadge(onTap: () => context.push('/stories/new'))),
              ]),
              const SizedBox(height: 6),
              const Text('Hikâye ekle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 11, color: UstanomiTokens.textMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('stories-loading'),
      height: StoriesBar.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
            horizontal: UstanomiTokens.space4, vertical: UstanomiTokens.space2),
        itemCount: 5,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, __) => const SizedBox(
          width: 68,
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            ShimmerBox(width: 60, height: 60, radius: 30),
            SizedBox(height: 8),
            ShimmerBox(width: 44, height: 10, radius: 5),
          ]),
        ),
      ),
    );
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('stories-error'),
      height: StoriesBar.height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: <Widget>[
          const Icon(Icons.cloud_off_rounded,
              size: 18, color: UstanomiTokens.textMuted),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Hikâyeler yüklenemedi',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
          ),
          TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
        ]),
      ),
    );
  }
}

class _PlusBadge extends StatelessWidget {
  const _PlusBadge({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: UstanomiTokens.accentAmber,
            border: Border.all(color: UstanomiTokens.bgPrimary, width: 2),
          ),
          child:
              const Icon(Icons.add, size: 14, color: UstanomiTokens.bgPrimary),
        ),
      );
}
