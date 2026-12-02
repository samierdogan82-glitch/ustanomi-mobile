import '../feed/feed_models.dart';
import '../messages/messages_models.dart' show parseServerTime;
import 'pro_details.dart';

class VideoComment {
  const VideoComment({
    required this.id,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.authorHandle,
    this.mine = false,
    this.parentId,
    this.likesCount = 0,
    this.repliesCount = 0,
    this.likedByMe = false,
    this.pinned = false,
  });

  final int id;
  final String authorName;
  final String? authorHandle;
  final String body;
  final DateTime createdAt;
  final bool mine;

  /// Top-level comment this reply belongs to; null for a top-level comment.
  final int? parentId;
  final int likesCount;
  final int repliesCount;
  final bool likedByMe;

  /// Pinned by the video's owner; shown first.
  final bool pinned;

  bool get isReply => parentId != null;

  VideoComment copyWith(
          {int? likesCount,
          int? repliesCount,
          bool? likedByMe,
          bool? pinned}) =>
      VideoComment(
        id: id,
        authorName: authorName,
        authorHandle: authorHandle,
        body: body,
        createdAt: createdAt,
        mine: mine,
        parentId: parentId,
        likesCount: likesCount ?? this.likesCount,
        repliesCount: repliesCount ?? this.repliesCount,
        likedByMe: likedByMe ?? this.likedByMe,
        pinned: pinned ?? this.pinned,
      );

  factory VideoComment.fromJson(Map<String, Object?> j) {
    int n(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    final int parent = n('parentId');
    return VideoComment(
      id: n('id'),
      authorName: '${j['authorName'] ?? 'Kullanıcı'}',
      authorHandle: j['authorHandle'] as String?,
      body: '${j['body'] ?? ''}',
      createdAt: parseServerTime(j['createdAt']),
      mine: j['mine'] == true,
      parentId: parent > 0 ? parent : null,
      likesCount: n('likesCount'),
      repliesCount: n('repliesCount'),
      likedByMe: j['likedByMe'] == true,
      pinned: j['pinned'] == true,
    );
  }
}

class ProProfile {
  const ProProfile({
    required this.userId,
    required this.handle,
    required this.displayName,
    required this.professionTitle,
    required this.city,
    required this.isVerifiedPro,
    required this.followersCount,
    required this.postsCount,
    required this.likesTotal,
    required this.isFollowing,
    required this.isMe,
    required this.posts,
    this.isBlocked = false,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.details,
  });

  final int userId;
  final String handle; // without '@'
  final String displayName;
  final String professionTitle;
  final String city;
  final bool isVerifiedPro;
  final int followersCount;
  final int postsCount;
  final int likesTotal;
  final bool isFollowing;

  /// The signed-in user blocked this pro (the reverse case is a 404).
  final bool isBlocked;
  final bool isMe;
  final List<FeedVideo> posts;

  /// `pro_social_profiles.rating_avg / rating_count` (visible job reviews).
  final double ratingAvg;
  final int ratingCount;

  /// Working hours and price list; null when the server sent none.
  final ProDetails? details;

  ProProfile copyWith(
          {bool? isFollowing, int? followersCount, bool? isBlocked}) =>
      ProProfile(
        userId: userId,
        handle: handle,
        displayName: displayName,
        professionTitle: professionTitle,
        city: city,
        isVerifiedPro: isVerifiedPro,
        followersCount: followersCount ?? this.followersCount,
        postsCount: postsCount,
        likesTotal: likesTotal,
        isFollowing: isFollowing ?? this.isFollowing,
        isBlocked: isBlocked ?? this.isBlocked,
        isMe: isMe,
        posts: posts,
        ratingAvg: ratingAvg,
        ratingCount: ratingCount,
        details: details,
      );

  factory ProProfile.fromJson(Map<String, Object?> p, List<FeedVideo> posts) {
    int n(String k) => int.tryParse('${p[k] ?? 0}') ?? 0;
    return ProProfile(
      userId: n('userId'),
      handle: '${p['handle'] ?? ''}'.replaceFirst('@', ''),
      displayName: '${p['displayName'] ?? ''}',
      professionTitle: '${p['professionTitle'] ?? ''}',
      city: '${p['city'] ?? ''}',
      isVerifiedPro: p['isVerifiedPro'] == true,
      followersCount: n('followersCount'),
      postsCount: n('postsCount'),
      likesTotal: n('likesTotal'),
      isFollowing: p['isFollowing'] == true,
      isBlocked: p['isBlocked'] == true,
      isMe: p['isMe'] == true,
      posts: posts,
      ratingAvg: double.tryParse('${p['ratingAvg'] ?? 0}') ?? 0,
      ratingCount: n('ratingCount'),
      details: ProDetails.fromJson(p),
    );
  }
}

/// A user the signed-in user blocked (GET social.php?action=blocked).
class BlockedUser {
  const BlockedUser(
      {required this.userId, required this.displayName, this.handle});

  final int userId;
  final String displayName;
  final String? handle; // with '@'

  factory BlockedUser.fromJson(Map<String, Object?> j) => BlockedUser(
        userId: int.tryParse('${j['userId'] ?? 0}') ?? 0,
        displayName: '${j['displayName'] ?? 'Kullanıcı'}',
        handle: j['handle'] as String?,
      );
}

/// A person in "Takipçiler" / "Takip edilenler". Customers have no handle
/// and cannot be followed ([canFollow] false).
class FollowUser {
  const FollowUser({
    required this.userId,
    required this.displayName,
    this.handle,
    this.avatarUrl,
    this.canFollow = false,
    this.isFollowing = false,
  });

  final int userId;
  final String displayName;
  final String? handle; // with '@'
  final String? avatarUrl;
  final bool canFollow;
  final bool isFollowing;

  factory FollowUser.fromJson(Map<String, Object?> j) {
    final String? handle = j['handle'] as String?;
    final String? avatar = j['avatarUrl'] as String?;
    return FollowUser(
      userId: int.tryParse('${j['userId'] ?? 0}') ?? 0,
      displayName: '${j['displayName'] ?? 'Kullanıcı'}',
      handle: handle == null || handle.isEmpty ? null : handle,
      avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
      canFollow: j['canFollow'] == true,
      isFollowing: j['isFollowing'] == true,
    );
  }
}

/// "2 dk", "3 sa", "5 g" — compact relative time for comments.
String relativeTimeTr(DateTime t, {DateTime? now}) {
  final Duration d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'şimdi';
  if (d.inHours < 1) return '${d.inMinutes} dk';
  if (d.inDays < 1) return '${d.inHours} sa';
  if (d.inDays < 7) return '${d.inDays} g';
  return '${(d.inDays / 7).floor()} hf';
}
