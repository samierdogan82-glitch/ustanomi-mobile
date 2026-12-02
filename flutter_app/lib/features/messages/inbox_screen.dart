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
            : _mainList(context, d.threads),
      ),
    );
  }

  /// Main box, with "Mesaj istekleri (N)" on top when there are requests.
  Widget _mainList(BuildContext context, List<ChatThread> all) {
    final List<ChatThread> main =
        all.where((ChatThread t) => !t.isRequest).toList();
    final int requests = all.length - main.length;
    return ListView.separated(
      itemCount: main.length + (requests > 0 ? 1 : 0),
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int i) {
        if (requests > 0 && i == 0) {
          return ListTile(
            leading: const Icon(Icons.mark_email_unread_outlined,
                color: UstanomiTokens.accentAmber),
            title: Text('Mesaj istekleri ($requests)'),
            subtitle: const Text('Tanımadığın kişilerden gelen mesajlar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(kMessageRequestsPath),
          );
        }
        final int k = requests > 0 ? i - 1 : i;
        return EntranceAnimation(index: k, child: ThreadTile(thread: main[k]));
      },
    );
  }
}

/// Route of the message requests list.
const String kMessageRequestsPath = '/messages/requests';

/// One conversation row: avatar, name, last message, time, unread badge.
class ThreadTile extends StatelessWidget {
  const ThreadTile({super.key, required this.thread});
  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final ChatThread t = thread;
    final bool unread = t.unread > 0;
    return ListTile(
      onTap: () => context.push('/messages/${t.threadCode}', extra: t.other),
      leading: CircleAvatar(
        backgroundColor: UstanomiTokens.bgElevated,
        child: Text(t.other.name.isEmpty ? '?' : t.other.name.characters.first),
      ),
      title: Row(children: <Widget>[
        Flexible(
          child: Text(t.other.name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: unread ? FontWeight.w800 : FontWeight.w500)),
        ),
        if (t.muted) ...<Widget>[
          const SizedBox(width: 6),
          const Icon(Icons.notifications_off_outlined,
              size: 16,
              color: UstanomiTokens.textMuted,
              semanticLabel: 'Sessize alındı'),
        ],
      ]),
      subtitle: Text(
        '${t.lastMine ? 'Sen: ' : ''}${t.lastMessage}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            color:
                unread ? UstanomiTokens.textPrimary : UstanomiTokens.textMuted),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(chatTimeLabel(t.lastAt),
              style: const TextStyle(
                  fontSize: 12, color: UstanomiTokens.textMuted)),
          if (unread) ...<Widget>[
            const SizedBox(height: 4),
            Badge(
                label: Text('${t.unread}'),
                // A muted thread still shows its count, without the alert colour.
                backgroundColor: t.muted
                    ? UstanomiTokens.textMuted
                    : UstanomiTokens.accentCoral),
          ],
        ],
      ),
    );
  }
}

/// "Mesaj istekleri": threads from people you have no tie to yet.
class MessageRequestsScreen extends ConsumerWidget {
  const MessageRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<({List<ChatThread> threads, int totalUnread})> inbox =
        ref.watch(inboxProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mesaj istekleri'),
        leading: backOrHome(context),
        backgroundColor: UstanomiTokens.bgPrimary,
      ),
      body: inbox.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(userMessage(e),
                textAlign: TextAlign.center,
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
                onPressed: () => ref.invalidate(inboxProvider),
                child: const Text('Tekrar dene')),
          ]),
        ),
        data: (({List<ChatThread> threads, int totalUnread}) d) {
          final List<ChatThread> requests =
              d.threads.where((ChatThread t) => t.isRequest).toList();
          return Column(children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                  'Kabul edersen ya da yanıtlarsan sohbet ana kutuna geçer; '
                  'silersen, yeniden yazana kadar gizlenir.',
                  style:
                      TextStyle(fontSize: 12, color: UstanomiTokens.textMuted)),
            ),
            Expanded(
              child: requests.isEmpty
                  ? const Center(
                      child: Text('Mesaj isteği yok.',
                          style: TextStyle(color: UstanomiTokens.textMuted)))
                  : ListView.separated(
                      itemCount: requests.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (BuildContext context, int i) =>
                          ThreadTile(thread: requests[i]),
                    ),
            ),
          ]);
        },
      ),
    );
  }
}
