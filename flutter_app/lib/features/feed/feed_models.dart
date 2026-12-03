import '../../core/professions.dart';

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
    this.viewsCount = 0,
    this.photos = const <String>[],
    this.proUserId,
    this.posterUrl,
    this.title = '',
    this.startingPriceKurus = 0,
    this.giftLevel,
    this.totalGiftCoins = 0,
    this.hlsUrl,
  });

  final String id;
  final String videoUrl;

  /// Adaptive stream (HLS master playlist) when the server has made one;
  /// [videoUrl] is always there as the fallback.
  final String? hlsUrl;
  final String proName;
  final String handle;
  final String category;
  final String caption;
  final String city;
  final double rating;
  final int likesCount;
  final bool verifiedKyc;
  final int commentsCount;

  /// Counted views (one per viewer per day, server side).
  final int viewsCount;

  /// Photo post (carousel): its photo URLs (or local paths), in order.
  /// Empty for a video post.
  final List<String> photos;

  bool get isPhoto => photos.isNotEmpty;

  /// Owner's user id (needed to follow them); null for demo/local items.
  final int? proUserId;

  /// Cover image (server `posterUrl`, or a local file for a fresh upload).
  final String? posterUrl;

  /// Editable fields (`skillTitle`, `startingPriceKurus`); the feed card shows
  /// [caption], which is the description or, when empty, the title.
  final String title;
  final int startingPriceKurus;

  /// Gift level the server computed (BRONZE / SILVER / GOLD, null = not yet;
  /// `features/gifts/post_gifts.dart`) and coins received so far.
  final String? giftLevel;
  final int totalGiftCoins;

  /// Same video with new text / price (own-post edit).
  FeedVideo copyWith(
          {String? title, String? description, int? startingPriceKurus}) =>
      FeedVideo(
        id: id,
        videoUrl: videoUrl,
        proName: proName,
        handle: handle,
        category: category,
        caption: description == null
            ? caption
            : (description.trim().isEmpty
                ? (title ?? this.title).trim()
                : description.trim()),
        city: city,
        rating: rating,
        likesCount: likesCount,
        verifiedKyc: verifiedKyc,
        commentsCount: commentsCount,
        viewsCount: viewsCount,
        photos: photos,
        proUserId: proUserId,
        posterUrl: posterUrl,
        title: title ?? this.title,
        startingPriceKurus: startingPriceKurus ?? this.startingPriceKurus,
        giftLevel: giftLevel,
        totalGiftCoins: totalGiftCoins,
        hlsUrl: hlsUrl,
      );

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
    // social.php sends kuruş; talent_feed.php sends TL with two decimals.
    final int priceKurus = int.tryParse(
            s(<String>['startingPriceKurus', 'starting_price_kurus'])) ??
        (((double.tryParse(
                        s(<String>['startingPriceTl', 'starting_price_tl'])) ??
                    0) *
                100)
            .round());
    return FeedVideo(
      id: s(<String>['id', 'talent_id']),
      videoUrl: s(<String>['video_url', 'videoUrl', 'media_url']),
      hlsUrl: s(<String>['hlsUrl', 'hls_url']).isEmpty
          ? null
          : s(<String>['hlsUrl', 'hls_url']),
      proName: s(<String>['pro_name', 'proName', 'name'],
          handle.isEmpty ? 'Uzman' : handle.replaceFirst('@', '')),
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
      photos: j['photos'] is List
          ? <String>[
              for (final Object? p in j['photos']! as List<Object?>)
                if (p is String && p.isNotEmpty) p
            ]
          : const <String>[],
      viewsCount: int.tryParse(
              s(<String>['viewsCount', 'views_count', 'views'], '0')) ??
          0,
      proUserId: int.tryParse(s(<String>['proUserId', 'pro_user_id'])),
      posterUrl: s(<String>['posterUrl', 'poster_url', 'thumbnail_url']).isEmpty
          ? null
          : s(<String>['posterUrl', 'poster_url', 'thumbnail_url']),
      title: title,
      startingPriceKurus: priceKurus,
      giftLevel: s(<String>['giftLevel', 'gift_level']).isEmpty
          ? null
          : s(<String>['giftLevel', 'gift_level']),
      totalGiftCoins: int.tryParse(
              s(<String>['totalGiftCoins', 'total_gift_coins'], '0')) ??
          0,
    );
  }
}

/// Backend cluster code -> label shown on the video.
String clusterLabel(String code) => professionClusterLabel(code);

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
