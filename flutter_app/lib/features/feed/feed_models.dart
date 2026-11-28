/// One short video in the feed: a pro showing their work.
class FeedVideo {
  const FeedVideo({
    required this.id,
    required this.videoUrl,
    required this.proName,
    required this.handle,
    required this.category,
    required this.caption,
    required this.city,
    required this.rating,
    required this.likesCount,
    required this.verifiedKyc,
    this.commentsCount = 0,
    this.proUserId,
    this.posterUrl,
  });

  final String id;
  final String videoUrl;
  final String proName;
  final String handle;
  final String category;
  final String caption;
  final String city;
  final double rating;
  final int likesCount;
  final bool verifiedKyc;
  final int commentsCount;

  /// Owner's user id (needed to follow them); null for demo/local items.
  final int? proUserId;

  /// Cover image (server `posterUrl`, or a local file for a fresh upload).
  final String? posterUrl;

  /// Tolerant parser: accepts snake_case or camelCase keys from the backend.
  factory FeedVideo.fromJson(Map<String, Object?> j) {
    String s(List<String> keys, [String fallback = '']) {
      for (final String k in keys) {
        final Object? v = j[k];
        if (v != null && '$v'.isNotEmpty) return '$v';
      }
      return fallback;
    }

    // talent_feed.php sends proHandle as "@name".
    final String handle =
        s(<String>['handle', 'proHandle', 'pro_handle', 'username']);
    final String title = s(<String>['skillTitle', 'skill_title', 'title']);
    return FeedVideo(
      id: s(<String>['id', 'talent_id']),
      videoUrl: s(<String>['video_url', 'videoUrl', 'media_url']),
      proName: s(<String>['pro_name', 'proName', 'name'],
          handle.isEmpty ? 'Usta' : handle.replaceFirst('@', '')),
      handle: handle.replaceFirst('@', ''),
      category: s(<String>['category'],
          clusterLabel(s(<String>['clusterCode', 'cluster_code']))),
      caption: s(<String>['caption', 'description'], title),
      city: s(<String>['city']),
      rating: double.tryParse(s(<String>['rating'], '0')) ?? 0,
      likesCount: int.tryParse(
              s(<String>['likes_count', 'likesCount', 'likes'], '0')) ??
          0,
      verifiedKyc: s(<String>['verified_kyc', 'verifiedKyc']) == 'true' ||
          s(<String>['verified_kyc', 'verifiedKyc']) == '1',
      commentsCount:
          int.tryParse(s(<String>['commentsCount', 'comments_count'], '0')) ??
              0,
      proUserId: int.tryParse(s(<String>['proUserId', 'pro_user_id'])),
      posterUrl: s(<String>['posterUrl', 'poster_url', 'thumbnail_url']).isEmpty
          ? null
          : s(<String>['posterUrl', 'poster_url', 'thumbnail_url']),
    );
  }
}

/// Backend cluster code -> label shown on the video.
String clusterLabel(String code) => switch (code) {
      'HOME_TECH' => 'Teknik Servis',
      'RENOVATION' => 'Tadilat',
      'HOME_SERVICES' => 'Ev Hizmetleri',
      _ => '',
    };

/// Compact Turkish count: 1240 -> 1,2B, 2_300_000 -> 2,3M.
String formatCompactCount(int n) {
  String one(double v) {
    final String t = v.toStringAsFixed(1).replaceAll('.', ',');
    return t.endsWith(',0') ? t.substring(0, t.length - 2) : t;
  }

  if (n >= 1000000) return '${one(n / 1000000)}M';
  if (n >= 1000) return '${one(n / 1000)}B';
  return '$n';
}
