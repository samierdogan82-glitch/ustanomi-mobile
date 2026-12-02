import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: IntrinsicHeight(
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ShortcutTile(
                  icon: Icons.notifications_none_rounded,
                  color: UstanomiTokens.accentCoral,
                  title: kInboxNotificationsRow,
                  subtitle:
                      unread > 0 ? 'Okunmamış bildirimin var' : 'Hepsi okundu',
                  badge: unread,
                  onTap: () => context.push('/notifications'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ShortcutTile(
                  icon: Icons.assignment_outlined,
                  title: kInboxRequestsRow,
                  subtitle: 'Talep ve teklif durumları',
                  onTap: () => context.push('/requests'),
                ),
              ),
            ]),
      ),
    );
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
    return Scaffold(appBar: bar, body: _list(context, ref));
  }

  /// Tab mode: the shortcuts and the "Mesajlar" title scroll with the list.
  List<Widget> get _header => inTab
      ? const <Widget>[
          _InboxShortcuts(),
          SectionHeader('Mesajlar'),
        ]
      : const <Widget>[];

  Widget _list(BuildContext context, WidgetRef ref) {
    final AsyncValue<({List<ChatThread> threads, int totalUnread})> inbox =
        ref.watch(inboxProvider);
    return inbox.when(
      loading: () => Column(children: <Widget>[
        ..._header,
        const Expanded(child: SkeletonList()),
      ]),
      error: (Object e, _) => Column(children: <Widget>[
        ..._header,
        Expanded(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              Text(e is ApiException ? e.message : 'Mesajlar yüklenemedi.',
                  style: const TextStyle(color: UstanomiTokens.textMuted)),
              TextButton(
                  onPressed: () => ref.invalidate(inboxProvider),
                  child: const Text('Tekrar dene')),
            ]),
          ),
        ),
      ]),
      data: (({List<ChatThread> threads, int totalUnread}) d) =>
          RefreshIndicator(
        onRefresh: () => ref.refresh(inboxProvider.future),
        child: d.threads.isEmpty
            ? ListView(children: <Widget>[
                ..._header,
                const EmptyState(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Henüz mesajın yok.',
                  message: 'Bir uzmanın profilinden yazabilirsin.',
                  compact: true,
                ),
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
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[
        ..._header,
        if (requests > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Material(
              color: UstanomiTokens.accentAmber.withValues(alpha: 0.10),
              shape: RoundedRectangleBorder(
                borderRadius:
                    BorderRadius.circular(UstanomiTokens.radiusSm + 4),
                side: BorderSide(
                    color: UstanomiTokens.accentAmber.withValues(alpha: 0.35)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.mark_email_unread_outlined,
                    color: UstanomiTokens.accentAmber),
                title: Text('Mesaj istekleri ($requests)',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Tanımadığın kişilerden gelen mesajlar'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(kMessageRequestsPath),
              ),
            ),
          ),
        if (main.isEmpty)
          const EmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Ana kutunda mesaj yok.',
            compact: true,
          ),
        for (int k = 0; k < main.length; k++) ...<Widget>[
          if (k > 0) const Divider(height: 1, indent: 76, endIndent: 16),
          EntranceAnimation(index: k, child: ThreadTile(thread: main[k])),
        ],
      ],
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: unread
            ? UstanomiTokens.accentAmber.withValues(alpha: 0.2)
            : UstanomiTokens.bgElevated,
        child: Text(
            t.other.name.isEmpty
                ? '?'
                : t.other.name.characters.first.toUpperCase(),
            style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: unread
                    ? UstanomiTokens.accentAmber
                    : UstanomiTokens.textPrimary)),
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
                      child: EmptyState(
                          icon: Icons.mark_email_read_outlined,
                          title: 'Mesaj isteği yok.',
                          compact: true))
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
