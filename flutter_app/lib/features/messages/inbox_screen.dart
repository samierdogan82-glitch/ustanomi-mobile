import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import 'messages_models.dart';
import 'messages_repository.dart';

const String kInboxPath = '/inbox';
const String kInboxTabLabel = 'Gelen kutusu';
const String kInboxNotificationsRow = 'Bildirimler';
const String kInboxRequestsRow = 'Taleplerim ve teklifler';

/// Notifications + requests shortcuts above the message list (tab mode).
class _InboxShortcuts extends ConsumerWidget {
  const _InboxShortcuts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int unread = ref.watch(notificationsProvider).value?.unread ?? 0;
    return Column(children: <Widget>[
      ListTile(
        leading: const CircleAvatar(
            backgroundColor: UstanomiTokens.accentCoral,
            child: Icon(Icons.notifications_none, color: Colors.white)),
        title: const Text(kInboxNotificationsRow),
        trailing: unread > 0
            ? Badge(
                label: Text(unread > 99 ? '99+' : '$unread'),
                backgroundColor: UstanomiTokens.accentCoral)
            : const Icon(Icons.chevron_right),
        onTap: () => context.push('/notifications'),
      ),
      ListTile(
        leading: const CircleAvatar(
            backgroundColor: UstanomiTokens.accentAmber,
            child: Icon(Icons.assignment_outlined, color: Colors.black)),
        title: const Text(kInboxRequestsRow),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/requests'),
      ),
      const Divider(height: 1),
    ]);
  }
}

class InboxScreen extends ConsumerWidget {
  /// [inTab]: the "Gelen kutusu" tab (shortcuts on top, no back button).
  const InboxScreen({super.key, this.inTab = false});
  final bool inTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PreferredSizeWidget bar = AppBar(
        title: Text(inTab ? kInboxTabLabel : 'Mesajlar'),
        leading: inTab ? null : backOrHome(context),
        automaticallyImplyLeading: !inTab,
        backgroundColor: UstanomiTokens.bgPrimary);
    // With a server, messages need an account; demo mode always shows them.
    final bool guest = ref.read(apiClientProvider).isConfigured &&
        !ref.watch(
            authControllerProvider.select((AuthState s) => s.isLoggedIn));
    if (guest) {
      return Scaffold(
        appBar: bar,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                  'Mesajlarını, bildirimlerini ve taleplerini görmek için giriş yap.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: UstanomiTokens.textMuted)),
            ),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => context.push('/login'),
                child: const Text('Giriş yap')),
          ]),
        ),
      );
    }
    final Widget list = _list(context, ref);
    return Scaffold(
      appBar: bar,
      body: inTab
          ? Column(children: <Widget>[
              const _InboxShortcuts(),
              Expanded(child: list),
            ])
          : list,
    );
  }

  Widget _list(BuildContext context, WidgetRef ref) {
    final AsyncValue<({List<ChatThread> threads, int totalUnread})> inbox =
        ref.watch(inboxProvider);
    return inbox.when(
      loading: () => const SkeletonList(),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(e is ApiException ? e.message : 'Mesajlar yüklenemedi.',
              style: const TextStyle(color: UstanomiTokens.textMuted)),
          TextButton(
              onPressed: () => ref.invalidate(inboxProvider),
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (({List<ChatThread> threads, int totalUnread}) d) =>
          RefreshIndicator(
        onRefresh: () => ref.refresh(inboxProvider.future),
        child: d.threads.isEmpty
            ? ListView(children: const <Widget>[
                SizedBox(height: 120),
                Center(
                    child: Text(
                        'Henüz mesajın yok. Bir uzmanın profilinden yazabilirsin.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: UstanomiTokens.textMuted))),
              ])
            : ListView.separated(
                itemCount: d.threads.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (BuildContext context, int i) {
                  final ChatThread t = d.threads[i];
                  final bool unread = t.unread > 0;
                  return EntranceAnimation(
                      index: i,
                      child: ListTile(
                        onTap: () => context.push('/messages/${t.threadCode}',
                            extra: t.other),
                        leading: CircleAvatar(
                          backgroundColor: UstanomiTokens.bgElevated,
                          child: Text(t.other.name.isEmpty
                              ? '?'
                              : t.other.name.characters.first),
                        ),
                        title: Text(t.other.name,
                            style: TextStyle(
                                fontWeight: unread
                                    ? FontWeight.w800
                                    : FontWeight.w500)),
                        subtitle: Text(
                          '${t.lastMine ? 'Sen: ' : ''}${t.lastMessage}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: unread
                                  ? UstanomiTokens.textPrimary
                                  : UstanomiTokens.textMuted),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Text(chatTimeLabel(t.lastAt),
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: UstanomiTokens.textMuted)),
                            if (unread) ...<Widget>[
                              const SizedBox(height: 4),
                              Badge(
                                  label: Text('${t.unread}'),
                                  backgroundColor: UstanomiTokens.accentCoral),
                            ],
                          ],
                        ),
                      ));
                },
              ),
      ),
    );
  }
}
