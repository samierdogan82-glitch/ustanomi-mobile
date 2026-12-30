import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../messages/messages_repository.dart' show kNotificationsPath;
import 'feed_repository.dart' show kFeedPath;

/// The viewer's say over the "Senin için" order: "İlgilenmiyorum" on a post
/// and the personalisation switch (server: talent_feed.php action
/// not_interested, notifications.php prefs.feedPersonal / set_feed_personal).

abstract interface class FeedFeedbackRepository {
  /// Hides [postId] from this viewer's feed ([on] false undoes it).
  Future<void> setNotInterested(String postId, {required bool on});

  /// Whether the feed may be ordered by the viewer's interests.
  Future<bool> loadPersonal();
  Future<bool> savePersonal(bool enabled);
}

class ApiFeedFeedbackRepository implements FeedFeedbackRepository {
  const ApiFeedFeedbackRepository(this._api);
  final ApiClient _api;

  @override
  Future<void> setNotInterested(String postId, {required bool on}) =>
      _api.post(kFeedPath, <String, Object?>{
        'action': 'not_interested',
        'talentPostId': int.tryParse(postId) ?? postId,
        'on': on,
      });

  @override
  Future<bool> loadPersonal() async {
    final Object? r = await _api
        .get(kNotificationsPath, query: <String, Object?>{'action': 'prefs'});
    // On by default, also for a server that does not report it yet.
    return !(r is Map && r['feedPersonal'] == false);
  }

  @override
  Future<bool> savePersonal(bool enabled) async {
    final Object? r = await _api.post(kNotificationsPath,
        <String, Object?>{'action': 'set_feed_personal', 'enabled': enabled});
    return r is Map ? r['feedPersonal'] == true : enabled;
  }
}

/// Demo: kept in memory for this run.
class DemoFeedFeedbackRepository implements FeedFeedbackRepository {
  bool _personal = true;

  @override
  Future<void> setNotInterested(String postId, {required bool on}) async {}

  @override
  Future<bool> loadPersonal() async => _personal;

  @override
  Future<bool> savePersonal(bool enabled) async => _personal = enabled;
}

final Provider<FeedFeedbackRepository> feedFeedbackRepositoryProvider =
    Provider<FeedFeedbackRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiFeedFeedbackRepository(api)
      : DemoFeedFeedbackRepository();
});

/// Posts the viewer marked "İlgilenmiyorum" in this run; their cards
/// collapse at once, before the next feed load leaves them out.
class NotInterestedPosts extends Notifier<Set<String>> {
  @override
  Set<String> build() => const <String>{};

  /// Flips the mark and tells the server; rolls back if that fails.
  Future<void> set(String postId, {required bool on}) async {
    final Set<String> before = state;
    state = on
        ? <String>{...state, postId}
        : <String>{
            for (final String id in state)
              if (id != postId) id
          };
    try {
      await ref
          .read(feedFeedbackRepositoryProvider)
          .setNotInterested(postId, on: on);
    } on Object {
      state = before;
      rethrow;
    }
  }
}

final NotifierProvider<NotInterestedPosts, Set<String>>
    notInterestedPostsProvider =
    NotifierProvider<NotInterestedPosts, Set<String>>(NotInterestedPosts.new);

/// What a card shows after "İlgilenmiyorum": one quiet line with an undo.
class NotInterestedNotice extends StatelessWidget {
  const NotInterestedNotice({super.key, required this.onUndo});
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(children: <Widget>[
          Icon(Icons.visibility_off_outlined,
              size: 18, color: context.colors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                'Bu gönderiyi gizledin. Benzerlerini daha az göreceksin.',
                style:
                    TextStyle(color: context.colors.textMuted, fontSize: 13)),
          ),
          TextButton(
              key: const Key('not-interested-undo'),
              onPressed: onUndo,
              child: const Text('Geri al')),
        ]),
      );
}

/// Settings switch: personalised "Senin için". Hidden until the saved value
/// has loaded (and when it cannot be loaded, e.g. signed out).
class FeedPersonalTile extends ConsumerStatefulWidget {
  const FeedPersonalTile({super.key});

  @override
  ConsumerState<FeedPersonalTile> createState() => _FeedPersonalTileState();
}

class _FeedPersonalTileState extends ConsumerState<FeedPersonalTile> {
  bool? _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bool v =
          await ref.read(feedFeedbackRepositoryProvider).loadPersonal();
      if (mounted) setState(() => _enabled = v);
    } on Object {
      // Leave the switch hidden: showing a guess would be worse.
    }
  }

  Future<void> _set(bool on) async {
    final bool before = _enabled!;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() {
      _enabled = on;
      _saving = true;
    });
    try {
      final bool saved =
          await ref.read(feedFeedbackRepositoryProvider).savePersonal(on);
      if (mounted) setState(() => _enabled = saved);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _enabled = before);
      messenger.showSnackBar(SnackBar(
          content: Text(e is ApiException
              ? e.message
              : 'Tercih kaydedilemedi, tekrar deneyin.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_enabled == null) return const SizedBox.shrink();
    return SwitchListTile(
      key: const Key('feed-personal-switch'),
      secondary: const Icon(Icons.auto_awesome_outlined),
      title: const Text('Kişiselleştirilmiş akış'),
      subtitle: const Text(
          'Açıkken "Senin için" sırası izlediklerine, beğendiklerine, '
          'takip ettiklerine ve taleplerine göre düzenlenir. Kapatınca '
          'ilgi alanı kaydın silinir ve herkesle aynı sırayı görürsün.'),
      value: _enabled!,
      onChanged: _saving ? null : _set,
    );
  }
}
