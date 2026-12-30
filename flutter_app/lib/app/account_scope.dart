import 'package:riverpod/misc.dart' show ProviderOrFamily;

import '../features/auth/saved_accounts.dart';
import '../features/feed/feed_feedback.dart';
import '../features/feed/feed_repository.dart';
import '../features/jobs/jobs_repository.dart';
import '../features/messages/messages_repository.dart';
import '../features/pro_onboarding/payout_profile.dart';
import '../features/profile/profile_screen.dart';
import '../features/requests/leads_repository.dart';
import '../features/requests/offers_repository.dart';
import '../features/reviews/reviews_repository.dart';
import '../features/social/blocked_users_screen.dart';
import '../features/social/follow_list_screen.dart';
import '../features/social/own_posts.dart';
import '../features/social/social_controller.dart';
import '../features/stories/close_friends_screen.dart';
import '../features/stories/highlights.dart';
import '../features/stories/stories_repository.dart';
import '../features/upload/upload_repository.dart';

/// Every provider whose data belongs to the signed-in account. `UstanomiApp`
/// invalidates them all whenever the user id changes (sign-in, sign-out,
/// account switch, deletion, suspension), so the next account — or a guest —
/// never sees the previous one's jobs, messages, likes, IBAN or block list.
///
/// Add a provider here when it loads something per account. Device-only
/// state (video drafts, explore filters) stays.
final List<ProviderOrFamily> kAccountScopedProviders = <ProviderOrFamily>[
  // Marketplace
  leadsProvider,
  proLeadsProvider,
  offersProvider,
  myOffersProvider,
  proLeadStateProvider,
  myAllOffersProvider,
  jobsProvider,
  disputeProvider,
  myReviewsProvider,
  payoutProfileProvider,
  // Inbox
  inboxProvider,
  notificationsProvider,
  // Social
  followedProsProvider,
  likedPostsProvider,
  savedPostsProvider,
  commentDeltasProvider,
  savedVideosProvider,
  likedVideosProvider,
  myPostsProvider,
  myUploadsProvider,
  blockedUsersProvider,
  followListProvider,
  // Feed is personalised ("Sana özel", followed pros)
  remoteFeedProvider,
  notInterestedPostsProvider,
  // Stories
  storiesFeedProvider,
  highlightsProvider,
  storyArchiveProvider,
  closeFriendsProvider,
  closeFriendCandidatesProvider,
  // Account list shown in the switcher
  savedAccountsProvider,
];

/// Invalidates [kAccountScopedProviders]; pass `ref.invalidate` (WidgetRef or
/// Ref) or `container.invalidate`.
void resetAccountScopedState(
    void Function(ProviderOrFamily provider) invalidate) {
  for (final ProviderOrFamily p in kAccountScopedProviders) {
    invalidate(p);
  }
}
