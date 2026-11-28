import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'messages_models.dart';
import 'messages_repository.dart';

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<({List<ChatThread> threads, int totalUnread})> inbox =
        ref.watch(inboxProvider);
    return Scaffold(
      appBar: AppBar(
          title: const Text('Mesajlar'),
          leading: backOrHome(context),
          backgroundColor: UstanomiTokens.bgPrimary),
      body: inbox.when(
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
                          'Henüz mesajın yok. Bir ustanın profilinden yazabilirsin.',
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
                                    backgroundColor:
                                        UstanomiTokens.accentCoral),
                              ],
                            ],
                          ),
                        ));
                  },
                ),
        ),
      ),
    );
  }
}
