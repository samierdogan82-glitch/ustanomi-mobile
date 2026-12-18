import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../social/linked_text.dart';
import '../upload/upload_repository.dart';
import 'feed_models.dart';

/// Backend path for the video feed. Override with `--dart-define=USTANOMI_FEED_PATH=...`
/// once the live API route is confirmed.
const String kFeedPath = String.fromEnvironment('USTANOMI_FEED_PATH',
    defaultValue: '/api/talent_feed.php');

/// The two feed tabs: "Senin için" (trending) and "Takip" (followed pros).
enum FeedScope {
  forYou('foryou'),
  following('following');

  const FeedScope(this.wire);

  /// Value of the `scope` query parameter on talent_feed.php.
  final String wire;
}

/// One page of the feed; [nextCursor] is null on the last page.
class FeedPage {
  const FeedPage(this.items, {this.nextCursor});
  final List<FeedVideo> items;
  final String? nextCursor;
  bool get hasMore => nextCursor != null;
}

class FeedRepository {
  FeedRepository(this._api);
  final ApiClient _api;

  /// Live feed when an API base is configured, demo content otherwise.
  /// A configured client never falls back to demo: failures propagate as
  /// [ApiException] so the screen shows "Akış yüklenemedi" with a retry, and an
  /// empty server list stays empty.
  Future<List<FeedVideo>> fetchFeed() async => (await fetchPage()).items;

  /// One page of [scope], starting at [cursor] (null = first page).
  /// Demo has no follow graph behind its clips, so its "Takip" tab is empty.
  /// [tag] (normalized, without '#') narrows to the hashtag page.
  Future<FeedPage> fetchPage(
      {FeedScope scope = FeedScope.forYou, String? cursor, String? tag}) async {
    if (!_api.isConfigured) {
      if (scope != FeedScope.forYou) return const FeedPage(<FeedVideo>[]);
      return FeedPage(tag == null
          ? demoFeed
          : demoFeed
              .where((FeedVideo v) => parseLinkedText('${v.title} ${v.caption}')
                  .any((TextPart p) => p is TagPart && p.tag == tag))
              .toList(growable: false));
    }
    final Object? data = await _api.get(kFeedPath, query: <String, Object?>{
      if (scope != FeedScope.forYou) 'scope': scope.wire,
      if (cursor != null) 'cursor': cursor,
      if (tag != null) 'tag': tag,
    });
    final Object? list =
        data is Map ? (data['talents'] ?? data['items']) : data;
    if (list is! List) {
      throw ApiException('Akış beklenmeyen biçimde geldi.');
    }
    final Object? next = data is Map ? data['nextCursor'] : null;
    return FeedPage(
      list
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) =>
              FeedVideo.fromJson(m.cast<String, Object?>()))
          // A post needs something to show: a video or its photos.
          .where((FeedVideo v) => v.videoUrl.isNotEmpty || v.isPhoto)
          .toList(growable: false),
      nextCursor: next == null || '$next'.isEmpty ? null : '$next',
    );
  }

  /// Reports one view of server post [postId]. The server dedupes per viewer
  /// per day and ignores the owner's own views; demo has nothing to count.
  Future<void> recordView(int postId) async {
    if (!_api.isConfigured) return;
    await _api.post(kFeedPath, <String, Object?>{
      'action': 'record_view',
      'talentPostId': postId,
    });
  }

  /// Reports how long server post [postId] stayed on screen. The server
  /// keeps the longest watch per viewer per day and decides on its own
  /// whether the video was finished.
  Future<void> recordWatch(int postId, int watchedMs) async {
    if (!_api.isConfigured) return;
    await _api.post(kFeedPath, <String, Object?>{
      'action': 'record_watch',
      'talentPostId': postId,
      'watchedMs': watchedMs,
    });
  }
}

final Provider<FeedRepository> feedRepositoryProvider =
    Provider<FeedRepository>(
        (Ref ref) => FeedRepository(ref.watch(apiClientProvider)));

/// How long a video must stay on screen before it counts as a view.
const Duration kViewThreshold = Duration(seconds: 2);

/// Shorter than this on screen is a swipe past, not a watch.
const Duration kWatchMinimum = Duration(seconds: 1);

/// Sends each server video's view at most once per app session, so swiping
/// back and forth does not spam the endpoint. Failures are dropped: a view
/// count is not worth a retry or a snackbar.
class ViewRecorder {
  ViewRecorder(this._repo);
  final FeedRepository _repo;
  final Set<String> _sent = <String>{};

  /// Whether [videoId] is sent: server ids only (not demo `d1` / `local_`).
  Future<bool> record(String videoId) async {
    final int? id = int.tryParse(videoId);
    if (id == null || id <= 0 || !_sent.add(videoId)) return false;
    try {
      await _repo.recordView(id);
    } on ApiException {
      // Counted or not, never retried this session.
    }
    return true;
  }

  /// Whether the watch of [videoId] is sent: server ids only, and at least
  /// [kWatchMinimum] on screen. May be sent again with a longer time; the
  /// server keeps the longest. Failures are dropped like views.
  Future<bool> recordWatch(String videoId, Duration watched) async {
    final int? id = int.tryParse(videoId);
    if (id == null || id <= 0 || watched < kWatchMinimum) return false;
    try {
      await _repo.recordWatch(id, watched.inMilliseconds);
    } on ApiException {
      // Not worth a retry.
    }
    return true;
  }
}

/// Fires [onView] once a video has stayed on screen for [threshold]. Moving
/// to another video, or hiding the app / tab, cancels the pending view;
/// showing it again restarts the wait.
///
/// It also adds up how long each video was actually visible and reports it
/// through [onWatched] when the video is left, when the app is hidden (it
/// may never come back) and on dispose. A report is the total so far, so a
/// later one for the same video is never shorter.
class ViewWatch {
  ViewWatch(this.onView,
      {this.threshold = kViewThreshold,
      this.onWatched,
      DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final void Function(String id) onView;
  final void Function(String id, Duration watched)? onWatched;
  final Duration threshold;
  final DateTime Function() _now;
  Timer? _timer;
  String? _id;
  bool _visible = true;

  /// Visible time of [_id] so far, and when the current stretch began.
  Duration _watched = Duration.zero;
  DateTime? _since;

  /// The video now on screen; null when there is none.
  void show(String? id) {
    if (id == _id) return;
    _report();
    _id = id;
    _watched = Duration.zero;
    _arm();
  }

  void setVisible(bool visible) {
    if (visible == _visible) return;
    if (!visible) _report();
    _visible = visible;
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    _since = null;
    final String? id = _id;
    if (!_visible || id == null) return;
    _since = _now();
    _timer = Timer(threshold, () => onView(id));
  }

  /// Closes the running stretch and reports the total for the current video.
  void _report() {
    final DateTime? since = _since;
    if (since != null) {
      _watched += _now().difference(since);
      _since = null;
    }
    final String? id = _id;
    if (id != null && _watched > Duration.zero) onWatched?.call(id, _watched);
  }

  void dispose() {
    _timer?.cancel();
    _report();
  }
}

final Provider<ViewRecorder> viewRecorderProvider = Provider<ViewRecorder>(
    (Ref ref) => ViewRecorder(ref.watch(feedRepositoryProvider)));

/// Paged server (or demo) feed per tab; invalidate to retry or refresh.
class FeedController extends AsyncNotifier<FeedPage> {
  FeedController(this.scope);
  final FeedScope scope;
  bool _loadingMore = false;

  @override
  Future<FeedPage> build() {
    // "Takip" depends on who is signed in: refetch on login / logout / switch.
    if (scope == FeedScope.following) {
      ref.watch(authControllerProvider.select((AuthState a) => a.user?.id));
    }
    return ref.watch(feedRepositoryProvider).fetchPage(scope: scope);
  }

  /// Appends the next page; no-op while one is loading or on the last page.
  /// A failed page keeps what is shown; the next swipe near the end retries.
  Future<void> loadMore() async {
    final FeedPage? current = state.value;
    if (_loadingMore || current == null || !current.hasMore) return;
    _loadingMore = true;
    try {
      final FeedPage next = await ref
          .read(feedRepositoryProvider)
          .fetchPage(scope: scope, cursor: current.nextCursor);
      // A refresh may have replaced the list meanwhile; drop this page then.
      if (!ref.mounted || !identical(state.value, current)) return;
      // Trending order can shift between pages: never show a video twice.
      final Set<String> seen = <String>{
        for (final FeedVideo v in current.items) v.id
      };
      state = AsyncData<FeedPage>(FeedPage(
        <FeedVideo>[
          ...current.items,
          ...next.items.where((FeedVideo v) => seen.add(v.id)),
        ],
        nextCursor: next.nextCursor,
      ));
    } on ApiException {
      // Keep the current list.
    } finally {
      _loadingMore = false;
    }
  }
}

final remoteFeedProvider =
    AsyncNotifierProvider.family<FeedController, FeedPage, FeedScope>(
        FeedController.new);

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

/// What a feed tab shows. "Senin için" puts the user's own uploads first.
/// Kept separate so a new upload does not refetch the network feed.
final feedProvider = Provider.family<AsyncValue<List<FeedVideo>>, FeedScope>(
    (Ref ref, FeedScope scope) {
  final List<FeedVideo> mine = scope == FeedScope.forYou
      ? ref.watch(myUploadsProvider)
      : const <FeedVideo>[];
  final Map<String, FeedVideo?> overrides = ref.watch(postOverridesProvider);
  // Once the server lists a fresh upload, the local copy steps aside, so a
  // refresh never shows the same post twice.
  return ref
      .watch(remoteFeedProvider(scope))
      .whenData((FeedPage page) => PostOverrides.apply(overrides, <FeedVideo>[
            for (final FeedVideo v in mine)
              if (!page.items.any((FeedVideo s) => s.id == v.id)) v,
            ...page.items,
          ]));
});

// Demo clips (H.264 MP4, byte-range capable). Big Buck Bunny and Sintel are
// (c) Blender Foundation, CC-BY 3.0. The old gtv-videos-bucket returns 403.
const String _tv = 'https://test-videos.co.uk/vids';

/// Demo covers: real photographs served by Lorem Picsum (seeded, so each
/// clip keeps its picture). Demo only; real posts carry their own poster.
String demoCover(String seed, {int w = 720, int h = 900}) =>
    'https://picsum.photos/seed/ustanomi-$seed/$w/$h';

const List<FeedVideo> demoFeed = <FeedVideo>[
  FeedVideo(
      id: 'd1',
      videoUrl: '$_tv/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4',
      proName: 'Mehmet Kaya',
      handle: 'mehmet.elektrik',
      category: 'Elektrik',
      caption: 'Sigorta panosu yenileme, 2 saatte teslim. #elektrik #pano',
      city: 'İstanbul',
      rating: 4.9,
      likesCount: 1240,
      verifiedKyc: true,
      posterUrl: 'https://picsum.photos/seed/ustanomi-d1/720/900',
      commentsCount: 1), // matches DemoSocialRepository's seeded comment
  FeedVideo(
      id: 'd2',
      videoUrl: '$_tv/sintel/mp4/h264/360/Sintel_360_10s_1MB.mp4',
      proName: 'Ayşe Demir',
      handle: 'ayse.boya',
      category: 'Tadilat & Dekorasyon',
      caption: 'Salon boyası: önce / sonra. #boya #öncesonra',
      city: 'Konya',
      rating: 4.8,
      likesCount: 980,
      posterUrl: 'https://picsum.photos/seed/ustanomi-d2/720/900',
      verifiedKyc: true),
  FeedVideo(
      id: 'd3',
      videoUrl: '$_tv/jellyfish/mp4/h264/360/Jellyfish_360_10s_1MB.mp4',
      proName: 'Ali Çelik',
      handle: 'ali.tesisat',
      category: 'Tesisat',
      caption: 'Kaçak tespiti kırmadan, kameralı. #tesisat @mehmet.elektrik',
      city: 'İzmir',
      rating: 4.7,
      likesCount: 2310,
      posterUrl: 'https://picsum.photos/seed/ustanomi-d3/720/900',
      verifiedKyc: false),
  FeedVideo(
      id: 'd4',
      videoUrl: 'https://download.samplelib.com/mp4/sample-5s.mp4',
      proName: 'Zeynep Arslan',
      handle: 'zeynep.montaj',
      category: 'Özel Mobilya & İç Mimari',
      caption: 'Gömme gardırop için 3B tasarım.',
      city: 'Konya',
      rating: 5.0,
      likesCount: 3105,
      posterUrl: 'https://picsum.photos/seed/ustanomi-d4/720/900',
      verifiedKyc: true),
];
