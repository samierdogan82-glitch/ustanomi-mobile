import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/otp_login_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/feed/feed_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/requests/leads_repository.dart';
import '../features/requests/offers_screen.dart';
import '../features/requests/request_form_screen.dart';
import '../features/requests/requests_screen.dart';
import '../features/messages/chat_screen.dart';
import '../features/messages/inbox_screen.dart';
import '../features/messages/messages_models.dart';
import '../features/messages/notifications_screen.dart';
import '../features/social/pro_profile_screen.dart';
import '../features/upload/upload_screen.dart';
import 'theme.dart';

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  return GoRouter(
    initialLocation: '/feed',
    routes: <RouteBase>[
      GoRoute(
        path: '/login',
        builder: (BuildContext context, GoRouterState state) => OtpLoginScreen(
          initialServiceTitle:
              state.extra is String ? state.extra! as String : null,
          onVerified: (_) {
            // verify_otp.php already created the lead; reload the list and show it.
            ProviderScope.containerOf(context).invalidate(leadsProvider);
            context.go('/requests');
          },
        ),
      ),
      GoRoute(
        path: '/requests/new',
        builder: (BuildContext context, GoRouterState state) {
          final Map<String, String> extra = state.extra is Map<String, String>
              ? state.extra! as Map<String, String>
              : const <String, String>{};
          return RequestFormScreen(
            initialTitle: extra['title'],
            initialCategory: extra['category'],
            onCreated: (_) => context.go('/requests'),
          );
        },
      ),
      GoRoute(
        path: '/requests/:leadId/offers',
        builder: (BuildContext context, GoRouterState state) => OffersScreen(
          leadId: int.tryParse(state.pathParameters['leadId'] ?? '') ?? 0,
          leadTitle: state.extra is String ? state.extra! as String : null,
        ),
      ),
      GoRoute(
        path: '/upload',
        builder: (BuildContext context, GoRouterState state) => UploadScreen(
          onPublished: (_) => context.go('/feed'),
        ),
      ),
      GoRoute(path: '/messages', builder: (_, __) => const InboxScreen()),
      GoRoute(
        path: '/messages/new/:userId',
        builder: (BuildContext context, GoRouterState state) => ChatScreen(
          recipientUserId: int.tryParse(state.pathParameters['userId'] ?? ''),
          other: state.extra is ChatPerson ? state.extra! as ChatPerson : null,
        ),
      ),
      GoRoute(
        path: '/messages/:code',
        builder: (BuildContext context, GoRouterState state) => ChatScreen(
          threadCode: state.pathParameters['code'],
          other: state.extra is ChatPerson ? state.extra! as ChatPerson : null,
        ),
      ),
      GoRoute(
          path: '/notifications',
          builder: (_, __) => const NotificationsScreen()),
      GoRoute(
        path: '/pro/:handle',
        builder: (BuildContext context, GoRouterState state) =>
            ProProfileScreen(handle: state.pathParameters['handle'] ?? ''),
      ),
      StatefulShellRoute.indexedStack(
        builder: (BuildContext context, GoRouterState state,
                StatefulNavigationShell shell) =>
            UstanomiShell(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: '/feed', builder: (_, __) => const FeedScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/explore', builder: (_, __) => const ExploreScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/requests', builder: (_, __) => const RequestsScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/profile', builder: (_, __) => const ProfileScreen()),
          ]),
        ],
      ),
    ],
  );
});

/// Icon-only bottom navigation: four tabs plus a centre "+" that opens the
/// uploader instead of switching tab.
class UstanomiShell extends StatelessWidget {
  const UstanomiShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const int _plusSlot = 2;

  @override
  Widget build(BuildContext context) {
    final int branch = shell.currentIndex;
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: branch < _plusSlot ? branch : branch + 1,
        onDestinationSelected: (int i) {
          if (i == _plusSlot) {
            context.push('/upload');
            return;
          }
          final int b = i < _plusSlot ? i : i - 1;
          shell.goBranch(b, initialLocation: b == branch);
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
              icon: Icon(Icons.play_circle_outline),
              selectedIcon: Icon(Icons.play_circle),
              label: 'Akış'),
          NavigationDestination(
              icon: Icon(Icons.search),
              selectedIcon: Icon(Icons.manage_search),
              label: 'Keşfet'),
          NavigationDestination(
              icon: _PlusIcon(), label: 'Paylaş', tooltip: 'Video paylaş'),
          NavigationDestination(
              icon: Icon(Icons.assignment_outlined),
              selectedIcon: Icon(Icons.assignment),
              label: 'Taleplerim'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profil'),
        ],
      ),
    );
  }
}

class _PlusIcon extends StatelessWidget {
  const _PlusIcon();

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 30,
        decoration: BoxDecoration(
          color: UstanomiTokens.accentAmber,
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Icon(Icons.add, color: UstanomiTokens.bgPrimary),
      );
}

/// "Teklif al": signed-in users open the request form, others verify by SMS first
/// (the backend creates the request during OTP verification).
void startQuoteFlow(BuildContext context,
    {required bool loggedIn, required String serviceTitle, String? category}) {
  if (loggedIn) {
    context.push('/requests/new', extra: <String, String>{
      'title': serviceTitle,
      if (category != null) 'category': category
    });
  } else {
    context.push('/login', extra: serviceTitle);
  }
}
