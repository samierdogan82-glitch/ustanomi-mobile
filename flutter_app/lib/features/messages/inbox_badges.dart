import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import 'messages_repository.dart';

/// Bell + chat icons with unread counts; refreshes every 30 s while visible.
class InboxBadges extends ConsumerStatefulWidget {
  const InboxBadges(
      {super.key, this.refreshEvery = const Duration(seconds: 30)});
  final Duration? refreshEvery;

  @override
  ConsumerState<InboxBadges> createState() => _InboxBadgesState();
}

class _InboxBadgesState extends ConsumerState<InboxBadges> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final Duration? every = widget.refreshEvery;
    if (every != null) {
      _timer = Timer.periodic(every, (_) {
        if (!mounted || !TickerMode.valuesOf(context).enabled) return;
        // Not in the background: the badge refreshes when the app returns.
        final AppLifecycleState? s = WidgetsBinding.instance.lifecycleState;
        if (s != null && s != AppLifecycleState.resumed) return;
        ref.invalidate(inboxProvider);
        ref.invalidate(notificationsProvider);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // With a server, messages need an account; demo mode always shows them.
    final bool show = !ref.read(apiClientProvider).isConfigured ||
        ref.watch(authControllerProvider.select((AuthState s) => s.isLoggedIn));
    if (!show) return const SizedBox.shrink();
    final int notif = ref.watch(notificationsProvider).value?.unread ?? 0;
    final int dms = ref.watch(inboxProvider).value?.totalUnread ?? 0;
    return Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
      _BadgeIcon(
        icon: Icons.notifications_none,
        count: notif,
        tooltip: 'Bildirimler',
        onTap: () => context.push('/notifications'),
      ),
      _BadgeIcon(
        icon: Icons.chat_bubble_outline,
        count: dms,
        tooltip: 'Mesajlar',
        onTap: () => context.push('/messages'),
      ),
    ]);
  }
}

class _BadgeIcon extends StatelessWidget {
  const _BadgeIcon(
      {required this.icon,
      required this.count,
      required this.tooltip,
      required this.onTap});
  final IconData icon;
  final int count;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: count > 0 ? '$tooltip ($count okunmamış)' : tooltip,
        onPressed: onTap,
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(count > 99 ? '99+' : '$count'),
          backgroundColor: context.colors.accentCoral,
          child: Icon(icon,
              color: Colors.white,
              shadows: const <Shadow>[Shadow(blurRadius: 8)]),
        ),
      );
}
