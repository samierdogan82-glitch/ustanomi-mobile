import '../messages/messages_models.dart' show parseServerTime;

class StoryItem {
  const StoryItem({
    required this.id,
    required this.isVideo,
    required this.mediaUrl,
    required this.duration,
    required this.caption,
    required this.createdAt,
    required this.seen,
  });

  final int id;
  final bool isVideo;

  /// http(s) URL, or a device path for a story just posted in demo mode.
  final String mediaUrl;
  final Duration duration;
  final String caption;
  final DateTime createdAt;
  final bool seen;

  bool get isRemote => mediaUrl.startsWith('http');

  StoryItem copyWith({bool? seen}) => StoryItem(
        id: id,
        isVideo: isVideo,
        mediaUrl: mediaUrl,
        duration: duration,
        caption: caption,
        createdAt: createdAt,
        seen: seen ?? this.seen,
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

  /// Index of the first unseen story (where playback starts), else 0.
  int get firstUnseenIndex {
    final int i = stories.indexWhere((StoryItem s) => !s.seen);
    return i < 0 ? 0 : i;
  }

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
