import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'social_repository.dart';

/// A set of post ids toggled optimistically: the UI flips at once, the server
/// call follows, and a failure flips it back and rethrows for a snackbar.
abstract class _OptimisticSet extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  /// What the server had when we last asked; counts shown in the UI are
  /// `serverCount - (in baseline) + (in state)` so nothing is counted twice.
  final Set<String> baseline = <String>{};

  Future<void> send(SocialRepository repo, String id, bool on);

  /// Merge server truth for these ids (keeps local toggles for other ids).
  void hydrate(Iterable<String> ids, Set<String> serverOn) {
    final Set<String> next = <String>{...state};
    for (final String id in ids) {
      baseline.remove(id);
      next.remove(id);
      if (serverOn.contains(id)) {
        baseline.add(id);
        next.add(id);
      }
    }
    state = next;
  }

  /// Server count adjusted for this session's toggles.
  int adjust(String id, int serverCount) =>
      serverCount -
      (baseline.contains(id) ? 1 : 0) +
      (state.contains(id) ? 1 : 0);

  bool contains(String id) => state.contains(id);

  /// Local-only update after a change the server already has (no request).
  void mark(String id, {required bool on}) {
    if (state.contains(id) == on) return;
    state = on ? <String>{...state, id} : (<String>{...state}..remove(id));
  }

  Future<void> toggle(String id) => set(id, on: !state.contains(id));

  Future<void> set(String id, {required bool on}) async {
    if (state.contains(id) == on) return;
    final Set<String> before = state;
    state = on ? <String>{...state, id} : (<String>{...state}..remove(id));
    try {
      await send(ref.read(socialRepositoryProvider), id, on);
    } on ApiException {
      state = before;
      rethrow;
    }
  }
}

class LikedPosts extends _OptimisticSet {
  @override
  Future<void> send(SocialRepository repo, String id, bool on) =>
      repo.setLike(id, on: on);
}

class SavedPosts extends _OptimisticSet {
  @override
  Future<void> send(SocialRepository repo, String id, bool on) =>
      repo.setSave(id, on: on);
}

/// Pros (user ids as strings) the signed-in user follows, as far as this
/// session knows: hydrated from the feed's state call, flipped by the feed's
/// + badge and by the pro profile's follow button.
class FollowedPros extends _OptimisticSet {
  @override
  Future<void> send(SocialRepository repo, String id, bool on) =>
      repo.setFollow(int.parse(id), on: on);
}

final NotifierProvider<FollowedPros, Set<String>> followedProsProvider =
    NotifierProvider<FollowedPros, Set<String>>(FollowedPros.new);

final NotifierProvider<LikedPosts, Set<String>> likedPostsProvider =
    NotifierProvider<LikedPosts, Set<String>>(LikedPosts.new);

final NotifierProvider<SavedPosts, Set<String>> savedPostsProvider =
    NotifierProvider<SavedPosts, Set<String>>(SavedPosts.new);

/// Comment count changes made in this session (added minus deleted), per post.
class CommentDeltas extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => <String, int>{};

  void bump(String postId, int by) =>
      state = <String, int>{...state, postId: (state[postId] ?? 0) + by};
}

final NotifierProvider<CommentDeltas, Map<String, int>> commentDeltasProvider =
    NotifierProvider<CommentDeltas, Map<String, int>>(CommentDeltas.new);
