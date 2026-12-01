import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'social_controller.dart';
import 'social_models.dart';
import 'social_repository.dart';

/// Route of the own follow lists; `?tab=followers` opens "Takipçiler".
const String kFollowListPath = '/profile/follows';

/// Which list [FollowListScreen] shows.
enum FollowListKind { following, followers }

/// The signed-in user's own lists (the server never returns anyone else's).
final followListProvider = FutureProvider.autoDispose
    .family<List<FollowUser>, FollowListKind>((Ref ref, FollowListKind kind) {
  final SocialRepository repo = ref.watch(socialRepositoryProvider);
  return kind == FollowListKind.followers ? repo.followers() : repo.following();
});

/// "Takip | Takipçi" tabs, TikTok style, opened from the own profile counts.
class FollowListScreen extends StatelessWidget {
  const FollowListScreen({super.key, this.initial = FollowListKind.following});
  final FollowListKind initial;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initial.index,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: UstanomiTokens.bgPrimary,
          leading: backOrHome(context),
          title: const Text('Takip listeleri'),
          bottom: const TabBar(
            indicatorColor: UstanomiTokens.accentAmber,
            labelColor: Colors.white,
            unselectedLabelColor: UstanomiTokens.textMuted,
            tabs: <Widget>[Tab(text: 'Takip'), Tab(text: 'Takipçiler')],
          ),
        ),
        body: const TabBarView(children: <Widget>[
          _FollowList(kind: FollowListKind.following),
          _FollowList(kind: FollowListKind.followers),
        ]),
      ),
    );
  }
}

class _FollowList extends ConsumerWidget {
  const _FollowList({required this.kind});
  final FollowListKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A fresh list is server truth: seed the shared follow state with it, so
    // the buttons here, the feed's + badge and pro profiles agree.
    ref.listen(followListProvider(kind),
        (AsyncValue<List<FollowUser>>? _, AsyncValue<List<FollowUser>> next) {
      final List<FollowUser>? people = next.value;
      if (people == null) return;
      final Iterable<FollowUser> pros =
          people.where((FollowUser u) => u.canFollow);
      ref.read(followedProsProvider.notifier).hydrate(<String>[
        for (final FollowUser u in pros) '${u.userId}'
      ], <String>{
        for (final FollowUser u in pros)
          if (u.isFollowing) '${u.userId}'
      });
    });
    final AsyncValue<List<FollowUser>> list =
        ref.watch(followListProvider(kind));
    return list.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(e is ApiException ? e.message : 'Liste yüklenemedi.',
              style: const TextStyle(color: UstanomiTokens.textMuted)),
          TextButton(
            onPressed: () => ref.invalidate(followListProvider(kind)),
            child: const Text('Tekrar dene'),
          ),
        ]),
      ),
      data: (List<FollowUser> people) => people.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  kind == FollowListKind.followers
                      ? 'Henüz takipçin yok.'
                      : 'Henüz kimseyi takip etmiyorsun.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: UstanomiTokens.textMuted),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => ref.refresh(followListProvider(kind).future),
              child: ListView.separated(
                itemCount: people.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (BuildContext context, int i) => FollowUserTile(
                    user: people[i],
                    followsMe: kind == FollowListKind.followers),
              ),
            ),
    );
  }
}

/// One row: avatar, name, @handle, and a follow toggle for pros.
class FollowUserTile extends ConsumerWidget {
  const FollowUserTile({super.key, required this.user, this.followsMe = false});
  final FollowUser user;

  /// Row of "Takipçiler": an unfollowed pro there gets "Geri takip et".
  final bool followsMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String id = '${user.userId}';
    final bool following = ref
        .watch(followedProsProvider.select((Set<String> s) => s.contains(id)));
    final String? handle = user.handle;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: UstanomiTokens.accentAmber,
        foregroundImage:
            user.avatarUrl == null ? null : NetworkImage(user.avatarUrl!),
        child: Text(
          user.displayName.isEmpty ? '?' : user.displayName.characters.first,
          style: const TextStyle(
              color: UstanomiTokens.bgPrimary, fontWeight: FontWeight.w800),
        ),
      ),
      title:
          Text(user.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: handle == null ? null : Text(handle),
      onTap: handle == null
          ? null
          : () => context.push('/pro/${handle.replaceFirst('@', '')}'),
      trailing: !user.canFollow
          ? null
          : following
              ? OutlinedButton(
                  onPressed: () => _set(context, ref, on: false),
                  child: const Text('Takiptesin'),
                )
              : FilledButton(
                  onPressed: () => _set(context, ref, on: true),
                  style: FilledButton.styleFrom(
                      backgroundColor: UstanomiTokens.accentCoral,
                      foregroundColor: Colors.white),
                  child: Text(followsMe ? 'Geri takip et' : 'Takip et'),
                ),
    );
  }

  Future<void> _set(BuildContext context, WidgetRef ref,
      {required bool on}) async {
    try {
      await ref
          .read(followedProsProvider.notifier)
          .set('${user.userId}', on: on);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}
