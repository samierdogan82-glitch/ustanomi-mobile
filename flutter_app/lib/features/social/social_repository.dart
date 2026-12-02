import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../reviews/review_models.dart' show demoReviewStats;
import 'social_models.dart';

const String kSocialPath = String.fromEnvironment('USTANOMI_SOCIAL_PATH',
    defaultValue: '/api/social.php');

abstract interface class SocialRepository {
  Future<void> setLike(String postId, {required bool on});
  Future<void> setSave(String postId, {required bool on});
  Future<void> setFollow(int proUserId, {required bool on});

  /// Top-level comments, pinned first.
  Future<List<VideoComment>> comments(String postId);

  /// Replies of top-level comment [commentId], oldest first.
  Future<List<VideoComment>> replies(int commentId);

  /// [parentId] makes it a reply (the server attaches it to the top-level).
  Future<VideoComment> addComment(String postId, String body, {int? parentId});
  Future<void> setCommentLike(int commentId, {required bool on});

  /// Video owner only; one pinned comment per video.
  Future<void> pinComment(int commentId, {required bool on});
  Future<void> deleteComment(int commentId);
  Future<ProProfile> profile(String handle);
  Future<List<FeedVideo>> saved();

  /// Posts the user liked ("Beğenilenler", visible only to them).
  Future<List<FeedVideo>> liked();

  /// Which of [ids] the signed-in user already liked / saved on the server,
  /// and which of their authors (user ids) the user follows.
  Future<SocialState> state(List<String> ids);

  /// The signed-in user's own followers / followed pros, newest first.
  Future<List<FollowUser>> followers();
  Future<List<FollowUser>> following();

  /// Blocking hides the user's content both ways and drops any follow.
  Future<void> block(int userId);
  Future<void> unblock(int userId);
  Future<List<BlockedUser>> blocked();

  /// Own posts only. Delete is a soft delete on the server (file kept 30 days).
  Future<void> deletePost(String postId);
  Future<void> updatePost(String postId,
      {required String title,
      required String description,
      required int priceKurus});
}

/// Client-side copy of the server rules for action=update_post
/// (includes/social.php validate_post_update). Field -> Turkish message.
Map<String, String> validatePostEdit(
        {required String title,
        required String description,
        required int priceKurus}) =>
    <String, String>{
      if (title.trim().length < 4) 'title': 'Başlık en az 4 karakter olmalı.',
      if (title.trim().length > 180)
        'title': 'Başlık en fazla 180 karakter olabilir.',
      if (description.trim().length > 1500)
        'description': 'Açıklama en fazla 1500 karakter olabilir.',
      if (priceKurus < 0) 'price': 'Fiyat negatif olamaz.',
    };

/// Answer of [SocialRepository.state].
typedef SocialState = ({
  Set<String> liked,
  Set<String> saved,
  Set<int> following
});

const SocialState kEmptySocialState =
    (liked: <String>{}, saved: <String>{}, following: <int>{});

List<FeedVideo> _posts(Object? list) => list is List
    ? list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            FeedVideo.fromJson(m.cast<String, Object?>()))
        .toList(growable: false)
    : const <FeedVideo>[];

class ApiSocialRepository implements SocialRepository {
  ApiSocialRepository(this._api);
  final ApiClient _api;

  int _id(String postId) =>
      int.tryParse(postId) ??
      (throw ApiException('Bu video için işlem yapılamaz.'));

  Future<void> _toggle(String action, int targetId, bool on) =>
      _api.post(kSocialPath, <String, Object?>{
        'action': action,
        'targetId': targetId,
        'on': on,
      });

  @override
  Future<void> setLike(String postId, {required bool on}) =>
      _toggle('like', _id(postId), on);

  @override
  Future<void> setSave(String postId, {required bool on}) =>
      _toggle('save', _id(postId), on);

  @override
  Future<void> setFollow(int proUserId, {required bool on}) =>
      _toggle('follow', proUserId, on);

  @override
  Future<List<VideoComment>> comments(String postId) async {
    final Object? r = await _api.get(kSocialPath, query: <String, Object?>{
      'action': 'comments',
      'talentPostId': _id(postId),
    });
    final Object? list = r is Map ? r['comments'] : null;
    return list is List
        ? list
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                VideoComment.fromJson(m.cast<String, Object?>()))
            .toList(growable: false)
        : const <VideoComment>[];
  }

  @override
  Future<List<VideoComment>> replies(int commentId) async {
    final Object? r = await _api.get(kSocialPath, query: <String, Object?>{
      'action': 'comment_replies',
      'commentId': commentId,
    });
    final Object? list = r is Map ? r['comments'] : null;
    return list is List
        ? list
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                VideoComment.fromJson(m.cast<String, Object?>()))
            .toList(growable: false)
        : const <VideoComment>[];
  }

  @override
  Future<void> setCommentLike(int commentId, {required bool on}) =>
      _api.post(kSocialPath, <String, Object?>{
        'action': 'like_comment',
        'commentId': commentId,
        'on': on,
      });

  @override
  Future<void> pinComment(int commentId, {required bool on}) =>
      _api.post(kSocialPath, <String, Object?>{
        'action': 'pin_comment',
        'commentId': commentId,
        'on': on,
      });

  @override
  Future<VideoComment> addComment(String postId, String body,
      {int? parentId}) async {
    final Object? r = await _api.post(kSocialPath, <String, Object?>{
      'action': 'comment',
      'talentPostId': _id(postId),
      'body': body,
      if (parentId != null) 'parentCommentId': parentId,
    });
    final Object? c = r is Map ? r['comment'] : null;
    if (c is! Map) throw ApiException('Yorum gönderilemedi.');
    return VideoComment.fromJson(c.cast<String, Object?>());
  }

  @override
  Future<void> deleteComment(int commentId) => _api.post(kSocialPath,
      <String, Object?>{'action': 'delete_comment', 'commentId': commentId});

  @override
  Future<ProProfile> profile(String handle) async {
    final Object? r = await _api.get(kSocialPath,
        query: <String, Object?>{'action': 'profile', 'handle': handle});
    if (r is! Map || r['profile'] is! Map) {
      throw ApiException('Uzman bulunamadı.');
    }
    return ProProfile.fromJson(
        (r['profile'] as Map<Object?, Object?>).cast<String, Object?>(),
        _posts(r['posts']));
  }

  @override
  Future<SocialState> state(List<String> ids) async {
    final List<int> numeric = ids.map(int.tryParse).whereType<int>().toList();
    if (numeric.isEmpty) return kEmptySocialState;
    final Object? r = await _api.get(kSocialPath, query: <String, Object?>{
      'action': 'state',
      'ids': numeric.take(50).join(','),
    });
    Set<String> ids0(Object? l) =>
        l is List ? l.map((Object? e) => '$e').toSet() : <String>{};
    final Object? f = r is Map ? r['following'] : null;
    return r is Map
        ? (
            liked: ids0(r['liked']),
            saved: ids0(r['saved']),
            following: f is List
                ? f
                    .map((Object? e) => int.tryParse('$e'))
                    .whereType<int>()
                    .toSet()
                : <int>{},
          )
        : kEmptySocialState;
  }

  Future<List<FollowUser>> _people(String action) async {
    final Object? r =
        await _api.get(kSocialPath, query: <String, Object?>{'action': action});
    final Object? list = r is Map ? r['people'] : null;
    return list is List
        ? list
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                FollowUser.fromJson(m.cast<String, Object?>()))
            .toList(growable: false)
        : const <FollowUser>[];
  }

  @override
  Future<List<FollowUser>> followers() => _people('followers');

  @override
  Future<List<FollowUser>> following() => _people('following');

  @override
  Future<List<FeedVideo>> saved() async {
    final Object? r = await _api
        .get(kSocialPath, query: <String, Object?>{'action': 'saved'});
    return _posts(r is Map ? r['posts'] : null);
  }

  @override
  Future<List<FeedVideo>> liked() async {
    final Object? r = await _api
        .get(kSocialPath, query: <String, Object?>{'action': 'liked'});
    return _posts(r is Map ? r['posts'] : null);
  }

  @override
  Future<void> block(int userId) => _api.post(
      kSocialPath, <String, Object?>{'action': 'block', 'targetId': userId});

  @override
  Future<void> unblock(int userId) => _api.post(
      kSocialPath, <String, Object?>{'action': 'unblock', 'targetId': userId});

  @override
  Future<void> deletePost(String postId) => _api.post(kSocialPath,
      <String, Object?>{'action': 'delete_post', 'postId': _id(postId)});

  @override
  Future<void> updatePost(String postId,
          {required String title,
          required String description,
          required int priceKurus}) =>
      _api.post(kSocialPath, <String, Object?>{
        'action': 'update_post',
        'postId': _id(postId),
        'skillTitle': title.trim(),
        'description': description.trim(),
        'startingPriceTl': (priceKurus / 100).toStringAsFixed(2),
      });

  @override
  Future<List<BlockedUser>> blocked() async {
    final Object? r = await _api
        .get(kSocialPath, query: <String, Object?>{'action': 'blocked'});
    final Object? list = r is Map ? r['blocked'] : null;
    return list is List
        ? list
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                BlockedUser.fromJson(m.cast<String, Object?>()))
            .toList(growable: false)
        : const <BlockedUser>[];
  }
}

/// In-memory social layer over the demo feed.
class DemoSocialRepository implements SocialRepository {
  final Map<String, List<VideoComment>> _comments =
      <String, List<VideoComment>>{
    'd1': <VideoComment>[
      VideoComment(
          id: 1,
          authorName: 'Zeynep K.',
          body: 'Çok temiz işçilik, teşekkürler!',
          createdAt: DateTime.now().subtract(const Duration(hours: 3))),
    ],
  };
  final Set<String> _saved = <String>{};
  final Set<String> _liked = <String>{};
  final Set<int> _following = <int>{};
  final Set<int> _blocked = <int>{};
  int _nextId = 100;

  /// Own-post edits (title, description, price) and deletions, by post id.
  final Map<String, ({String title, String description, int priceKurus})>
      _edits = <String, ({String title, String description, int priceKurus})>{};
  final Set<String> _deleted = <String>{};

  /// Demo feed rows with this session's deletions and edits applied.
  List<FeedVideo> _visible(Iterable<FeedVideo> rows) => <FeedVideo>[
        for (final FeedVideo v in rows)
          if (!_deleted.contains(v.id))
            switch (_edits[v.id]) {
              null => v,
              final ({String title, String description, int priceKurus}) e =>
                v.copyWith(
                    title: e.title,
                    description: e.description,
                    startingPriceKurus: e.priceKurus),
            },
      ];

  /// Demo pros are numbered by their first video's position in [demoFeed].
  static int _demoUserId(FeedVideo first) => demoFeed.indexOf(first) + 1;

  @override
  Future<void> setLike(String postId, {required bool on}) async =>
      on ? _liked.add(postId) : _liked.remove(postId);

  @override
  Future<void> setSave(String postId, {required bool on}) async =>
      on ? _saved.add(postId) : _saved.remove(postId);

  @override
  Future<void> setFollow(int proUserId, {required bool on}) async =>
      on ? _following.add(proUserId) : _following.remove(proUserId);

  /// Comment ids this session liked, and the pinned comment per post.
  final Set<int> _likedComments = <int>{};
  final Map<String, int> _pinned = <String, int>{};

  VideoComment _withCounts(String postId, VideoComment c) => c.copyWith(
        likedByMe: _likedComments.contains(c.id),
        likesCount: c.likesCount + (_likedComments.contains(c.id) ? 1 : 0),
        repliesCount: (_comments[postId] ?? const <VideoComment>[])
            .where((VideoComment r) => r.parentId == c.id)
            .length,
        pinned: _pinned[postId] == c.id,
      );

  String? _postOf(int commentId) {
    for (final MapEntry<String, List<VideoComment>> e in _comments.entries) {
      if (e.value.any((VideoComment c) => c.id == commentId)) return e.key;
    }
    return null;
  }

  @override
  Future<List<VideoComment>> comments(String postId) async {
    final List<VideoComment> top = <VideoComment>[
      for (final VideoComment c in _comments[postId] ?? const <VideoComment>[])
        if (!c.isReply) _withCounts(postId, c),
    ];
    // Pinned first, then newest first (the list is kept newest first).
    top.sort((VideoComment a, VideoComment b) =>
        (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0));
    return top;
  }

  @override
  Future<List<VideoComment>> replies(int commentId) async {
    final String? postId = _postOf(commentId);
    if (postId == null) return const <VideoComment>[];
    return <VideoComment>[
      for (final VideoComment c in _comments[postId]!.reversed)
        if (c.parentId == commentId) _withCounts(postId, c),
    ];
  }

  @override
  Future<VideoComment> addComment(String postId, String body,
      {int? parentId}) async {
    int? root;
    if (parentId != null) {
      final VideoComment? parent = (_comments[postId] ?? const <VideoComment>[])
          .where((VideoComment c) => c.id == parentId)
          .firstOrNull;
      if (parent == null) throw ApiException('Yanıtlanan yorum bulunamadı.');
      root = parent.parentId ?? parent.id;
    }
    final VideoComment c = VideoComment(
        id: _nextId++,
        authorName: 'Siz',
        body: body.trim(),
        createdAt: DateTime.now(),
        mine: true,
        parentId: root);
    (_comments[postId] ??= <VideoComment>[]).insert(0, c);
    return c;
  }

  @override
  Future<void> setCommentLike(int commentId, {required bool on}) async =>
      on ? _likedComments.add(commentId) : _likedComments.remove(commentId);

  @override
  Future<void> pinComment(int commentId, {required bool on}) async {
    final String? postId = _postOf(commentId);
    if (postId == null) throw ApiException('Yorum bulunamadı.');
    if (on) {
      _pinned[postId] = commentId;
    } else {
      _pinned.remove(postId);
    }
  }

  @override
  Future<void> deleteComment(int commentId) async {
    for (final List<VideoComment> l in _comments.values) {
      l.removeWhere(
          (VideoComment c) => c.id == commentId || c.parentId == commentId);
    }
  }

  @override
  Future<ProProfile> profile(String handle) async {
    final List<FeedVideo> posts =
        _visible(demoFeed.where((FeedVideo v) => v.handle == handle));
    if (posts.isEmpty) throw ApiException('Uzman bulunamadı.');
    final FeedVideo first = posts.first;
    final int userId = _demoUserId(first);
    final ({double avg, int count}) rating = demoReviewStats(userId);
    return ProProfile(
      ratingAvg: rating.avg,
      ratingCount: rating.count,
      userId: userId,
      handle: handle,
      displayName: first.proName,
      professionTitle: first.category,
      city: first.city,
      isVerifiedPro: first.verifiedKyc,
      followersCount: 120 + userId * 37 + (_following.contains(userId) ? 1 : 0),
      postsCount: posts.length,
      likesTotal: posts.fold<int>(0, (int a, FeedVideo v) => a + v.likesCount),
      isFollowing: _following.contains(userId),
      isBlocked: _blocked.contains(userId),
      isMe: false,
      posts: posts,
      // Demo: the best level any clip reaches (likes only; no job count).
      giftLevel: _demoBestGiftLevel(posts),
    );
  }

  /// Same thresholds as includes/post_gifts.php; demo pros have no job count.
  static String? _demoBestGiftLevel(List<FeedVideo> posts) {
    if (posts.isEmpty || !posts.first.verifiedKyc) return null;
    final int best = posts
        .map((FeedVideo v) => v.likesCount)
        .fold<int>(0, (int a, int b) => a > b ? a : b);
    if (best >= 10000) return 'GOLD';
    if (best >= 1000) return 'SILVER';
    if (best >= 100) return 'BRONZE';
    return null;
  }

  @override
  Future<void> block(int userId) async {
    _blocked.add(userId);
    _following.remove(userId);
  }

  @override
  Future<void> unblock(int userId) async => _blocked.remove(userId);

  @override
  Future<List<BlockedUser>> blocked() async => <BlockedUser>[
        for (final int id in _blocked)
          if (id >= 1 && id <= demoFeed.length)
            BlockedUser(
                userId: id,
                displayName: demoFeed[id - 1].proName,
                handle: '@${demoFeed[id - 1].handle}'),
      ];

  @override
  Future<List<FeedVideo>> saved() async =>
      _visible(demoFeed.where((FeedVideo v) => _saved.contains(v.id)));

  @override
  Future<List<FeedVideo>> liked() async =>
      _visible(demoFeed.where((FeedVideo v) => _liked.contains(v.id)));

  @override
  Future<void> deletePost(String postId) async {
    if (_deleted.contains(postId)) throw ApiException('Paylaşım bulunamadı.');
    _deleted.add(postId);
    _edits.remove(postId);
    _saved.remove(postId);
  }

  @override
  Future<void> updatePost(String postId,
      {required String title,
      required String description,
      required int priceKurus}) async {
    if (_deleted.contains(postId)) throw ApiException('Paylaşım bulunamadı.');
    final Map<String, String> errors = validatePostEdit(
        title: title, description: description, priceKurus: priceKurus);
    if (errors.isNotEmpty) throw ApiException(errors.values.first);
    _edits[postId] = (
      title: title.trim(),
      description: description.trim(),
      priceKurus: priceKurus
    );
  }

  @override
  Future<SocialState> state(List<String> ids) async => (
        liked: <String>{},
        saved: ids.where(_saved.contains).toSet(),
        following: <int>{},
      );

  /// Demo pros are users 1..n in [demoFeed] order (see [profile]).
  @override
  Future<List<FollowUser>> following() async => <FollowUser>[
        for (final int id in _following)
          if (id >= 1 && id <= demoFeed.length)
            FollowUser(
              userId: id,
              displayName: demoFeed[id - 1].proName,
              handle: '@${demoFeed[id - 1].handle}',
              canFollow: true,
              isFollowing: true,
            ),
      ];

  @override
  Future<List<FollowUser>> followers() async => const <FollowUser>[
        FollowUser(userId: 901, displayName: 'Zeynep K.'),
        FollowUser(
            userId: 3,
            displayName: 'Ali Çelik',
            handle: '@ali.tesisat',
            canFollow: true),
      ];
}

final Provider<SocialRepository> socialRepositoryProvider =
    Provider<SocialRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiSocialRepository(api) : DemoSocialRepository();
});
