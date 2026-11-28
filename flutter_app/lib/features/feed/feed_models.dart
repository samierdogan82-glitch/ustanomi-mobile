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

  /// Tolerant parser: accepts snake_case or camelCase keys from the backend.
  factory FeedVideo.fromJson(Map<String, Object?> j) {
    String s(List<String> keys, [String fallback = '']) {
      for (final String k in keys) {
        final Object? v = j[k];
        if (v != null && '$v'.isNotEmpty) return '$v';
      }
      return fallback;
    }

    return FeedVideo(
      id: s(<String>['id', 'talent_id']),
      videoUrl: s(<String>['video_url', 'videoUrl', 'media_url']),
      proName: s(<String>['pro_name', 'proName', 'name'], 'Usta'),
      handle: s(<String>['handle', 'username']),
      category: s(<String>['category']),
      caption: s(<String>['caption', 'title', 'description']),
      city: s(<String>['city']),
      rating: double.tryParse(s(<String>['rating'], '0')) ?? 0,
      likesCount: int.tryParse(
              s(<String>['likes_count', 'likesCount', 'likes'], '0')) ??
          0,
      verifiedKyc: s(<String>['verified_kyc', 'verifiedKyc']) == 'true' ||
          s(<String>['verified_kyc', 'verifiedKyc']) == '1',
    );
  }
}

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
