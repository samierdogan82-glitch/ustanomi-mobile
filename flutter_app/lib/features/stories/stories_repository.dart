import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../social/social_models.dart' show FollowUser;
import '../auth/auth_controller.dart';
import 'stories_models.dart';

const String kStoriesPath = String.fromEnvironment('USTANOMI_STORIES_PATH',
    defaultValue: '/api/stories.php');

const Duration kStoryVideoMax = Duration(seconds: 15);

/// Who a story goes to.
enum StoryAudience { everyone, closeFriends }

/// Server error when a close-friends story is posted with an empty list.
const String kCloseFriendsEmpty = 'CLOSE_FRIENDS_EMPTY';

class StoryDraft {
  const StoryDraft({
    required this.filePath,
    required this.isVideo,
    required this.caption,
    this.duration,
    this.sticker,
    this.audience = StoryAudience.everyone,
    this.requestId,
  });
  final StorySticker? sticker;
  final StoryAudience audience;

  /// Same value on every retry of one publish: the server returns the story
  /// it already made instead of a second one.
  final String? requestId;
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

  /// Poll sticker: my vote (0 / 1); returns the new totals.
  Future<StoryPoll> vote(int storyId, int option);

  /// Question sticker: my answer.
  Future<void> answer(int storyId, String body);

  /// My own question sticker's answers, newest first.
  Future<List<StoryAnswer>> answers(int storyId);

  /// Who saw my story, newest first (owner only; server: action=viewers).
  Future<List<StoryViewer>> viewers(int storyId);

  /// My close-friends list (only I can see it).
  Future<List<FollowUser>> closeFriends();
  Future<void> setCloseFriend(int userId, {required bool on});

  /// [userId]'s highlights I may see (mine include empty ones).
  Future<List<StoryHighlight>> highlights(int userId);

  /// One highlight's stories I may see, ready for the story viewer.
  Future<({String title, StoryGroup group})> highlight(int id);

  /// My own stories, expired ones too (the source for highlights).
  Future<List<ArchivedStory>> archive();

  ///
  /// [requestId]: a retry with the same key returns the first highlight.
  Future<int> createHighlight(String title, List<int> storyIds,
      {int? coverStoryId, String? requestId});
  Future<void> updateHighlight(int id, {String? title, int? coverStoryId});
  Future<void> editHighlightItems(int id,
      {List<int> add = const <int>[], List<int> remove = const <int>[]});
  Future<void> deleteHighlight(int id);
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
        ? liveStoryGroups(groups
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                StoryGroup.fromJson(m.cast<String, Object?>()))
            .where((StoryGroup g) => g.stories.isNotEmpty)
            .toList(growable: false))
        : const <StoryGroup>[];
  }

  @override
  Future<List<StoryViewer>> viewers(int storyId) async {
    final Object? r = await _api.get(kStoriesPath,
        query: <String, Object?>{'action': 'viewers', 'storyId': storyId});
    final Object? l = r is Map ? r['viewers'] : null;
    return l is List
        ? <StoryViewer>[
            for (final Object? v in l)
              if (v is Map) StoryViewer.fromJson(v.cast<String, Object?>())
          ]
        : const <StoryViewer>[];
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
        if (draft.sticker != null)
          'sticker': jsonEncode(draft.sticker!.toJson()),
        'audience': draft.audience == StoryAudience.closeFriends
            ? 'CLOSE_FRIENDS'
            : 'PUBLIC',
        if (draft.requestId != null) 'clientRequestId': draft.requestId,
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

  @override
  Future<StoryPoll> vote(int storyId, int option) async {
    final Object? r = await _api.post(kStoriesPath, <String, Object?>{
      'action': 'vote',
      'storyId': storyId,
      'option': option,
    });
    return StoryPoll.fromJson(r is Map ? r['poll'] : null) ?? const StoryPoll();
  }

  @override
  Future<void> answer(int storyId, String body) => _api.post(kStoriesPath,
      <String, Object?>{'action': 'answer', 'storyId': storyId, 'body': body});

  @override
  Future<List<FollowUser>> closeFriends() async {
    final Object? r = await _api
        .get(kStoriesPath, query: <String, Object?>{'action': 'close_friends'});
    final Object? l = r is Map ? r['people'] : null;
    return l is List
        ? <FollowUser>[
            for (final Object? p in l)
              if (p is Map) FollowUser.fromJson(p.cast<String, Object?>())
          ]
        : const <FollowUser>[];
  }

  @override
  Future<List<StoryHighlight>> highlights(int userId) async {
    final Object? r = await _api.get(kStoriesPath,
        query: <String, Object?>{'action': 'highlights', 'userId': userId});
    final Object? l = r is Map ? r['highlights'] : null;
    return l is List
        ? <StoryHighlight>[
            for (final Object? h in l)
              if (h is Map) StoryHighlight.fromJson(h.cast<String, Object?>())
          ]
        : const <StoryHighlight>[];
  }

  @override
  Future<({String title, StoryGroup group})> highlight(int id) async {
    final Object? r = await _api.get(kStoriesPath,
        query: <String, Object?>{'action': 'highlight', 'id': id});
    final Object? g = r is Map ? r['group'] : null;
    final Object? h = r is Map ? r['highlight'] : null;
    if (g is! Map) throw ApiException('Öne çıkan bulunamadı.');
    return (
      title: h is Map ? '${h['title'] ?? ''}' : '',
      group: StoryGroup.fromJson(g.cast<String, Object?>()),
    );
  }

  @override
  Future<List<ArchivedStory>> archive() async {
    final Object? r = await _api
        .get(kStoriesPath, query: <String, Object?>{'action': 'archive'});
    final Object? l = r is Map ? r['stories'] : null;
    return l is List
        ? <ArchivedStory>[
            for (final Object? s in l)
              if (s is Map) ArchivedStory.fromJson(s.cast<String, Object?>())
          ]
        : const <ArchivedStory>[];
  }

  @override
  Future<int> createHighlight(String title, List<int> storyIds,
      {int? coverStoryId, String? requestId}) async {
    final Object? r = await _api.post(kStoriesPath, <String, Object?>{
      'action': 'highlight_create',
      'title': title,
      'storyIds': storyIds,
      if (coverStoryId != null) 'coverStoryId': coverStoryId,
      if (requestId != null) 'clientRequestId': requestId,
    });
    final int? id = r is Map ? int.tryParse('${r['id']}') : null;
    if (id == null) throw ApiException('Öne çıkan oluşturulamadı.');
    return id;
  }

  @override
  Future<void> updateHighlight(int id, {String? title, int? coverStoryId}) =>
      _api.post(kStoriesPath, <String, Object?>{
        'action': 'highlight_update',
        'id': id,
        if (title != null) 'title': title,
        if (coverStoryId != null) 'coverStoryId': coverStoryId,
      });

  @override
  Future<void> editHighlightItems(int id,
          {List<int> add = const <int>[], List<int> remove = const <int>[]}) =>
      _api.post(kStoriesPath, <String, Object?>{
        'action': 'highlight_items',
        'id': id,
        'add': add,
        'remove': remove,
      });

  @override
  Future<void> deleteHighlight(int id) => _api.post(
      kStoriesPath, <String, Object?>{'action': 'highlight_delete', 'id': id});

  @override
  Future<void> setCloseFriend(int userId, {required bool on}) =>
      _api.post(kStoriesPath, <String, Object?>{
        'action': 'close_friend',
        'userId': userId,
        'on': on,
      });

  @override
  Future<List<StoryAnswer>> answers(int storyId) async {
    final Object? r = await _api.get(kStoriesPath,
        query: <String, Object?>{'action': 'answers', 'storyId': storyId});
    final Object? l = r is Map ? r['answers'] : null;
    return l is List
        ? <StoryAnswer>[
            for (final Object? a in l)
              if (a is Map) StoryAnswer.fromJson(a.cast<String, Object?>())
          ]
        : const <StoryAnswer>[];
  }
}

/// Demo: two pros with stories, plus whatever the user posts this session.
class DemoStoriesRepository implements StoriesRepository {
  /// [currentUserId]: who "me" is, so each demo account keeps its own
  /// highlights (default 1, the demo customer).
  DemoStoriesRepository({int Function()? currentUserId})
      : _currentUserId = currentUserId ?? (() => 1) {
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
          img(102, 'pano2', 've sonrası ✨', 2).withSticker(
              const StorySticker(
                  type: StickerType.poll,
                  text: 'Hangisi daha iyi?',
                  options: <String>['Öncesi', 'Sonrası'],
                  y: 0.62),
              const StoryPoll(counts: <int>[3, 17])),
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
        stories: <StoryItem>[
          img(201, 'montaj1', 'Mutfak montajı bitti', 5).withSticker(
              const StorySticker(
                  type: StickerType.question,
                  text: 'Montajla ilgili ne sormak istersin?',
                  y: 0.6),
              null),
        ],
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

  /// Demo: my close friends, and stories already made per retry key.
  final Map<int, FollowUser> _closeFriends = <int, FollowUser>{};
  final Map<String, StoryItem> _byRequest = <String, StoryItem>{};

  @override
  Future<List<FollowUser>> closeFriends() async =>
      _closeFriends.values.toList(growable: false);

  final int Function() _currentUserId;

  /// Demo highlights: id -> (title, story ids, cover), each with an owner.
  final Map<int, ({String title, List<int> items, int? cover})> _highlights =
      <int, ({String title, List<int> items, int? cover})>{};
  final Map<int, int> _highlightOwner = <int, int>{};
  final Map<String, int> _highlightByRequest = <String, int>{};

  ({String title, List<int> items, int? cover})? _own(int id) =>
      _highlightOwner[id] == _currentUserId() ? _highlights[id] : null;
  int _nextHighlight = 1;

  List<StoryItem> get _myStories => _groups
      .where((StoryGroup g) => g.isMe)
      .expand((StoryGroup g) => g.stories)
      .toList();

  @override
  Future<List<StoryHighlight>> highlights(int userId) async {
    final int me = _currentUserId();
    final Map<int, StoryItem> mine = <int, StoryItem>{
      for (final StoryItem s in _myStories) s.id: s
    };
    return <StoryHighlight>[
      for (final MapEntry<int, ({String title, List<int> items, int? cover})> e
          in _highlights.entries)
        if (_highlightOwner[e.key] == userId && userId == me)
          StoryHighlight(
            id: e.key,
            title: e.value.title,
            count: e.value.items.where(mine.containsKey).length,
            coverStoryId: e.value.cover,
            coverUrl: mine[e.value.cover]?.mediaUrl,
            coverIsVideo: mine[e.value.cover]?.isVideo ?? false,
          ),
    ];
  }

  @override
  Future<({String title, StoryGroup group})> highlight(int id) async {
    final ({String title, List<int> items, int? cover})? h = _own(id);
    final List<StoryItem> items = <StoryItem>[
      for (final StoryItem s in _myStories)
        if (h != null && h.items.contains(s.id)) s.copyWith(seen: true)
    ];
    if (h == null || items.isEmpty) throw ApiException('Öne çıkan bulunamadı.');
    return (
      title: h.title,
      group: StoryGroup(
          proUserId: 1,
          handle: '@siz',
          displayName: 'Siz',
          isVerified: false,
          isMe: true,
          stories: items),
    );
  }

  @override
  Future<List<ArchivedStory>> archive() async => <ArchivedStory>[
        for (final StoryItem s in _myStories.reversed)
          ArchivedStory(
              id: s.id,
              isVideo: s.isVideo,
              mediaUrl: s.mediaUrl,
              createdAt: s.createdAt,
              closeFriends: s.closeFriends),
      ];

  void _checkTitle(String t) {
    if (t.trim().isEmpty || t.trim().length > 30) {
      throw ApiException('Ad 1-30 karakter olmalı.');
    }
  }

  @override
  Future<int> createHighlight(String title, List<int> storyIds,
      {int? coverStoryId, String? requestId}) async {
    final int? again =
        requestId == null ? null : _highlightByRequest[requestId];
    if (again != null && _own(again) != null) return again;
    _checkTitle(title);
    final Set<int> mine = _myStories.map((StoryItem s) => s.id).toSet();
    if (storyIds.isEmpty || !storyIds.every(mine.contains)) {
      throw ApiException('Hikâye bulunamadı.');
    }
    final int id = _nextHighlight++;
    _highlightOwner[id] = _currentUserId();
    if (requestId != null) _highlightByRequest[requestId] = id;
    _highlights[id] = (
      title: title.trim(),
      items: List<int>.of(storyIds),
      cover: storyIds.contains(coverStoryId) ? coverStoryId : storyIds.first,
    );
    return id;
  }

  @override
  Future<void> updateHighlight(int id,
      {String? title, int? coverStoryId}) async {
    final ({String title, List<int> items, int? cover})? h = _own(id);
    if (h == null) throw ApiException('Öne çıkan bulunamadı.');
    if (title != null) _checkTitle(title);
    if (coverStoryId != null && !h.items.contains(coverStoryId)) {
      throw ApiException('Kapak bu öne çıkandaki bir hikâye olmalı.');
    }
    _highlights[id] = (
      title: title?.trim() ?? h.title,
      items: h.items,
      cover: coverStoryId ?? h.cover,
    );
  }

  @override
  Future<void> editHighlightItems(int id,
      {List<int> add = const <int>[], List<int> remove = const <int>[]}) async {
    final ({String title, List<int> items, int? cover})? h = _own(id);
    if (h == null) throw ApiException('Öne çıkan bulunamadı.');
    final Set<int> mine = _myStories.map((StoryItem s) => s.id).toSet();
    final List<int> items = <int>[
      ...h.items.where((int s) => !remove.contains(s)),
      ...add.where((int s) => mine.contains(s) && !h.items.contains(s)),
    ];
    _highlights[id] = (
      title: h.title,
      items: items,
      cover: items.contains(h.cover) ? h.cover : items.firstOrNull,
    );
  }

  @override
  Future<void> deleteHighlight(int id) async {
    if (_own(id) == null || _highlights.remove(id) == null) {
      throw ApiException('Öne çıkan bulunamadı.');
    }
  }

  @override
  Future<void> setCloseFriend(int userId, {required bool on}) async {
    if (!on) {
      _closeFriends.remove(userId);
      return;
    }
    // Demo people: the pros of the demo stories.
    final StoryGroup? g =
        _groups.where((StoryGroup x) => x.proUserId == userId).firstOrNull;
    _closeFriends[userId] = FollowUser(
        userId: userId,
        displayName: g?.displayName ?? 'Kullanıcı $userId',
        handle: g?.handle);
  }

  @override
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress}) async {
    final StoryItem? again =
        draft.requestId == null ? null : _byRequest[draft.requestId!];
    if (again != null) return again;
    if (draft.audience == StoryAudience.closeFriends && _closeFriends.isEmpty) {
      throw ApiException('Yakın arkadaş listen boş. Önce listeye kişi ekle.',
          errorCode: kCloseFriendsEmpty);
    }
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
      sticker: draft.sticker,
      poll: draft.sticker?.type == StickerType.poll ? const StoryPoll() : null,
      closeFriends: draft.audience == StoryAudience.closeFriends,
    );
    if (draft.requestId != null) _byRequest[draft.requestId!] = s;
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

  /// Demo: answers by story id.
  final Map<int, List<StoryAnswer>> _answers = <int, List<StoryAnswer>>{};

  @override
  Future<StoryPoll> vote(int storyId, int option) async {
    StoryPoll out = const StoryPoll();
    _groups = <StoryGroup>[
      for (final StoryGroup g in _groups)
        g.mapStories((StoryItem s) {
          if (s.id != storyId) return s;
          final StoryPoll p = s.poll ?? const StoryPoll();
          if (p.myVote != null) return s; // one vote
          final List<int> c = List<int>.of(p.counts)..[option] += 1;
          out = StoryPoll(counts: c, myVote: option);
          return s.withSticker(s.sticker, out);
        }),
    ];
    return out;
  }

  @override
  Future<void> answer(int storyId, String body) async =>
      (_answers[storyId] ??= <StoryAnswer>[])
          .insert(0, StoryAnswer(body: body.trim(), authorName: 'Siz'));

  @override
  Future<List<StoryAnswer>> answers(int storyId) async =>
      List<StoryAnswer>.of(_answers[storyId] ?? const <StoryAnswer>[]);

  /// Demo: my stories are "seen" by the two demo customers.
  @override
  Future<List<StoryViewer>> viewers(int storyId) async {
    final bool mine = _groups.any((StoryGroup g) =>
        g.isMe && g.stories.any((StoryItem s) => s.id == storyId));
    if (!mine) throw ApiException('Hikâye bulunamadı.', statusCode: 404);
    return <StoryViewer>[
      StoryViewer(
          userId: 11,
          displayName: 'Ayşe Yılmaz',
          viewedAt: DateTime.now().subtract(const Duration(minutes: 12))),
      StoryViewer(
          userId: 12,
          displayName: 'Can Demir',
          handle: '@can.demir',
          viewedAt: DateTime.now().subtract(const Duration(hours: 1))),
    ];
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
  return api.isConfigured
      ? ApiStoriesRepository(api)
      : DemoStoriesRepository(
          currentUserId: () => ref.read(authControllerProvider).user?.id ?? 1);
});

final FutureProvider<List<StoryGroup>> storiesFeedProvider =
    FutureProvider<List<StoryGroup>>(
        (Ref ref) => ref.watch(storiesRepositoryProvider).feed());
