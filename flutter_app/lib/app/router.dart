import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_controller.dart';
import '../features/auth/otp_login_screen.dart';
import '../features/auth/suspended_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/feed/feed_screen.dart';
import '../features/jobs/dispute_screen.dart';
import '../features/jobs/jobs_screen.dart';
import '../features/legal/legal_screen.dart';
import '../features/pro_onboarding/become_pro_screen.dart';
import '../features/pro_onboarding/payout_profile_screen.dart';
import '../features/profile/profile_edit_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/requests/leads_repository.dart';
import '../features/requests/lead_models.dart';
import '../features/requests/offers_screen.dart';
import '../features/requests/pro_offer_screen.dart';
import '../features/requests/request_form_screen.dart';
import '../features/requests/requests_screen.dart';
import '../features/messages/chat_screen.dart';
import '../features/messages/inbox_screen.dart';
import '../features/messages/messages_models.dart';
import '../features/messages/notifications_screen.dart';
import '../features/social/blocked_users_screen.dart';
import '../features/social/pro_profile_screen.dart';
import '../features/stories/story_upload_screen.dart';
import '../features/upload/upload_screen.dart';
import 'floating_nav.dart';

/// Route of the full-screen "account suspended" notice.
const String kSuspendedPath = '/suspended';

/// Where a suspended account is sent, or null to stay. Pure so it can be
/// tested without a router: the notice page wins over everything else, and
/// once the flag is cleared the notice page bounces back to the feed. Driving
/// both directions from the redirect keeps navigation to a single pass per
/// state change (calling `go` next to the state flip rebuilt the shell twice).
String? suspensionRedirect(AuthState auth, String location) {
  if (auth.isSuspended) {
    return location == kSuspendedPath ? null : kSuspendedPath;
  }
  return location == kSuspendedPath ? '/feed' : null;
}

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  // Re-run the redirect whenever the suspension flag flips.
  final ValueNotifier<int> authTick = ValueNotifier<int>(0);
  ref.onDispose(authTick.dispose);
  ref.listen<bool>(
    authControllerProvider.select((AuthState s) => s.isSuspended),
    (bool? _, bool __) => authTick.value++,
  );
  return GoRouter(
    initialLocation: '/feed',
    refreshListenable: authTick,
    redirect: (BuildContext context, GoRouterState state) => suspensionRedirect(
        ref.read(authControllerProvider), state.matchedLocation),
    routes: <RouteBase>[
      GoRoute(
        path: kSuspendedPath,
        builder: (_, __) => const SuspendedScreen(),
      ),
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
        path: '/requests/:leadId/offer',
        builder: (BuildContext context, GoRouterState state) => ProOfferScreen(
          leadId: int.tryParse(state.pathParameters['leadId'] ?? '') ?? 0,
          lead: state.extra is Lead ? state.extra! as Lead : null,
        ),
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
      GoRoute(path: '/jobs', builder: (_, __) => const JobsScreen()),
      GoRoute(
        path: '/jobs/:jobId/dispute',
        builder: (BuildContext context, GoRouterState state) => DisputeScreen(
            jobId: int.tryParse(state.pathParameters['jobId'] ?? '') ?? 0),
      ),
      GoRoute(
          path: '/profile/edit', builder: (_, __) => const ProfileEditScreen()),
      GoRoute(
        path: '/become-pro',
        builder: (BuildContext context, GoRouterState state) =>
            BecomeProScreen(onSubmitted: () => context.go('/profile')),
      ),
      GoRoute(
          path: kPayoutProfilePathRoute,
          builder: (_, __) => const PayoutProfileScreen()),
      GoRoute(
          path: '/profile/blocked',
          builder: (_, __) => const BlockedUsersScreen()),
      GoRoute(
        path: '/legal/:slug',
        builder: (BuildContext context, GoRouterState state) =>
            LegalScreen(slug: state.pathParameters['slug'] ?? ''),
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
        path: '/stories/new',
        builder: (BuildContext context, GoRouterState state) =>
            StoryUploadScreen(onPublished: (_) => context.pop()),
      ),
      GoRoute(
        path: '/pro/:handle',
        builder: (BuildContext context, GoRouterState state) =>
            ProProfileScreen(
          handle: state.pathParameters['handle'] ?? '',
          heroTag: state.extra is String ? state.extra! as String : null,
        ),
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

/// Floating bottom bar: four tabs plus a centre "+" that opens the uploader.
class UstanomiShell extends StatelessWidget {
  const UstanomiShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const List<FloatingNavItem> _tabs = <FloatingNavItem>[
    FloatingNavItem(
        icon: Icons.play_circle_outline,
        selectedIcon: Icons.play_circle,
        label: 'Akış'),
    FloatingNavItem(
        icon: Icons.search, selectedIcon: Icons.manage_search, label: 'Keşfet'),
    FloatingNavItem(
        icon: Icons.assignment_outlined,
        selectedIcon: Icons.assignment,
        label: 'Taleplerim'),
    FloatingNavItem(
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
        label: 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    final int branch = shell.currentIndex;
    return Scaffold(
      body: shell,
      bottomNavigationBar: FloatingNavBar(
        items: _tabs,
        selectedIndex: branch,
        onSelect: (int b) => shell.goBranch(b, initialLocation: b == branch),
        onAction: () => context.push('/upload'),
      ),
    );
  }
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
