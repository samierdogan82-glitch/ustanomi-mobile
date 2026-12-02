import '../messages/messages_models.dart' show parseServerTime;

enum StickerType { text, poll, question }

/// Colours a text sticker may use (server: USTANOMI_STORY_STICKER_COLORS).
const List<String> kStickerColors = <String>[
  '#FFFFFF',
  '#FFB020',
  '#FF5A5F',
  '#2EC4B6',
  '#111827'
];

/// One sticker on a story: text, a two-option poll or a question box.
class StorySticker {
  const StorySticker({
    required this.type,
    required this.text,
    this.options = const <String>[],
    this.y = 0.7,
    this.color = '#FFFFFF',
  });

  final StickerType type;

  /// The text, the poll question or the question prompt.
  final String text;

  /// Poll only: exactly two.
  final List<String> options;

  /// Vertical position, 0.1 (top) .. 0.9 (bottom).
  final double y;
  final String color;

  StorySticker copyWith({double? y, String? color}) => StorySticker(
      type: type,
      text: text,
      options: options,
      y: y ?? this.y,
      color: color ?? this.color);

  Map<String, Object?> toJson() => <String, Object?>{
        'type': switch (type) {
          StickerType.text => 'TEXT',
          StickerType.poll => 'POLL',
          StickerType.question => 'QUESTION',
        },
        'text': text,
        if (type == StickerType.poll) 'options': options,
        'y': y,
        if (type == StickerType.text) 'color': color,
      };

  static StorySticker? fromJson(Object? j) {
    if (j is! Map) return null;
    final StickerType? type = switch ('${j['type']}') {
      'TEXT' => StickerType.text,
      'POLL' => StickerType.poll,
      'QUESTION' => StickerType.question,
      _ => null,
    };
    if (type == null) return null;
    final Object? opts = j['options'];
    return StorySticker(
      type: type,
      text: '${j['text'] ?? ''}',
      options: opts is List
          ? <String>[for (final Object? o in opts) '$o']
          : const <String>[],
      y: (double.tryParse('${j['y']}') ?? 0.7).clamp(0.1, 0.9),
      color: kStickerColors.contains('${j['color']}')
          ? '${j['color']}'
          : '#FFFFFF',
    );
  }
}

/// Poll totals and my vote (null = not voted).
class StoryPoll {
  const StoryPoll({this.counts = const <int>[0, 0], this.myVote});
  final List<int> counts;
  final int? myVote;

  int get total => counts.fold<int>(0, (int a, int b) => a + b);

  /// Whole percent for option [i] (0 when nobody voted).
  int percent(int i) => total == 0 ? 0 : (counts[i] * 100 / total).round();

  static StoryPoll? fromJson(Object? j) {
    if (j is! Map) return null;
    final Object? c = j['counts'];
    return StoryPoll(
      counts: c is List && c.length == 2
          ? <int>[for (final Object? v in c) int.tryParse('$v') ?? 0]
          : const <int>[0, 0],
      myVote: int.tryParse('${j['myVote']}'),
    );
  }
}

/// A reply to a question sticker (only the story owner sees them).
/// Someone who watched one of my stories (server: action=viewers).
class StoryViewer {
  const StoryViewer(
      {required this.userId,
      required this.displayName,
      this.handle,
      this.viewedAt});
  final int userId;
  final String displayName;
  final String? handle;
  final DateTime? viewedAt;

  factory StoryViewer.fromJson(Map<String, Object?> j) => StoryViewer(
        userId: int.tryParse('${j['userId'] ?? 0}') ?? 0,
        displayName: '${j['displayName'] ?? 'Kullanıcı'}',
        handle: j['handle'] as String?,
        viewedAt: j['viewedAt'] == null ? null : parseServerTime(j['viewedAt']),
      );
}

class StoryAnswer {
  const StoryAnswer(
      {required this.body, required this.authorName, this.handle});
  final String body;
  final String authorName;
  final String? handle;

  factory StoryAnswer.fromJson(Map<String, Object?> j) => StoryAnswer(
        body: '${j['body'] ?? ''}',
        authorName: '${j['authorName'] ?? 'Kullanıcı'}',
        handle: j['handle'] as String?,
      );
}

class StoryItem {
  const StoryItem({
    required this.id,
    required this.isVideo,
    required this.mediaUrl,
    required this.duration,
    required this.caption,
    required this.createdAt,
    required this.seen,
    this.sticker,
    this.poll,
    this.answerCount = 0,
    this.closeFriends = false,
    this.expiresAt,
    this.viewCount,
  });

  /// When the story leaves the feed (server `expiresAt`); null = unknown
  /// (demo / local). A cached story past this is never opened.
  final DateTime? expiresAt;

  /// My own story: how many people saw it (null for others' stories).
  final int? viewCount;

  bool get isExpired =>
      expiresAt != null && !expiresAt!.isAfter(DateTime.now());

  /// Shared with the owner's close-friends list only (green ring).
  final bool closeFriends;
  final StorySticker? sticker;

  /// Poll sticker results; null for other stories.
  final StoryPoll? poll;

  /// My own question sticker: how many answers came in.
  final int answerCount;

  final int id;
  final bool isVideo;

  /// http(s) URL, or a device path for a story just posted in demo mode.
  final String mediaUrl;
  final Duration duration;
  final String caption;
  final DateTime createdAt;
  final bool seen;

  bool get isRemote => mediaUrl.startsWith('http');

  /// Same story with [sticker] and [poll] (demo data, local updates).
  StoryItem withSticker(StorySticker? sticker, StoryPoll? poll) => StoryItem(
        id: id,
        isVideo: isVideo,
        mediaUrl: mediaUrl,
        duration: duration,
        caption: caption,
        createdAt: createdAt,
        seen: seen,
        sticker: sticker,
        poll: poll,
        answerCount: answerCount,
        closeFriends: closeFriends,
        expiresAt: expiresAt,
        viewCount: viewCount,
      );

  StoryItem copyWith({bool? seen}) => StoryItem(
        id: id,
        isVideo: isVideo,
        mediaUrl: mediaUrl,
        duration: duration,
        caption: caption,
        createdAt: createdAt,
        seen: seen ?? this.seen,
        sticker: sticker,
        poll: poll,
        answerCount: answerCount,
        closeFriends: closeFriends,
        expiresAt: expiresAt,
        viewCount: viewCount,
      );

  factory StoryItem.fromJson(Map<String, Object?> j) => StoryItem(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        isVideo: '${j['mediaType'] ?? ''}' == 'VIDEO',
        mediaUrl: '${j['mediaUrl'] ?? ''}',
        duration: Duration(
            milliseconds: int.tryParse('${j['durationMs'] ?? 5000}') ?? 5000),
        caption: '${j['caption'] ?? ''}',
        createdAt: parseServerTime(j['createdAt']),
        seen: j['seen'] == true,
        sticker: StorySticker.fromJson(j['sticker']),
        poll: StoryPoll.fromJson(j['poll']),
        answerCount: int.tryParse('${j['answerCount'] ?? 0}') ?? 0,
        closeFriends: j['closeFriends'] == true,
        expiresAt: j['expiresAt'] == null || '${j['expiresAt']}'.isEmpty
            ? null
            : parseServerTime(j['expiresAt']),
        viewCount:
            j['viewCount'] == null ? null : int.tryParse('${j['viewCount']}'),
      );
}

class StoryGroup {
  const StoryGroup({
    required this.proUserId,
    required this.handle,
    required this.displayName,
    required this.isVerified,
    required this.isMe,
    required this.stories,
  });

  final int proUserId;
  final String? handle; // with '@'
  final String displayName;
  final bool isVerified;
  final bool isMe;
  final List<StoryItem> stories;

  bool get hasUnseen => stories.any((StoryItem s) => !s.seen);

  /// Something unseen was shared with me as a close friend (green ring).
  bool get hasUnseenCloseFriends =>
      stories.any((StoryItem s) => !s.seen && s.closeFriends);

  /// Same group without stories past their `expiresAt` (a cached feed can
  /// outlive them); null when nothing is left.
  StoryGroup? get withoutExpired {
    final List<StoryItem> live =
        stories.where((StoryItem s) => !s.isExpired).toList(growable: false);
    if (live.isEmpty) return null;
    if (live.length == stories.length) return this;
    return StoryGroup(
        proUserId: proUserId,
        handle: handle,
        displayName: displayName,
        isVerified: isVerified,
        isMe: isMe,
        stories: live);
  }

  /// Index of the first unseen story (where playback starts), else 0.
  int get firstUnseenIndex {
    final int i = stories.indexWhere((StoryItem s) => !s.seen);
    return i < 0 ? 0 : i;
  }

  /// Same group with every story passed through [f].
  StoryGroup mapStories(StoryItem Function(StoryItem) f) => StoryGroup(
        proUserId: proUserId,
        handle: handle,
        displayName: displayName,
        isVerified: isVerified,
        isMe: isMe,
        stories: <StoryItem>[for (final StoryItem s in stories) f(s)],
      );

  StoryGroup markSeen(int storyId) => StoryGroup(
        proUserId: proUserId,
        handle: handle,
        displayName: displayName,
        isVerified: isVerified,
        isMe: isMe,
        stories: <StoryItem>[
          for (final StoryItem s in stories)
            s.id == storyId ? s.copyWith(seen: true) : s,
        ],
      );

  factory StoryGroup.fromJson(Map<String, Object?> j) => StoryGroup(
        proUserId: int.tryParse('${j['proUserId'] ?? 0}') ?? 0,
        handle: j['handle'] as String?,
        displayName: '${j['displayName'] ?? 'Uzman'}',
        isVerified: j['isVerified'] == true,
        isMe: j['isMe'] == true,
        stories: (j['stories'] as List<Object?>? ?? const <Object?>[])
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) =>
                StoryItem.fromJson(m.cast<String, Object?>()))
            .toList(growable: false),
      );
}

/// A highlight on a profile as the viewer may see it (server: highlight_view):
/// the cover is a story they may see, the count only what they may see.
class StoryHighlight {
  const StoryHighlight({
    required this.id,
    required this.title,
    required this.count,
    this.coverStoryId,
    this.coverUrl,
    this.coverIsVideo = false,
    this.coverCloseFriends = false,
  });

  final int id;
  final String title;
  final int count;
  final int? coverStoryId;
  final String? coverUrl;
  final bool coverIsVideo;

  /// The cover is a close-friends file: fetch it with the session cookie.
  final bool coverCloseFriends;

  factory StoryHighlight.fromJson(Map<String, Object?> j) => StoryHighlight(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        title: '${j['title'] ?? ''}',
        count: int.tryParse('${j['count'] ?? 0}') ?? 0,
        coverStoryId: int.tryParse('${j['coverStoryId']}'),
        coverUrl: (j['coverUrl'] is String && '${j['coverUrl']}'.isNotEmpty)
            ? j['coverUrl']! as String
            : null,
        coverIsVideo: j['coverIsVideo'] == true,
        coverCloseFriends: j['coverCloseFriends'] == true,
      );
}

/// One of my own stories in the archive (expired ones too).
class ArchivedStory {
  const ArchivedStory({
    required this.id,
    required this.isVideo,
    required this.mediaUrl,
    required this.createdAt,
    this.closeFriends = false,
    this.expired = false,
  });

  final int id;
  final bool isVideo;
  final String mediaUrl;
  final DateTime createdAt;
  final bool closeFriends;
  final bool expired;

  factory ArchivedStory.fromJson(Map<String, Object?> j) => ArchivedStory(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        isVideo: '${j['mediaType'] ?? ''}' == 'VIDEO',
        mediaUrl: '${j['mediaUrl'] ?? ''}',
        createdAt: parseServerTime(j['createdAt']),
        closeFriends: j['closeFriends'] == true,
        expired: j['expired'] == true,
      );
}

/// Groups with their expired stories dropped (empty groups removed).
List<StoryGroup> liveStoryGroups(List<StoryGroup> groups) => <StoryGroup>[
      for (final StoryGroup g in groups)
        if (g.withoutExpired != null) g.withoutExpired!,
    ];
