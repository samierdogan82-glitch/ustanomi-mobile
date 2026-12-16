/// Someone the user chats with.
class ChatPerson {
  const ChatPerson({
    required this.userId,
    required this.name,
    this.handle,
    this.isPro = false,
    this.isVerified = false,
    this.isDeleted = false,
  });

  final int userId;
  final String name;
  final String? handle; // with '@'
  final bool isPro;
  final bool isVerified;

  /// Account deleted: the server renders it as [kDeletedUserName] with no
  /// handle; the chat shows the history read-only.
  final bool isDeleted;

  factory ChatPerson.fromJson(Map<String, Object?> j) {
    final bool deleted = j['isDeleted'] == true;
    return ChatPerson(
      userId: int.tryParse('${j['userId'] ?? 0}') ?? 0,
      name: deleted ? kDeletedUserName : '${j['name'] ?? 'Kullanıcı'}',
      handle: deleted ? null : j['handle'] as String?,
      isPro: !deleted && j['isPro'] == true,
      isVerified: !deleted && j['isVerified'] == true,
      isDeleted: deleted,
    );
  }
}

/// Same as USTANOMI_DELETED_USER_NAME in includes/account-deletion.php.
const String kDeletedUserName = 'Silinmiş Kullanıcı';

class ChatThread {
  const ChatThread({
    required this.threadCode,
    required this.other,
    required this.lastMessage,
    required this.lastAt,
    required this.lastMine,
    required this.unread,
    this.isRequest = false,
    this.muted = false,
  });

  /// Waits in "Mesaj istekleri" until accepted (server: dm_is_request).
  final bool isRequest;

  /// "Sessize al": no notification and no inbox badge for this thread.
  final bool muted;
  final String threadCode;
  final ChatPerson other;
  final String lastMessage;
  final DateTime lastAt;
  final bool lastMine;
  final int unread;

  factory ChatThread.fromJson(Map<String, Object?> j) => ChatThread(
        threadCode: '${j['threadCode'] ?? ''}',
        other: ChatPerson.fromJson(
            (j['other'] as Map<Object?, Object?>? ?? const <Object?, Object?>{})
                .cast<String, Object?>()),
        lastMessage: '${j['lastMessage'] ?? ''}',
        lastAt: parseServerTime(j['lastAt']),
        lastMine: j['lastMine'] == true,
        unread: int.tryParse('${j['unread'] ?? 0}') ?? 0,
        isRequest: j['isRequest'] == true,
        muted: j['muted'] == true,
      );
}

/// Reactions a chat message can get (server: USTANOMI_DM_REACTIONS).
const List<String> kDmReactions = <String>['❤️', '😂', '😮', '😢', '👍', '🙏'];

/// Body the server stores for a photo sent without a caption.
const String kDmPhotoPlaceholder = '📷 Fotoğraf';

class ChatReaction {
  const ChatReaction(
      {required this.emoji, required this.count, this.mine = false});
  final String emoji;
  final int count;
  final bool mine;

  factory ChatReaction.fromJson(Map<String, Object?> j) => ChatReaction(
        emoji: '${j['emoji'] ?? ''}',
        count: int.tryParse('${j['count'] ?? 0}') ?? 0,
        mine: j['mine'] == true,
      );
}

/// The message a reply answers, as quoted above the reply.
class ChatReplyQuote {
  const ChatReplyQuote(
      {required this.id, required this.preview, required this.senderUserId});
  final int id;
  final String preview;
  final int senderUserId;

  factory ChatReplyQuote.fromJson(Map<String, Object?> j) => ChatReplyQuote(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        preview: '${j['preview'] ?? ''}',
        senderUserId: int.tryParse('${j['senderUserId'] ?? 0}') ?? 0,
      );
}

List<ChatReaction> chatReactionsFrom(Object? l) => l is List
    ? <ChatReaction>[
        for (final Object? e in l)
          if (e is Map) ChatReaction.fromJson(e.cast<String, Object?>())
      ]
    : const <ChatReaction>[];

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.body,
    required this.mine,
    required this.createdAt,
    this.type = 'TEXT',
    this.proformaTotalKurus = 0,
    this.pending = false,
    this.replyTo,
    this.mediaUrl,
    this.reactions = const <ChatReaction>[],
  });

  /// Quoted message this one answers.
  final ChatReplyQuote? replyTo;

  /// Photo message: its image (URL, or a local path while sending).
  final String? mediaUrl;
  final List<ChatReaction> reactions;

  bool get isPhoto => mediaUrl != null;

  /// The caption to show (a photo sent without one has none).
  String get caption => isPhoto && body == kDmPhotoPlaceholder ? '' : body;

  ChatMessage withReactions(List<ChatReaction> r) => ChatMessage(
        id: id,
        body: body,
        mine: mine,
        createdAt: createdAt,
        type: type,
        proformaTotalKurus: proformaTotalKurus,
        pending: pending,
        replyTo: replyTo,
        mediaUrl: mediaUrl,
        reactions: r,
      );

  final int id;
  final String body;
  final bool mine;
  final DateTime createdAt;
  final String type; // TEXT | PROFORMA_ESCROW_CARD | LOCATION_PIN
  final int proformaTotalKurus;

  /// Shown immediately while the send request is in flight.
  final bool pending;

  factory ChatMessage.fromJson(Map<String, Object?> j) => ChatMessage(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        body: '${j['messageBody'] ?? ''}',
        mine: j['mine'] == true,
        createdAt: parseServerTime(j['createdAt']),
        type: '${j['messageType'] ?? 'TEXT'}',
        proformaTotalKurus:
            ((double.tryParse('${j['proformaTotalTl'] ?? 0}') ?? 0) * 100)
                .round(),
        replyTo: j['replyTo'] is Map
            ? ChatReplyQuote.fromJson((j['replyTo']! as Map<Object?, Object?>)
                .cast<String, Object?>())
            : null,
        mediaUrl: (j['mediaUrl'] is String && '${j['mediaUrl']}'.isNotEmpty)
            ? j['mediaUrl']! as String
            : null,
        reactions: chatReactionsFrom(j['reactions']),
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.deepLink,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final String type;
  final String title;
  final String body;
  final String deepLink;
  final bool isRead;
  final DateTime createdAt;

  AppNotification read() => AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      deepLink: deepLink,
      isRead: true,
      createdAt: createdAt);

  factory AppNotification.fromJson(Map<String, Object?> j) => AppNotification(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        type: '${j['type'] ?? 'SYSTEM'}',
        title: '${j['title'] ?? ''}',
        body: '${j['body'] ?? ''}',
        deepLink: '${j['deepLink'] ?? ''}',
        isRead: j['isRead'] == true,
        createdAt: parseServerTime(j['createdAt']),
      );
}

/// Server sends "YYYY-MM-DD HH:MM:SS" in UTC without a zone suffix (PHP and
/// MySQL both run in UTC). Read it as UTC and convert to the phone's local
/// time; strings that already carry Z or an offset are respected.
DateTime parseServerTime(Object? v) {
  final String raw = '${v ?? ''}'.trim().replaceFirst(' ', 'T');
  if (raw.isEmpty) return DateTime.now();
  final bool hasZone = raw.endsWith('Z') ||
      RegExp(r'[+-]\d{2}:?\d{2}$')
          .hasMatch(raw.substring(10.clamp(0, raw.length)));
  final DateTime? t = DateTime.tryParse(hasZone ? raw : '${raw}Z');
  return t?.toLocal() ?? DateTime.now();
}

/// Same rules as includes/messaging.php: warns the user before sending that
/// contact details will be hidden until payment is held in escrow.
const String kContactHidden = '[ÖDEME DOĞRULANDIĞINDA AÇILIR]';

final List<RegExp> _contactPatterns = <RegExp>[
  RegExp(r'\bTR\s?\d{2}(?:\s?\d){22}\b', caseSensitive: false),
  RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false),
  RegExp(r'(?:\+?\s?9\s?0[\s.\-()]*|0[\s.\-()]*)?5(?:[\s.\-()]*\d){9}'),
  RegExp(r'\d(?:[\s.\-()]*\d){9,}'),
];

String maskContactInfo(String s) {
  String out = s;
  for (final RegExp r in _contactPatterns) {
    out = out.replaceAll(r, kContactHidden);
  }
  return out;
}

bool containsContactInfo(String s) => maskContactInfo(s) != s;

/// "14:05" today, "Dün", or "12.01".
String chatTimeLabel(DateTime t, {DateTime? now}) {
  final DateTime n = now ?? DateTime.now();
  final DateTime today = DateTime(n.year, n.month, n.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  String two(int v) => v.toString().padLeft(2, '0');
  if (day == today) return '${two(t.hour)}:${two(t.minute)}';
  if (today.difference(day).inDays == 1) return 'Dün';
  return '${two(t.day)}.${two(t.month)}';
}
