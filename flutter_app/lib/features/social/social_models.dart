import '../feed/feed_models.dart';
import '../messages/messages_models.dart' show parseServerTime;

class VideoComment {
  const VideoComment({
    required this.id,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.authorHandle,
    this.mine = false,
  });

  final int id;
  final String authorName;
  final String? authorHandle;
  final String body;
  final DateTime createdAt;
  final bool mine;

  factory VideoComment.fromJson(Map<String, Object?> j) => VideoComment(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        authorName: '${j['authorName'] ?? 'Kullanıcı'}',
        authorHandle: j['authorHandle'] as String?,
        body: '${j['body'] ?? ''}',
        createdAt: parseServerTime(j['createdAt']),
        mine: j['mine'] == true,
      );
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
