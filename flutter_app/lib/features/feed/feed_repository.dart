import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../upload/upload_repository.dart';
import 'feed_models.dart';

/// Backend path for the video feed. Override with `--dart-define=USTANOMI_FEED_PATH=...`
/// once the live API route is confirmed.
const String kFeedPath = String.fromEnvironment('USTANOMI_FEED_PATH',
    defaultValue: '/api/talent_feed.php');

class FeedRepository {
  FeedRepository(this._api);
  final ApiClient _api;

  /// Live feed when an API base is configured, demo content otherwise.
  /// A configured client never falls back to demo: failures propagate as
  /// [ApiException] so the screen shows "Akış yüklenemedi" with a retry, and an
  /// empty server list stays empty.
  Future<List<FeedVideo>> fetchFeed() async {
    if (!_api.isConfigured) return demoFeed;
    final Object? data = await _api.get(kFeedPath);
    final Object? list =
        data is Map ? (data['talents'] ?? data['items']) : data;
    if (list is! List) {
      throw ApiException('Akış beklenmeyen biçimde geldi.');
    }
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            FeedVideo.fromJson(m.cast<String, Object?>()))
        .where((FeedVideo v) => v.videoUrl.isNotEmpty)
        .toList(growable: false);
  }
}

final Provider<FeedRepository> feedRepositoryProvider =
    Provider<FeedRepository>(
        (Ref ref) => FeedRepository(ref.watch(apiClientProvider)));

/// Server (or demo) feed; invalidate this to retry.
final FutureProvider<List<FeedVideo>> remoteFeedProvider =
    FutureProvider<List<FeedVideo>>(
        (Ref ref) => ref.watch(feedRepositoryProvider).fetchFeed());

/// Own-post edits and deletions made this session, by post id: a [FeedVideo]
/// replaces the server copy, `null` hides it. Every list (feed, profile grid,
/// saved) applies this so nothing has to refetch mid-scroll.
class PostOverrides extends Notifier<Map<String, FeedVideo?>> {
  @override
  Map<String, FeedVideo?> build() => const <String, FeedVideo?>{};

  void deleted(String id) => state = <String, FeedVideo?>{...state, id: null};
  void edited(FeedVideo v) => state = <String, FeedVideo?>{...state, v.id: v};

  /// [videos] with this session's deletions removed and edits applied.
  static List<FeedVideo> apply(
      Map<String, FeedVideo?> overrides, List<FeedVideo> videos) {
    if (overrides.isEmpty) return videos;
    return <FeedVideo>[
      for (final FeedVideo v in videos)
        if (!overrides.containsKey(v.id))
          v
        else if (overrides[v.id] != null)
          overrides[v.id]!,
    ];
  }
}

final NotifierProvider<PostOverrides, Map<String, FeedVideo?>>
    postOverridesProvider =
    NotifierProvider<PostOverrides, Map<String, FeedVideo?>>(PostOverrides.new);

/// What the feed shows: the user's own uploads first, then the remote feed.
/// Kept separate so a new upload does not refetch the network feed.
final Provider<AsyncValue<List<FeedVideo>>> feedProvider =
    Provider<AsyncValue<List<FeedVideo>>>((Ref ref) {
  final List<FeedVideo> mine = ref.watch(myUploadsProvider);
  final Map<String, FeedVideo?> overrides = ref.watch(postOverridesProvider);
  return ref.watch(remoteFeedProvider).whenData((List<FeedVideo> remote) =>
      PostOverrides.apply(overrides, <FeedVideo>[...mine, ...remote]));
});

// Demo clips (H.264 MP4, byte-range capable). Big Buck Bunny and Sintel are
// (c) Blender Foundation, CC-BY 3.0. The old gtv-videos-bucket returns 403.
const String _tv = 'https://test-videos.co.uk/vids';

const List<FeedVideo> demoFeed = <FeedVideo>[
  FeedVideo(
      id: 'd1',
      videoUrl: '$_tv/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4',
      proName: 'Mehmet Kaya',
      handle: 'mehmet.elektrik',
      category: 'Elektrik',
      caption: 'Sigorta panosu yenileme, 2 saatte teslim.',
      city: 'İstanbul',
      rating: 4.9,
      likesCount: 1240,
      verifiedKyc: true,
      commentsCount: 1), // matches DemoSocialRepository's seeded comment
  FeedVideo(
      id: 'd2',
      videoUrl: '$_tv/sintel/mp4/h264/360/Sintel_360_10s_1MB.mp4',
      proName: 'Ayşe Demir',
      handle: 'ayse.boya',
      category: 'Boya & Badana',
      caption: 'Salon boyası: önce / sonra.',
      city: 'Ankara',
      rating: 4.8,
      likesCount: 980,
      verifiedKyc: true),
  FeedVideo(
      id: 'd3',
      videoUrl: '$_tv/jellyfish/mp4/h264/360/Jellyfish_360_10s_1MB.mp4',
      proName: 'Ali Çelik',
      handle: 'ali.tesisat',
      category: 'Tesisat',
      caption: 'Kaçak tespiti kırmadan, kameralı.',
      city: 'İzmir',
      rating: 4.7,
      likesCount: 2310,
      verifiedKyc: false),
  FeedVideo(
      id: 'd4',
      videoUrl: 'https://download.samplelib.com/mp4/sample-5s.mp4',
      proName: 'Zeynep Arslan',
      handle: 'zeynep.montaj',
      category: 'Mobilya Montaj',
      caption: 'Gardırop montajı hızlandırılmış.',
      city: 'Bursa',
      rating: 5.0,
      likesCount: 3105,
      verifiedKyc: true),
];
