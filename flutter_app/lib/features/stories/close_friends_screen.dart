import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../social/social_models.dart';
import '../social/social_repository.dart';
import 'stories_repository.dart';

const String kCloseFriendsPath = '/profile/close-friends';

/// My close-friends list (server: stories.php close_friends, owner only).
final closeFriendsProvider = FutureProvider.autoDispose<List<FollowUser>>(
    (Ref ref) => ref.watch(storiesRepositoryProvider).closeFriends());

/// People I can add: my followers and the pros I follow, once each.
final closeFriendCandidatesProvider =
    FutureProvider.autoDispose<List<FollowUser>>((Ref ref) async {
  final SocialRepository social = ref.watch(socialRepositoryProvider);
  final List<List<FollowUser>> both = await Future.wait(
      <Future<List<FollowUser>>>[social.followers(), social.following()]);
  final Map<int, FollowUser> byId = <int, FollowUser>{
    for (final List<FollowUser> l in both)
      for (final FollowUser u in l) u.userId: u,
  };
  final List<FollowUser> out = byId.values.toList()
    ..sort(
        (FollowUser a, FollowUser b) => a.displayName.compareTo(b.displayName));
  return out;
});

/// Profile -> Ayarlar -> Yakın Arkadaşlar: search, add, remove.
class CloseFriendsScreen extends ConsumerStatefulWidget {
  const CloseFriendsScreen({super.key});

  @override
  ConsumerState<CloseFriendsScreen> createState() => _CloseFriendsScreenState();
}

class _CloseFriendsScreenState extends ConsumerState<CloseFriendsScreen> {
  final TextEditingController _search = TextEditingController();

  /// This session's changes over the server list: id -> on/off.
  final Map<int, bool> _changes = <int, bool>{};

  /// Everyone seen so far (list + candidates), to show added people.
  final Map<int, FollowUser> _people = <int, FollowUser>{};
  final Set<int> _busy = <int>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _set(FollowUser u, {required bool on}) async {
    if (_busy.contains(u.userId)) return;
    setState(() {
      _busy.add(u.userId);
      _changes[u.userId] = on;
      _people[u.userId] = u;
    });
    try {
      await ref
          .read(storiesRepositoryProvider)
          .setCloseFriend(u.userId, on: on);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _changes.remove(u.userId));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy.remove(u.userId));
    }
  }

  bool _matches(FollowUser u) {
    final String q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return u.displayName.toLowerCase().contains(q) ||
        (u.handle ?? '').toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<FollowUser>> list = ref.watch(closeFriendsProvider);
    final AsyncValue<List<FollowUser>> candidates =
        ref.watch(closeFriendCandidatesProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Yakın Arkadaşlar'),
      ),
      body: list.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(e is ApiException ? e.message : 'Liste yüklenemedi.',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
                onPressed: () => ref.invalidate(closeFriendsProvider),
                child: const Text('Tekrar dene')),
          ]),
        ),
        data: (List<FollowUser> server) {
          for (final FollowUser u in server) {
            _people.putIfAbsent(u.userId, () => u);
          }
          for (final FollowUser u in candidates.value ?? const <FollowUser>[]) {
            _people.putIfAbsent(u.userId, () => u);
          }
          final Set<int> onList = <int>{
            for (final FollowUser u in server) u.userId,
          };
          _changes.forEach(
              (int id, bool on) => on ? onList.add(id) : onList.remove(id));
          final List<FollowUser> members = <FollowUser>[
            for (final int id in onList)
              if (_people[id] != null && _matches(_people[id]!)) _people[id]!
          ]..sort((FollowUser a, FollowUser b) =>
              a.displayName.compareTo(b.displayName));
          final List<FollowUser> toAdd = <FollowUser>[
            for (final FollowUser u in candidates.value ?? const <FollowUser>[])
              if (!onList.contains(u.userId) && _matches(u)) u
          ];
          return ListView(children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                  'Listeyi yalnız sen görürsün. Bir hikâyeyi Yakın '
                  'Arkadaşlar\'a paylaştığında, o an listede olanlar görür; '
                  'listeden çıkardığın kişi o hikâyeleri artık göremez.',
                  style:
                      TextStyle(fontSize: 12, color: UstanomiTokens.textMuted)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Kişi ara',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            _Section('Listende (${onList.length})'),
            if (members.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text('Listende kimse yok.',
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              ),
            for (final FollowUser u in members)
              _PersonTile(
                user: u,
                action: OutlinedButton(
                  onPressed: _busy.contains(u.userId)
                      ? null
                      : () => _set(u, on: false),
                  child: const Text('Çıkar'),
                ),
              ),
            const _Section('Ekle'),
            if (candidates.isLoading)
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator())),
            if (!candidates.isLoading && toAdd.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Text(
                    'Eklenecek kişi yok. Takipçilerin ve takip ettiğin '
                    'uzmanlar burada çıkar.',
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              ),
            for (final FollowUser u in toAdd)
              _PersonTile(
                user: u,
                action: FilledButton(
                  onPressed:
                      _busy.contains(u.userId) ? null : () => _set(u, on: true),
                  style: FilledButton.styleFrom(
                      backgroundColor: UstanomiTokens.accentSecondary,
                      foregroundColor: Colors.white),
                  child: const Text('Ekle'),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.user, required this.action});
  final FollowUser user;
  final Widget action;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(
          backgroundColor: UstanomiTokens.bgElevated,
          child: Text(user.displayName.isEmpty
              ? '?'
              : user.displayName.characters.first),
        ),
        title: Text(user.displayName,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: user.handle == null ? null : Text(user.handle!),
        trailing: action,
      );
}
