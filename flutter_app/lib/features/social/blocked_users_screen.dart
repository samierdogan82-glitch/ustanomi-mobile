import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'social_models.dart';
import 'social_repository.dart';

/// Users the signed-in user blocked (Profil > Hesap > Engellenen hesaplar).
final FutureProvider<List<BlockedUser>> blockedUsersProvider =
    FutureProvider.autoDispose<List<BlockedUser>>(
        (Ref ref) => ref.watch(socialRepositoryProvider).blocked());

class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  final Set<int> _busy = <int>{};

  Future<void> _unblock(BlockedUser u) async {
    if (_busy.contains(u.userId)) return;
    setState(() => _busy.add(u.userId));
    try {
      await ref.read(socialRepositoryProvider).unblock(u.userId);
      if (!mounted) return;
      ref.invalidate(blockedUsersProvider);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${u.displayName} için engel kaldırıldı.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy.remove(u.userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<BlockedUser>> list = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        title: const Text('Engellenen hesaplar'),
        leading: backOrHome(context),
      ),
      body: list.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(e is ApiException ? e.message : 'Liste yüklenemedi.',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
              onPressed: () => ref.invalidate(blockedUsersProvider),
              child: const Text('Tekrar dene'),
            ),
          ]),
        ),
        data: (List<BlockedUser> users) => users.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Engellediğin hesap yok.\nEngellenen kullanıcıların içeriğini görmezsin ve birbirinize mesaj gönderemezsiniz.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: UstanomiTokens.textMuted),
                  ),
                ),
              )
            : ListView.separated(
                itemCount: users.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (BuildContext context, int i) {
                  final BlockedUser u = users[i];
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: UstanomiTokens.bgElevated,
                      child: Text(u.displayName.isEmpty
                          ? '?'
                          : u.displayName.characters.first),
                    ),
                    title: Text(u.displayName),
                    subtitle: u.handle == null ? null : Text(u.handle!),
                    trailing: OutlinedButton(
                      onPressed:
                          _busy.contains(u.userId) ? null : () => _unblock(u),
                      child: const Text('Engeli kaldır'),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
