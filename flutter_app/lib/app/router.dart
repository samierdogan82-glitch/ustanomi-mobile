import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'create_sheet.dart';

import '../features/auth/auth_controller.dart';
import '../features/auth/otp_login_screen.dart';
import '../features/auth/suspended_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/feed/feed_screen.dart';
import '../features/jobs/dispute_screen.dart';
import '../features/jobs/jobs_screen.dart';
import '../features/legal/legal_screen.dart';
import '../features/requests/offer_models.dart' show Offer;
import '../features/onboarding/onboarding.dart';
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
import '../features/live/live_gifts.dart';
import '../features/settings/notification_prefs.dart';
import '../features/settings/settings_screen.dart';
import '../features/social/blocked_users_screen.dart';
import '../features/social/follow_list_screen.dart';
import '../features/social/hashtag_screen.dart';
import '../features/social/linked_text.dart';
import '../features/social/pro_details_edit_screen.dart';
import '../features/social/pro_profile_screen.dart';
import '../features/stories/close_friends_screen.dart';
import '../features/stories/highlights.dart';
import '../features/stories/story_upload_screen.dart';
import '../features/upload/drafts.dart';
import '../features/upload/drafts_screen.dart';
import '../features/upload/photo_upload_screen.dart';
import '../features/upload/upload_screen.dart';
import 'floating_nav.dart';
import 'ui_catalog.dart';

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

/// Screens that only make sense with an account. A guest is sent to
/// `/login?from=…` and comes back here afterwards (before: a 401 text).
/// Tabs (`/requests`, inbox) are not listed: they show their own
/// "Giriş yap" state and must keep the bar.
const List<String> kAuthRequiredPrefixes = <String>[
  '/jobs',
  '/notifications',
  '/messages',
  '/requests/new',
  '/requests/', // offers / teklif ver
  '/upload',
  '/stories/new',
  '/become-pro',
  '/profile/edit',
  kPayoutProfilePathRoute,
  '/profile/blocked',
  kCloseFriendsPath,
  '/profile/highlights',
  kFollowListPath,
  kDraftsPath,
  kNotifPrefsPath,
];

bool routeRequiresAuth(String path) => kAuthRequiredPrefixes.any(
    (String p) => path == p || path.startsWith(p.endsWith('/') ? p : '$p/'));

/// Full redirect: suspension first, then the sign-in gate. While the saved
/// session is still being restored at startup nothing is bounced, so a cold
/// deep link to /jobs waits for the answer instead of hitting the login.
String? appRedirect(AuthState auth, Uri uri) {
  final String? s = suspensionRedirect(auth, uri.path);
  if (s != null || auth.isSuspended) return s;
  if (!auth.isLoggedIn && !auth.restoring && routeRequiresAuth(uri.path)) {
    return Uri(path: '/login', queryParameters: <String, String>{
      'from': uri.toString(),
    }).toString();
  }
  return null;
}

/// Where to go after signing in from the guard: only our own paths.
String? loginReturnPath(GoRouterState state) {
  final String? from = state.uri.queryParameters['from'];
  if (from == null || !from.startsWith('/') || from.startsWith('//')) {
    return null;
  }
  return from.startsWith('/login') ? null : from;
}

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  // Re-run the redirect whenever the suspension flag flips.
  final ValueNotifier<int> authTick = ValueNotifier<int>(0);
  ref.onDispose(authTick.dispose);
  ref.listen<(bool, bool, bool)>(
    authControllerProvider
        .select((AuthState s) => (s.isSuspended, s.isLoggedIn, s.restoring)),
    ((bool, bool, bool)? _, (bool, bool, bool) __) => authTick.value++,
  );
  ref.listen<bool>(onboardingProvider, (bool? _, bool __) => authTick.value++);
  return GoRouter(
    initialLocation: '/feed',
    refreshListenable: authTick,
    redirect: (BuildContext context, GoRouterState state) =>
        // Suspension first, then the first-launch intro, then the sign-in gate.
        suspensionRedirect(
            ref.read(authControllerProvider), state.matchedLocation) ??
        onboardingRedirect(
            ref.read(onboardingProvider), state.matchedLocation) ??
        appRedirect(ref.read(authControllerProvider), state.uri),
    routes: <RouteBase>[
      GoRoute(
        path: kOnboardingPath,
        builder: (_, __) => const OnboardingScreen(),
      ),
      // Component catalogue: debug builds only, tree-shaken from release.
      if (kDebugMode)
        GoRoute(
            path: kUiCatalogPath, builder: (_, __) => const UiCatalogScreen()),
      GoRoute(
        path: kSuspendedPath,
        builder: (_, __) => const SuspendedScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (BuildContext context, GoRouterState state) => OtpLoginScreen(
          initialServiceTitle:
              state.extra is String ? state.extra! as String : null,
          onVerified: (int leadId) {
            final String? from = loginReturnPath(state);
            if (leadId > 0) {
              // Quote flow: verify_otp.php created the lead; show it.
              ProviderScope.containerOf(context).invalidate(leadsProvider);
              context.go('/requests');
            } else if (from != null) {
              // Sent here by the sign-in gate: continue where they wanted.
              context.go(from);
            } else if (context.canPop()) {
              // Plain sign-in: back to where "Giriş yap" was tapped.
              context.pop();
            } else {
              context.go('/feed');
            }
          },
        ),
      ),
      GoRoute(
        path: '/requests/new',
        builder: (BuildContext context, GoRouterState state) {
          final QuoteTarget q = QuoteTarget.fromRoute(state);
          return RequestFormScreen(
            initialTitle: q.title,
            initialCategory: q.category,
            initialCity: q.city,
            targetProUserId: q.proUserId,
            targetProHandle: q.handle,
            sourceTalentPostId: q.postId,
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
          draft: state.extra is VideoDraft ? state.extra! as VideoDraft : null,
          onPublished: (_) => context.go('/feed'),
          onDraftSaved: () => context.go('/profile'),
        ),
      ),
      GoRoute(
        path: kPhotoUploadRoute,
        builder: (BuildContext context, GoRouterState state) =>
            PhotoUploadScreen(onPublished: (_) => context.go('/feed')),
      ),
      GoRoute(
          path: kCloseFriendsPath,
          builder: (_, __) => const CloseFriendsScreen()),
      GoRoute(
          path: kHighlightNewPath,
          builder: (_, __) => const HighlightEditorScreen()),
      GoRoute(
        path: '/profile/highlights/:id',
        builder: (BuildContext context, GoRouterState state) =>
            HighlightEditorScreen(
                highlightId:
                    int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),
      GoRoute(
        path: kDraftsPath,
        builder: (_, __) => const DraftsScreen(),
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
          path: kProDetailsPath,
          builder: (_, __) => const ProDetailsEditScreen()),
      GoRoute(
          path: '/profile/blocked',
          builder: (_, __) => const BlockedUsersScreen()),
      GoRoute(
          path: '$kTagPath/:tag',
          builder: (_, GoRouterState st) =>
              HashtagScreen(tag: st.pathParameters['tag'] ?? '')),
      GoRoute(
          path: kFollowListPath,
          builder: (_, GoRouterState st) => FollowListScreen(
              initial: st.uri.queryParameters['tab'] == 'followers'
                  ? FollowListKind.followers
                  : FollowListKind.following)),
      GoRoute(path: kSettingsPath, builder: (_, __) => const SettingsScreen()),
      GoRoute(
          path: kLiveGiftsPath,
          builder: (_, __) => const LiveGiftCatalogScreen()),
      GoRoute(
          path: kNotifPrefsPath,
          builder: (_, __) => const NotificationPrefsScreen()),
      GoRoute(
        path: '/legal/:slug',
        builder: (BuildContext context, GoRouterState state) =>
            LegalScreen(slug: state.pathParameters['slug'] ?? '',
                offer: state.extra is Offer ? state.extra as Offer : null),
      ),
      GoRoute(path: '/messages', builder: (_, __) => const InboxScreen()),
      // Before /messages/:code, which would otherwise take "requests".
      GoRoute(
          path: kMessageRequestsPath,
          builder: (_, __) => const MessageRequestsScreen()),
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
            // Home: the full-screen video feed ("Takip | Senin için").
            // The path stays `/feed` so every "go home" in the app and in
            // notifications keeps working.
            GoRoute(path: '/feed', builder: (_, __) => const FeedScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/explore', builder: (_, __) => const ExploreScreen()),
          ]),
          // "Gelen kutusu": messages, notifications and the requests list share
          // one tab (TikTok inbox); /requests keeps the bar when opened from it.
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: kInboxPath,
                builder: (_, __) => const InboxScreen(inTab: true)),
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
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
        label: 'Ana Sayfa'),
    FloatingNavItem(
        icon: Icons.search, selectedIcon: Icons.manage_search, label: 'Keşfet'),
    FloatingNavItem(
        icon: Icons.inbox_outlined,
        selectedIcon: Icons.inbox,
        label: kInboxTabLabel),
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
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

/// What "Teklif al" hands the request form: the prefilled text and, for a
/// direct hire from a video or a pro profile, the pro the lead is addressed
/// to. Travels as query parameters (`/requests/new?proUserId=..&postId=..`)
/// so a notification or a shared link can open the same prefilled form; the
/// legacy `extra` map (`title`, `category`) is still read.
class QuoteTarget {
  const QuoteTarget({
    this.title,
    this.category,
    this.city,
    this.proUserId,
    this.handle,
    this.postId,
  });

  final String? title;
  final String? category;
  final String? city;

  /// Target pro (direct hire); null for an ordinary open request.
  final int? proUserId;

  /// Target pro's handle without '@', for the "Bu talep @handle ustaya
  /// gidecek" chip.
  final String? handle;

  /// The video the request started from (numeric server id only).
  final int? postId;

  bool get isDirect => proUserId != null && proUserId! > 0;

  /// `/requests/new?...` for this target; omits empty fields.
  String get location {
    final Map<String, String> q = <String, String>{
      if ((title ?? '').isNotEmpty) 'title': title!,
      if ((category ?? '').isNotEmpty) 'category': category!,
      if ((city ?? '').isNotEmpty) 'city': city!,
      if (isDirect) 'proUserId': '${proUserId!}',
      if (isDirect && (handle ?? '').isNotEmpty)
        'handle': handle!.replaceFirst('@', ''),
      if (isDirect && postId != null && postId! > 0) 'postId': '${postId!}',
    };
    return Uri(path: '/requests/new', queryParameters: q.isEmpty ? null : q)
        .toString();
  }

  factory QuoteTarget.fromRoute(GoRouterState state) {
    final Map<String, String> extra = state.extra is Map<String, String>
        ? state.extra! as Map<String, String>
        : const <String, String>{};
    final Map<String, String> q = state.uri.queryParameters;
    String? s(String key) {
      final String v = (q[key] ?? extra[key] ?? '').trim();
      return v.isEmpty ? null : v;
    }

    int? n(String key) {
      final int? v = int.tryParse(s(key) ?? '');
      return v != null && v > 0 ? v : null;
    }

    final int? pro = n('proUserId');
    return QuoteTarget(
      title: s('title'),
      category: s('category'),
      city: s('city'),
      proUserId: pro,
      handle: pro == null ? null : s('handle')?.replaceFirst('@', ''),
      postId: pro == null ? null : n('postId'),
    );
  }
}

/// "Teklif al": signed-in users open the request form, others verify by SMS first
/// (the backend creates the request during OTP verification). With [proUserId]
/// the form becomes a direct hire addressed to that pro; [postId] is the video
/// it started from and [handle]/[city] prefill the chip and the city field.
void startQuoteFlow(
  BuildContext context, {
  required bool loggedIn,
  required String serviceTitle,
  String? category,
  String? city,
  int? proUserId,
  String? handle,
  int? postId,
}) {
  if (loggedIn) {
    context.push(QuoteTarget(
      title: serviceTitle,
      category: category,
      city: city,
      proUserId: proUserId,
      handle: handle,
      postId: postId,
    ).location);
  } else {
    // The OTP flow creates an untargeted lead on the server; the direct-hire
    // target is not carried through sign-in yet.
    context.push('/login', extra: serviceTitle);
  }
}
