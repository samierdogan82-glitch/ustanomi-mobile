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
      'OFFER_ACCEPTED' => Icons.handshake_outlined,
      'OFFER_REJECTED' => Icons.block_outlined,
      'JOB_STATUS' => Icons.engineering_outlined,
      'NEW_LEAD' => Icons.assignment_ind_outlined,
      'MENTION' => Icons.alternate_email,
      'NEW_LIKE' => Icons.favorite_border,
      _ => Icons.notifications_none,
    };

/// In-app routes a notification may open (mirrors USTANOMI_NOTIF_ROUTES in
/// includes/notifications.php and the routes in app/router.dart). `*` stands
/// for one path segment.
const List<String> kNotificationRoutes = <String>[
  '/feed',
  '/explore',
  '/requests',
  '/requests/*/offers',
  '/requests/*/offer', // NEW_LEAD (direct hire) and OFFER_REJECTED land here
  '/jobs',
  '/jobs/*/dispute',
  '/profile',
  '/pro/*',
  '/messages',
  '/messages/*',
  '/notifications',
];

/// The route to push for a notification deep link, or null when the link is
/// external, malformed or not one of [kNotificationRoutes]: those are ignored
/// so a bad row in the server table can never send the user somewhere odd.
String? notificationRouteFor(String deepLink) {
  final String link = deepLink.trim();
  if (!link.startsWith('/') || link.startsWith('//') || link.contains('..')) {
    return null;
  }
  final String path = link.split('?').first;
  for (final String route in kNotificationRoutes) {
    final String pattern =
        RegExp.escape(route).replaceAll(r'\*', r'[A-Za-z0-9_.\-]+');
    if (RegExp('^$pattern\$').hasMatch(path)) return link;
  }
  return null;
}

/// Inbox filter, TikTok style: everything, or one kind at a time. Types are
/// the server's `notif_type` values (includes/notifications.php).
enum NotificationFilter {
  all('Tümü', <String>{}),
  social('Yorum & takip', <String>{'NEW_COMMENT', 'NEW_FOLLOWER', 'MENTION'}),
  market('Teklif & iş', <String>{
    'NEW_OFFER',
    'OFFER_ACCEPTED',
    'OFFER_REJECTED',
    'NEW_LEAD',
    'JOB_STATUS'
  }),
  messages('Mesaj', <String>{'NEW_MESSAGE'}),
  system('Sistem', <String>{'SYSTEM'});

  const NotificationFilter(this.label, this.types);
  final String label;
  final Set<String> types;

  /// Unknown types (added on the server later) always stay visible in "Tümü".
  bool matches(String type) => this == all || types.contains(type);
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  NotificationFilter _filter = NotificationFilter.all;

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
    // Only known in-app routes, same rule as the server. go_router pushes on
    // the root navigator, so the page covers the floating tab bar.
    final String? route = notificationRouteFor(n.deepLink);
    if (route != null && context.mounted) {
      // A tab is switched to, not pushed on top of the shell.
      const Set<String> tabs = <String>{
        '/feed',
        '/explore',
        '/requests',
        '/profile',
        '/inbox'
      };
      if (tabs.contains(route.split('?').first)) {
        context.go(route);
      } else {
        context.push(route);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                final ScaffoldMessengerState messenger =
                    ScaffoldMessenger.of(context);
                try {
                  await ref.read(notificationsRepositoryProvider).markAllRead();
                  ref.invalidate(notificationsProvider);
                } on ApiException catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
              child: const Text('Tümünü okundu say'),
            ),
        ],
      ),
      body: data.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(userMessage(e),
                textAlign: TextAlign.center,
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
                onPressed: () => ref.invalidate(notificationsProvider),
                child: const Text('Tekrar dene')),
          ]),
        ),
        data: (({List<AppNotification> items, int unread}) d) {
          final List<AppNotification> shown = <AppNotification>[
            for (final AppNotification n in d.items)
              if (_filter.matches(n.type)) n
          ];
          return Column(children: <Widget>[
            SizedBox(
              height: 48,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(children: <Widget>[
                  for (final NotificationFilter f in NotificationFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(f.label),
                        selected: _filter == f,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _filter = f),
                        selectedColor:
                            UstanomiTokens.accentAmber.withValues(alpha: 0.25),
                        backgroundColor: UstanomiTokens.bgElevated,
                        side: BorderSide.none,
                        labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _filter == f
                                ? UstanomiTokens.accentAmber
                                : Colors.white),
                      ),
                    ),
                ]),
              ),
            ),
            Expanded(
                child: RefreshIndicator(
              onRefresh: () => ref.refresh(notificationsProvider.future),
              child: shown.isEmpty
                  ? ListView(children: <Widget>[
                      const SizedBox(height: 120),
                      Center(
                          child: Text(
                              _filter == NotificationFilter.all
                                  ? 'Bildirimin yok.'
                                  : 'Bu türde bildirim yok.',
                              style: const TextStyle(
                                  color: UstanomiTokens.textMuted))),
                    ])
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (BuildContext context, int i) {
                        final AppNotification n = shown[i];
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
                                    size: 20,
                                    color: UstanomiTokens.accentAmber),
                              ),
                              title: Text(n.title,
                                  style: TextStyle(
                                      fontWeight: n.isRead
                                          ? FontWeight.w500
                                          : FontWeight.w800)),
                              subtitle: n.body.isEmpty
                                  ? null
                                  : Text(n.body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                              trailing: Text(relativeTimeTr(n.createdAt),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: UstanomiTokens.textMuted)),
                              onTap: () => _open(context, ref, n),
                            ));
                      },
                    ),
            )),
          ]);
        },
      ),
    );
  }
}
