import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_controller.dart';
import '../features/auth/otp_login_screen.dart';
import '../features/auth/suspended_screen.dart';
import '../features/explore/explore_extra_screens.dart';
import '../features/explore/explore_screen.dart';
import '../features/feed/before_after_screen.dart';
import '../features/feed/feed_models.dart';
import '../features/feed/feed_screen.dart';
import '../features/feed/saved_screen.dart';
import '../features/jobs/dispute_screen.dart';
import '../features/jobs/job_models.dart';
import '../features/jobs/jobs_screen.dart';
import '../features/jobs/delivery_preview_screens.dart';
import '../features/jobs/payment_preview_screens.dart';
import '../features/jobs/settlement_preview_screens.dart';
import '../features/legal/legal_screen.dart';
import '../features/requests/offer_models.dart' show Offer;
import '../features/onboarding/onboarding.dart';
import '../features/pro_onboarding/become_pro_screen.dart';
import '../features/pro_onboarding/payout_profile_screen.dart';
import '../features/profile/profile_edit_screen.dart';
import '../features/profile/profile_edit_preview_screens.dart';
import '../features/profile/profile_preview_screens.dart';
import '../features/profile/settings_preview_screens.dart';
import '../features/profile/profile_screen.dart';
import '../features/requests/leads_repository.dart';
import '../features/requests/lead_models.dart';
import '../features/requests/offers_screen.dart';
import '../features/requests/pro_offer_screen.dart';
import '../features/requests/request_form_screen.dart';
import '../features/requests/request_sub_screens.dart';
import '../features/requests/requests_screen.dart';
import '../features/messages/chat_screen.dart';
import '../features/messages/inbox_screen.dart';
import '../features/messages/messages_models.dart';
import '../features/messages/messages_preview_screens.dart';
import '../features/messages/notifications_screen.dart';
import '../features/gifts/post_gifts.dart' show kGiftsEnabled;
import '../features/live/live_gifts.dart';
import '../features/settings/notification_prefs.dart';
import '../features/settings/settings_screen.dart';
import '../features/social/blocked_users_screen.dart';
import '../features/social/follow_list_screen.dart';
import '../features/social/hashtag_screen.dart';
import '../features/social/linked_text.dart';
import '../features/social/pro_details_edit_screen.dart';
import '../features/social/pro_profile_screen.dart';
import '../features/social/pro_sub_screens.dart';
import '../features/stories/close_friends_screen.dart';
import '../features/stories/highlights.dart';
import '../features/stories/story_upload_screen.dart';
import '../features/upload/drafts.dart';
import '../features/upload/drafts_screen.dart';
import '../features/upload/photo_upload_screen.dart';
import '../features/upload/upload_screen.dart';
import 'create_sheet.dart';
import 'floating_nav.dart';
import 'main_menu_screen.dart';
import 'theme.dart';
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
  '/profile/preview/customer',
  '/profile/preview/pro',
  '/profile/preview/posts',
  '/profile/preview/verification',
  '/profile/preview/edit',
  '/profile/preview/services',
  kSettingsPreviewPath,
  kSettingsPreviewNotificationsPath,
  kSettingsPreviewBlockedPath,
  kSettingsPreviewAccountSwitchPath,
  kSettingsPreviewAddAccountPath,
  kSettingsPreviewLogoutPath,
  kSettingsPreviewDeletePath,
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
      GoRoute(
        path: '/menu',
        builder: (_, __) => const MainMenuScreen(),
      ),
      GoRoute(
        path: '/before-after',
        builder: (_, GoRouterState state) => BeforeAfterScreen(
          post: state.extra is FeedVideo ? state.extra! as FeedVideo : null,
        ),
      ),
      GoRoute(
        path: '/saved',
        builder: (_, __) => const SavedScreen(),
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
        builder: (BuildContext context, GoRouterState state) {
          final String? from = loginReturnPath(state);
          // When a guest started "Teklif al" on a pro/video, keep the target
          // intact and let /requests/new create the direct-hire lead after OTP.
          final bool deferQuoteToForm =
              from != null && from.startsWith('/requests/new');
          return OtpLoginScreen(
            initialServiceTitle: deferQuoteToForm
                ? null
                : (state.extra is String ? state.extra! as String : null),
            onVerified: (int leadId) {
              if (leadId > 0) {
                // Quote flow: verify_otp.php created the lead; show it.
                ProviderScope.containerOf(context).invalidate(leadsProvider);
                context.go('/requests');
              } else if (from != null) {
                // Sent here by the sign-in gate or guest quote flow.
                context.go(from);
              } else if (context.canPop()) {
                // Plain sign-in: back to where "Giriş yap" was tapped.
                context.pop();
              } else {
                context.go('/feed');
              }
            },
          );
        },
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
            targetProName: q.proName,
            targetProAvatarUrl: q.avatar,
            sourceTalentPostId: q.postId,
            sourcePosterUrl: q.poster,
            onCreated: (Lead lead) =>
                context.go('/requests/waiting', extra: lead),
          );
        },
      ),
      GoRoute(
        path: '/requests/waiting',
        builder: (BuildContext context, GoRouterState state) =>
            RequestWaitingScreen(
          lead: state.extra is Lead
              ? state.extra! as Lead
              : const Lead(
                  leadId: 101,
                  serviceTitle: 'Dolap montajı',
                  category: 'Mobilya Montaj',
                  city: 'Konya',
                  district: 'Selçuklu',
                  details: 'Mutfak dolabının kapakları değişecek.',
                  urgency: 'Esnek',
                  state: 'OPEN_FOR_OFFERS',
                  targetProUserId: 101,
                  targetProHandle: 'emre.marangoz',
                ),
        ),
      ),
      GoRoute(
        path: '/requests/:leadId/offer',
        builder: (BuildContext context, GoRouterState state) => ProOfferScreen(
          leadId: int.tryParse(state.pathParameters['leadId'] ?? '') ?? 0,
          lead: state.extra is Lead ? state.extra! as Lead : null,
          initialCompose: state.uri.queryParameters['compose'] == '1',
        ),
      ),
      GoRoute(
        path: '/requests/:leadId/closed',
        builder: (BuildContext context, GoRouterState state) {
          final int leadId =
              int.tryParse(state.pathParameters['leadId'] ?? '') ?? 0;
          final Lead lead = state.extra is Lead
              ? state.extra! as Lead
              : Lead(
                  leadId: leadId,
                  serviceTitle:
                      state.uri.queryParameters['title'] ?? 'Kapanan talep',
                  category: '',
                  city: '',
                  details: '',
                  urgency: '',
                  state: 'CANCELLED',
                );
          return LeadClosedScreen(lead: lead);
        },
      ),
      GoRoute(
        path: '/requests/:leadId/offers',
        builder: (BuildContext context, GoRouterState state) => OffersScreen(
          leadId: int.tryParse(state.pathParameters['leadId'] ?? '') ?? 0,
          leadTitle: state.extra is Lead
              ? (state.extra! as Lead).serviceTitle
              : (state.extra is String
                  ? state.extra! as String
                  : state.uri.queryParameters['title']),
          specialOnly: state.uri.queryParameters['special'] == '1',
          lead: state.extra is Lead ? state.extra! as Lead : null,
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
        path: '/jobs/preview/bank',
        builder: (_, GoRouterState state) => BankPreview065Screen(
          args: state.extra is PaymentPreviewArgs
              ? state.extra! as PaymentPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/checking',
        builder: (_, GoRouterState state) => PaymentChecking066Screen(
          args: state.extra is PaymentPreviewArgs
              ? state.extra! as PaymentPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/failed',
        builder: (_, GoRouterState state) => PaymentFailed067Screen(
          args: state.extra is PaymentPreviewArgs
              ? state.extra! as PaymentPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/delivered',
        builder: (_, __) => const JobTracking068Screen(
          jobId: 2049,
          isSyntheticPreview: true,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/appointment',
        builder: (_, GoRouterState state) => JobAppointment070Screen(
          args: state.extra is DeliveryPreviewArgs
              ? state.extra! as DeliveryPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/in-progress',
        builder: (_, GoRouterState state) => JobInProgress071Screen(
          args: state.extra is DeliveryPreviewArgs
              ? state.extra! as DeliveryPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/inspect',
        builder: (_, GoRouterState state) => InspectDelivery072Screen(
          args: state.extra is DeliveryPreviewArgs
              ? state.extra! as DeliveryPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/summary',
        builder: (_, GoRouterState state) => TransactionSummary074Screen(
          args: state.extra is DeliveryPreviewArgs
              ? state.extra! as DeliveryPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/dispute',
        builder: (_, GoRouterState state) => DisputePreview075Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/dispute-tracking',
        builder: (_, GoRouterState state) => DisputeTrackingPreview076Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/partial-refund',
        builder: (_, GoRouterState state) => PartialRefund077Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/rate',
        builder: (_, GoRouterState state) => RateService078Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/payouts',
        builder: (_, GoRouterState state) => ProPayouts079Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/jobs/preview/payout-done',
        builder: (_, GoRouterState state) => PayoutCompleted080Screen(
          args: state.extra is SettlementPreviewArgs
              ? state.extra! as SettlementPreviewArgs
              : null,
          previewPendingDemo: state.uri.queryParameters['state'] == 'pending',
        ),
      ),
      GoRoute(
        path: '/jobs/:jobId',
        builder: (_, GoRouterState state) => JobTracking068Screen(
          jobId: int.tryParse(state.pathParameters['jobId'] ?? '') ?? 0,
          initialJob:
              state.extra is EscrowJob ? state.extra! as EscrowJob : null,
          isSyntheticPreview: state.uri.queryParameters['preview'] == '1',
        ),
      ),
      GoRoute(
        path: '/jobs/:jobId/dispute',
        builder: (BuildContext context, GoRouterState state) => DisputeScreen(
            jobId: int.tryParse(state.pathParameters['jobId'] ?? '') ?? 0),
      ),
      GoRoute(
          path: kProfilePreviewGuestPath,
          builder: (_, __) => const GuestProfilePreview088Screen()),
      GoRoute(
        path: kProfilePreviewCustomerPath,
        builder: (_, GoRouterState state) => CustomerProfilePreview089Screen(
          args: state.extra is ProfilePreviewArgs
              ? state.extra! as ProfilePreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: kProfilePreviewProPath,
        builder: (_, GoRouterState state) => ProProfilePreview090Screen(
          args: state.extra is ProfilePreviewArgs
              ? state.extra! as ProfilePreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: kProfilePreviewPostsPath,
        builder: (_, GoRouterState state) => MyPostsPreview091Screen(
          args: state.extra is ProfilePreviewArgs
              ? state.extra! as ProfilePreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: kProfilePreviewVerificationPath,
        builder: (_, GoRouterState state) => VerificationStatusPreview094Screen(
          data: state.extra is VerificationStatus094Data
              ? state.extra! as VerificationStatus094Data
              : null,
        ),
      ),
      GoRoute(
        path: kProfilePreviewEditPath,
        builder: (_, GoRouterState state) => EditProfilePreview095Screen(
          initialData: state.extra is PublicProfile095Data
              ? state.extra! as PublicProfile095Data
              : null,
        ),
      ),
      GoRoute(
        path: kProfilePreviewServicesPath,
        builder: (_, GoRouterState state) => EditServicesPreview096Screen(
          initialData: state.extra is ProServices096Data
              ? state.extra! as ProServices096Data
              : null,
        ),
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
                  : FollowListKind.following,
              proHandle: st.uri.queryParameters['pro'],
              proName: st.uri.queryParameters['name'])),
      GoRoute(path: kSettingsPath, builder: (_, __) => const SettingsScreen()),
      GoRoute(
        path: kSettingsPreviewPath,
        builder: (_, __) => const SettingsPreview098Screen(),
      ),
      GoRoute(
        path: kSettingsPreviewNotificationsPath,
        builder: (_, __) => const NotificationPrefsPreview099Screen(),
      ),
      GoRoute(
        path: kSettingsPreviewBlockedPath,
        builder: (_, __) => const BlockedUsersPreview100Screen(),
      ),
      GoRoute(
        path: kSettingsPreviewAccountSwitchPath,
        builder: (_, __) => const SettingsModalBackdropPreviewScreen(
          kind: SettingsModalKind101To104.accountSwitch,
        ),
      ),
      GoRoute(
        path: kSettingsPreviewAddAccountPath,
        builder: (_, __) => const SettingsModalBackdropPreviewScreen(
          kind: SettingsModalKind101To104.addAccount,
        ),
      ),
      GoRoute(
        path: kSettingsPreviewLogoutPath,
        builder: (_, __) => const SettingsModalBackdropPreviewScreen(
          kind: SettingsModalKind101To104.logout,
        ),
      ),
      GoRoute(
        path: kSettingsPreviewDeletePath,
        builder: (_, __) => const SettingsModalBackdropPreviewScreen(
          kind: SettingsModalKind101To104.deleteAccount,
        ),
      ),
      GoRoute(
        path: kSettingsPreviewDeleteReceivedPath,
        builder: (_, GoRouterState state) {
          final DeleteRequestReceipt105? receipt =
              state.extra is DeleteRequestReceipt105
                  ? state.extra! as DeleteRequestReceipt105
                  : null;
          return DeleteRequestReceived105Screen(
            requestCode: receipt?.requestCode,
            serverConfirmed: receipt?.serverConfirmed ?? false,
            serverMessage: receipt?.serverMessage,
          );
        },
      ),
      if (kGiftsEnabled)
        GoRoute(
            path: kLiveGiftsPath,
            builder: (_, __) => const LiveGiftCatalogScreen()),
      GoRoute(
          path: kNotifPrefsPath,
          builder: (_, __) => const NotificationPrefsScreen()),
      GoRoute(
        path: '/legal/:slug',
        builder: (BuildContext context, GoRouterState state) => LegalScreen(
            slug: state.pathParameters['slug'] ?? '',
            offer: state.extra is Offer ? state.extra as Offer : null),
      ),
      GoRoute(path: '/messages', builder: (_, __) => const InboxScreen()),
      GoRoute(
        path: '/inbox/preview',
        builder: (_, GoRouterState state) => InboxPreview081Screen(
          args: state.extra is MessagingPreviewArgs
              ? state.extra! as MessagingPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/messages/preview/requests',
        builder: (_, GoRouterState state) => MessageRequestsPreview082Screen(
          args: state.extra is MessagingPreviewArgs
              ? state.extra! as MessagingPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/messages/preview/chat',
        builder: (_, GoRouterState state) => ChatPreview083Screen(
          args: state.extra is MessagingPreviewArgs
              ? state.extra! as MessagingPreviewArgs
              : null,
        ),
      ),
      GoRoute(
        path: '/notifications/preview',
        builder: (_, GoRouterState state) => NotificationsPreview087Screen(
          args: state.extra is MessagingPreviewArgs
              ? state.extra! as MessagingPreviewArgs
              : null,
        ),
      ),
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
        path: '/explore/stories',
        builder: (_, __) => const ExploreStoriesScreen(),
      ),
      GoRoute(
        path: '/explore/nearby',
        builder: (_, __) => const NearbyProsScreen(),
      ),
      GoRoute(
        path: '/pro/:handle/services',
        builder: (_, GoRouterState state) => ServicesPricingScreen(
          handle: state.pathParameters['handle'] ?? '',
        ),
      ),
      GoRoute(
        path: '/pro/:handle/business',
        builder: (_, GoRouterState state) => BusinessDetailScreen(
          handle: state.pathParameters['handle'] ?? '',
        ),
      ),
      GoRoute(
        path: '/pro/:handle/reviews',
        builder: (_, GoRouterState state) => ProReviewsScreen(
          handle: state.pathParameters['handle'] ?? '',
        ),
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
                path: '/requests',
                builder: (_, GoRouterState state) => RequestsScreen(
                      initialTab: int.tryParse(
                              state.uri.queryParameters['tab'] ?? '') ??
                          0,
                    )),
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

  static const List<FloatingNavItem> tabs = <FloatingNavItem>[
    FloatingNavItem(
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
        label: 'Ana Sayfa'),
    FloatingNavItem(
        icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
    FloatingNavItem(
        icon: Icons.chat_bubble_outline_rounded,
        selectedIcon: Icons.chat_bubble_rounded,
        label: kInboxTabLabel),
    FloatingNavItem(
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
        label: 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    final int branch = shell.currentIndex;
    final Widget bar = FloatingNavBar(
      items: tabs,
      selectedIndex: branch,
      onSelect: (int b) => shell.goBranch(b, initialLocation: b == branch),
      onAction: () => showCreateSheet(context),
      actionTooltip: 'Oluştur',
    );
    return Scaffold(
      body: shell,
      bottomNavigationBar: branch == 0 ? DarkSurface(child: bar) : bar,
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
    this.proName,
    this.avatar,
    this.postId,
    this.poster,
  });

  final String? title;
  final String? category;
  final String? city;

  /// Target pro (direct hire); null for an ordinary open request.
  final int? proUserId;

  /// Target pro's handle without '@', for the "Bu talep @handle ustaya
  /// gidecek" chip.
  final String? handle;

  /// Display name for direct hire confirmation UI.
  final String? proName;

  /// Optional pro avatar URL/asset for direct hire confirmation UI.
  final String? avatar;

  /// The video the request started from (numeric server id only).
  final int? postId;

  /// Optional poster image path/url for direct hire preview.
  final String? poster;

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
      if (isDirect && (proName ?? '').isNotEmpty) 'proName': proName!,
      if (isDirect && (avatar ?? '').isNotEmpty) 'avatar': avatar!,
      if (isDirect && postId != null && postId! > 0) 'postId': '${postId!}',
      if (isDirect && (poster ?? '').isNotEmpty) 'poster': poster!,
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
      proName: pro == null ? null : s('proName'),
      avatar: pro == null ? null : s('avatar'),
      postId: pro == null ? null : n('postId'),
      poster: pro == null ? null : s('poster'),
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
  String? proName,
  String? avatar,
  int? postId,
  String? poster,
}) {
  final String targetLocation = QuoteTarget(
    title: serviceTitle,
    category: category,
    city: city,
    proUserId: proUserId,
    handle: handle,
    proName: proName,
    avatar: avatar,
    postId: postId,
    poster: poster,
  ).location;
  if (loggedIn) {
    context.push(targetLocation);
  } else {
    context.push(
      Uri(path: '/login', queryParameters: <String, String>{
        'from': targetLocation,
      }).toString(),
      extra: serviceTitle,
    );
  }
}
