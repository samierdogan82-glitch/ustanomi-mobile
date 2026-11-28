import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../social/social_models.dart';
import 'messages_models.dart';
import 'messages_repository.dart';

IconData _iconFor(String type) => switch (type) {
      'NEW_MESSAGE' => Icons.chat_bubble_outline,
      'NEW_COMMENT' => Icons.mode_comment_outlined,
      'NEW_FOLLOWER' => Icons.person_add_alt,
      'NEW_OFFER' => Icons.local_offer_outlined,
      'JOB_STATUS' => Icons.engineering_outlined,
      _ => Icons.notifications_none,
    };

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _open(
      BuildContext context, WidgetRef ref, AppNotification n) async {
    if (!n.isRead) {
      try {
        await ref.read(notificationsRepositoryProvider).markRead(n.id);
      } on ApiException {
        // Opening still works; the dot clears on the next refresh.
      }
      ref.invalidate(notificationsProvider);
    }
    // Only in-app routes, same rule as the server.
    if (context.mounted &&
        n.deepLink.startsWith('/') &&
        !n.deepLink.startsWith('//')) {
      context.push(n.deepLink);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<({List<AppNotification> items, int unread})> data =
        ref.watch(notificationsProvider);
    final int unread = data.value?.unread ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bildirimler'),
        leading: backOrHome(context),
        backgroundColor: UstanomiTokens.bgPrimary,
        actions: <Widget>[
          if (unread > 0)
            TextButton(
              onPressed: () async {
                await ref.read(notificationsRepositoryProvider).markAllRead();
                ref.invalidate(notificationsProvider);
              },
              child: const Text('Tümünü okundu say'),
            ),
        ],
      ),
      body: data.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
            child: Text(e is ApiException ? e.message : 'Yüklenemedi.',
                style: const TextStyle(color: UstanomiTokens.textMuted))),
        data: (({List<AppNotification> items, int unread}) d) =>
            RefreshIndicator(
          onRefresh: () => ref.refresh(notificationsProvider.future),
          child: d.items.isEmpty
              ? ListView(children: const <Widget>[
                  SizedBox(height: 120),
                  Center(
                      child: Text('Bildirimin yok.',
                          style: TextStyle(color: UstanomiTokens.textMuted))),
                ])
              : ListView.builder(
                  itemCount: d.items.length,
                  itemBuilder: (BuildContext context, int i) {
                    final AppNotification n = d.items[i];
                    return EntranceAnimation(
                        index: i,
                        child: ListTile(
                          tileColor: n.isRead
                              ? null
                              : UstanomiTokens.accentAmber
                                  .withValues(alpha: 0.06),
                          leading: CircleAvatar(
                            backgroundColor: UstanomiTokens.bgElevated,
                            child: Icon(_iconFor(n.type),
                                size: 20, color: UstanomiTokens.accentAmber),
                          ),
                          title: Text(n.title,
                              style: TextStyle(
                                  fontWeight: n.isRead
                                      ? FontWeight.w500
                                      : FontWeight.w800)),
                          subtitle: n.body.isEmpty
                              ? null
                              : Text(n.body,
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: Text(relativeTimeTr(n.createdAt),
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: UstanomiTokens.textMuted)),
                          onTap: () => _open(context, ref, n),
                        ));
                  },
                ),
        ),
      ),
    );
  }
}
