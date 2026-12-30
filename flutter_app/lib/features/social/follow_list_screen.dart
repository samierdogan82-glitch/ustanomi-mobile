import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart' show UstanomiShell;
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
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

const List<({FollowUser user, String subtitle, String? asset})>
    _kSyntheticFollowing041 =
    <({FollowUser user, String subtitle, String? asset})>[
  (
    user: FollowUser(
      userId: 102,
      displayName: 'Ayşe Demir',
      handle: '@ayse.pasta',
      avatarUrl: 'assets/brand/ustanomi_sample_ayse.png',
    ),
    subtitle: 'Pastacı',
    asset: 'assets/brand/ustanomi_sample_ayse.png',
  ),
  (
    user: FollowUser(
      userId: 104,
      displayName: 'Elif Kaya',
      handle: '@elif.foto',
      avatarUrl: 'assets/brand/ustanomi_sample_elif.png',
    ),
    subtitle: 'Fotoğrafçı',
    asset: 'assets/brand/ustanomi_sample_elif.png',
  ),
  (
    user: FollowUser(
      userId: 103,
      displayName: 'Mehmet Arslan',
      handle: '@mehmet.servis',
      avatarUrl: 'assets/brand/ustanomi_sample_mehmet.png',
    ),
    subtitle: 'Teknik servis',
    asset: 'assets/brand/ustanomi_sample_mehmet.png',
  ),
];

const List<({FollowUser user, String subtitle, String? asset})>
    _kSyntheticFollowers042 =
    <({FollowUser user, String subtitle, String? asset})>[
  (
    user: FollowUser(
      userId: 105,
      displayName: 'Burak Kaya',
      handle: '@burak.mobilya',
      avatarUrl: 'assets/brand/ustanomi_sample_mehmet.png',
    ),
    subtitle: 'Mobilya ustası',
    asset: 'assets/brand/ustanomi_sample_mehmet.png',
  ),
  (
    user: FollowUser(
      userId: 102,
      displayName: 'Ayşe Demir',
      handle: '@ayse.pasta',
      avatarUrl: 'assets/brand/ustanomi_sample_ayse.png',
    ),
    subtitle: 'Pastacı',
    asset: 'assets/brand/ustanomi_sample_ayse.png',
  ),
  (
    user: FollowUser(
      userId: 104,
      displayName: 'Elif Kaya',
      handle: '@elif.foto',
      avatarUrl: 'assets/brand/ustanomi_sample_elif.png',
    ),
    subtitle: 'Fotoğrafçı',
    asset: 'assets/brand/ustanomi_sample_elif.png',
  ),
];

/// "Bağlantılar · Takip edilenler | Takipçiler" (041–042).
class FollowListScreen extends StatelessWidget {
  const FollowListScreen({
    super.key,
    this.initial = FollowListKind.following,
    this.proHandle,
    this.proName,
  });

  final FollowListKind initial;
  final String? proHandle;
  final String? proName;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final GoRouter? router = GoRouter.maybeOf(context);
    return DefaultTabController(
      length: 2,
      initialIndex: initial.index,
      child: Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          backgroundColor: c.bgPrimary,
          leading: backOrHome(context),
          title: const Text(
            'Bağlantılar',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: <Widget>[
            IconButton(
              tooltip: 'Bilgi',
              icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
              onPressed: () {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  const SnackBar(
                    content:
                        Text('Takip listesi güven puanını değiştirmez.'),
                  ),
                );
              },
            ),
          ],
          bottom: TabBar(
            indicatorColor: c.cta,
            indicatorWeight: 2.5,
            labelColor: c.textPrimary,
            unselectedLabelColor: c.textMuted,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            unselectedLabelStyle:
                const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
            tabs: const <Widget>[
              Tab(text: 'Takip edilenler'),
              Tab(text: 'Takipçiler'),
            ],
          ),
        ),
        body: Column(
          children: <Widget>[
            Expanded(
              child: TabBarView(children: <Widget>[
                _FollowList(
                  kind: FollowListKind.following,
                  proHandle: proHandle,
                  proName: proName,
                ),
                _FollowList(
                  kind: FollowListKind.followers,
                  proHandle: proHandle,
                  proName: proName,
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                key: const Key('follow-list-back-profile'),
                onPressed: () => goBackOrHome(context),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
                child: const Text('Profile dön'),
              ),
            ),
          ],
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
      ),
    );
  }
}

class _FollowList extends ConsumerWidget {
  const _FollowList({
    required this.kind,
    this.proHandle,
    this.proName,
  });

  final FollowListKind kind;
  final String? proHandle;
  final String? proName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool syntheticConnections =
        localSample || (proHandle != null && proHandle!.trim().isNotEmpty);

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

    if (syntheticConnections) {
      final List<({FollowUser user, String subtitle, String? asset})> rows =
          kind == FollowListKind.following
              ? _kSyntheticFollowing041
              : _kSyntheticFollowers042;
      final String targetName = (proName != null && proName!.trim().isNotEmpty)
          ? proName!.trim()
          : 'Emre Yılmaz';
      final String sectionHeading = kind == FollowListKind.following
          ? 'Ustanın takip ettiği hesaplar'
          : '$targetName’ı takip edenler';
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        children: <Widget>[
          Text(
            sectionHeading,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          Material(
            color: c.bgSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: c.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                for (int i = 0; i < rows.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: c.borderSubtle,
                    ),
                  FollowUserTile(
                    user: rows[i].user,
                    subtitleOverride: rows[i].subtitle,
                    followsMe: kind == FollowListKind.followers,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final AsyncValue<List<FollowUser>> list =
        ref.watch(followListProvider(kind));
    return list.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(e is ApiException ? e.message : 'Liste yüklenemedi.',
              style: TextStyle(color: c.textMuted)),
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
                  style: TextStyle(color: c.textMuted),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => ref.refresh(followListProvider(kind).future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                children: <Widget>[
                  Text(
                    kind == FollowListKind.following
                        ? 'Ustanın takip ettiği hesaplar'
                        : 'Seni takip edenler',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Material(
                    color: c.bgSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: c.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: <Widget>[
                        for (int i = 0; i < people.length; i++) ...<Widget>[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                              color: c.borderSubtle,
                            ),
                          FollowUserTile(
                            user: people[i],
                            followsMe: kind == FollowListKind.followers,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// One row: avatar, name, profession/handle, and a follow toggle for pros.
class FollowUserTile extends ConsumerWidget {
  const FollowUserTile({
    super.key,
    required this.user,
    this.followsMe = false,
    this.subtitleOverride,
  });

  final FollowUser user;

  /// Row of "Takipçiler": an unfollowed pro there gets "Geri takip et".
  final bool followsMe;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final String id = '${user.userId}';
    final bool following = ref
        .watch(followedProsProvider.select((Set<String> s) => s.contains(id)));
    final String? handle = user.handle;
    final String? subtitle = subtitleOverride ?? handle;
    final Widget initial = Text(
      user.displayName.isEmpty ? '?' : user.displayName.characters.first,
      style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w800),
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: c.bgElevated,
        child: user.avatarUrl != null && user.avatarUrl!.isNotEmpty
            ? ClipOval(
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: PosterImage(
                    url: user.avatarUrl!,
                    alignment: Alignment.topCenter,
                    fallback: Center(child: initial),
                  ),
                ),
              )
            : initial,
      ),
      title: Text(
        user.displayName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontWeight: FontWeight.w700, fontSize: 15, color: c.textPrimary),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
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
                      backgroundColor: c.accentCoral,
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
