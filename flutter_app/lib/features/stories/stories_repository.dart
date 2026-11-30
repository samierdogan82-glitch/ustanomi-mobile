import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'stories_models.dart';

const String kStoriesPath = String.fromEnvironment('USTANOMI_STORIES_PATH',
    defaultValue: '/api/stories.php');

const Duration kStoryVideoMax = Duration(seconds: 15);

class StoryDraft {
  const StoryDraft({
    required this.filePath,
    required this.isVideo,
    required this.caption,
    this.duration,
  });
  final String filePath;
  final bool isVideo;
  final String caption;
  final Duration? duration;
}

abstract interface class StoriesRepository {
  Future<List<StoryGroup>> feed();
  Future<void> markViewed(int storyId);
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress});
  Future<void> delete(int storyId);
}

class ApiStoriesRepository implements StoriesRepository {
  ApiStoriesRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<StoryGroup>> feed() async {
    final Object? r = await _api
        .get(kStoriesPath, query: <String, Object?>{'action': 'feed'});
    final Object? groups = r is Map ? r['groups'] : null;
    return groups is List
        ? groups
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                StoryGroup.fromJson(m.cast<String, Object?>()))
            .where((StoryGroup g) => g.stories.isNotEmpty)
            .toList(growable: false)
        : const <StoryGroup>[];
  }

  @override
  Future<void> markViewed(int storyId) => _api.post(
      kStoriesPath, <String, Object?>{'action': 'view', 'storyId': storyId});

  @override
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress}) async {
    final Object? r = await _api.upload(
      kStoriesPath,
      fileField: 'media',
      filePath: draft.filePath,
      fields: <String, Object?>{
        'action': 'create',
        'caption': draft.caption,
        if (draft.duration != null)
          'durationMs': draft.duration!.inMilliseconds,
      },
      onProgress: onProgress,
    );
    final Object? s = r is Map ? r['story'] : null;
    if (s is! Map) throw ApiException('Hikâye paylaşılamadı.');
    return StoryItem.fromJson(s.cast<String, Object?>());
  }

  @override
  Future<void> delete(int storyId) => _api.post(
      kStoriesPath, <String, Object?>{'action': 'delete', 'storyId': storyId});
}

/// Demo: two pros with stories, plus whatever the user posts this session.
class DemoStoriesRepository implements StoriesRepository {
  DemoStoriesRepository() {
    final DateTime now = DateTime.now();
    StoryItem img(int id, String seed, String caption, int hoursAgo) =>
        StoryItem(
          id: id,
          isVideo: false,
          mediaUrl: 'https://picsum.photos/seed/$seed/720/1280',
          duration: const Duration(seconds: 5),
          caption: caption,
          createdAt: now.subtract(Duration(hours: hoursAgo)),
          seen: false,
        );
    _groups = <StoryGroup>[
      StoryGroup(
        proUserId: 2,
        handle: '@mehmet.elektrik',
        displayName: 'Mehmet Kaya',
        isVerified: true,
        isMe: false,
        stories: <StoryItem>[
          img(101, 'pano1', 'Bugünkü pano yenileme, öncesi', 3),
          img(102, 'pano2', 've sonrası ✨', 2),
          StoryItem(
            id: 103,
            isVideo: true,
            mediaUrl:
                'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4',
            duration: const Duration(seconds: 10),
            caption: 'Kısa bir test',
            createdAt: now.subtract(const Duration(hours: 1)),
            seen: false,
          ),
        ],
      ),
      StoryGroup(
        proUserId: 4,
        handle: '@zeynep.montaj',
        displayName: 'Zeynep Arslan',
        isVerified: true,
        isMe: false,
        stories: <StoryItem>[img(201, 'montaj1', 'Mutfak montajı bitti', 5)],
      ),
    ];
  }

  late List<StoryGroup> _groups;
  int _nextId = 900;

  @override
  Future<List<StoryGroup>> feed() async => List<StoryGroup>.of(_groups);

  @override
  Future<void> markViewed(int storyId) async {
    _groups = _groups.map((StoryGroup g) => g.markSeen(storyId)).toList();
  }

  @override
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress}) async {
    for (int i = 1; i <= 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      onProgress?.call(i / 5);
    }
    final StoryItem s = StoryItem(
      id: _nextId++,
      isVideo: draft.isVideo,
      mediaUrl: draft.filePath,
      duration: draft.isVideo
          ? (draft.duration ?? kStoryVideoMax)
          : const Duration(seconds: 5),
      caption: draft.caption,
      createdAt: DateTime.now(),
      seen: true,
    );
    final int mine = _groups.indexWhere((StoryGroup g) => g.isMe);
    if (mine >= 0) {
      final StoryGroup g = _groups[mine];
      _groups[mine] = StoryGroup(
          proUserId: g.proUserId,
          handle: g.handle,
          displayName: g.displayName,
          isVerified: g.isVerified,
          isMe: true,
          stories: <StoryItem>[...g.stories, s]);
    } else {
      _groups.insert(
          0,
          StoryGroup(
              proUserId: 1,
              handle: '@siz',
              displayName: 'Siz',
              isVerified: false,
              isMe: true,
              stories: <StoryItem>[s]));
    }
    return s;
  }

  @override
  Future<void> delete(int storyId) async {
    _groups = _groups
        .map((StoryGroup g) => StoryGroup(
            proUserId: g.proUserId,
            handle: g.handle,
            displayName: g.displayName,
            isVerified: g.isVerified,
            isMe: g.isMe,
            stories:
                g.stories.where((StoryItem s) => s.id != storyId).toList()))
        .where((StoryGroup g) => g.stories.isNotEmpty)
        .toList();
  }
}

final Provider<StoriesRepository> storiesRepositoryProvider =
    Provider<StoriesRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiStoriesRepository(api) : DemoStoriesRepository();
});

final FutureProvider<List<StoryGroup>> storiesFeedProvider =
    FutureProvider<List<StoryGroup>>(
        (Ref ref) => ref.watch(storiesRepositoryProvider).feed());
