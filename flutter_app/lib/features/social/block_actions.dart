import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../explore/explore_screen.dart' show exploreResultsProvider;
import '../feed/feed_repository.dart' show remoteFeedProvider;
import '../stories/stories_repository.dart' show storiesFeedProvider;
import 'blocked_users_screen.dart' show blockedUsersProvider;
import 'pro_profile_screen.dart' show proProfileProvider;
import 'social_controller.dart';
import 'social_repository.dart';

/// Everything that lists other people's content forgets its cache after a
/// block or unblock, so the blocked account disappears (or returns) at once:
/// feed, Explore, stories, comment counts, the blocked list and profiles.
void afterBlockChange(WidgetRef ref) {
  ref.invalidate(remoteFeedProvider);
  ref.invalidate(exploreResultsProvider);
  ref.invalidate(storiesFeedProvider);
  ref.invalidate(blockedUsersProvider);
  ref.invalidate(proProfileProvider);
}

/// Asks, blocks [userId] and refreshes the lists. Returns true when blocked.
/// Usable from a feed card, a comment or a profile (not only the profile).
Future<bool> confirmAndBlock(BuildContext context, WidgetRef ref,
    {required int userId, required String displayName}) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text('$displayName engellensin mi?'),
      content: const Text(
          'Paylaşımlarını, hikâyelerini ve yorumlarını görmezsin; o da seninkileri göremez ve sana yazamaz. Takip varsa kaldırılır.'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç')),
        FilledButton(
          key: const Key('block-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
              backgroundColor: context.colors.accentCoral),
          child: const Text('Engelle'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(socialRepositoryProvider).block(userId);
    ref.read(followedProsProvider.notifier).mark('$userId', on: false);
    afterBlockChange(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Hesap engellendi.')));
    return true;
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}
