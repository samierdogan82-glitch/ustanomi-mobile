import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'messages_models.dart';

const String kDmPath = String.fromEnvironment('USTANOMI_DM_PATH',
    defaultValue: '/api/dm_chat_escrow.php');

/// Multipart upload of a chat photo (field `photo`) -> mediaToken.
const String kDmMediaPath = String.fromEnvironment('USTANOMI_DM_MEDIA_PATH',
    defaultValue: '/api/dm_media_upload.php');
const String kNotificationsPath = String.fromEnvironment(
    'USTANOMI_NOTIFICATIONS_PATH',
    defaultValue: '/api/notifications.php');

typedef ThreadPage = ({
  List<ChatMessage> messages,
  ChatPerson? other,
  bool contactRevealed,

  /// Older messages exist before the first one returned (beforeId paging).
  bool hasMore,

  /// A message request for me: the chat shows accept / delete / block.
  bool isRequest,

  /// I muted this thread ("Sessize al").
  bool muted,
});

typedef SendResult = ({ChatMessage message, String threadCode, bool masked});

abstract interface class MessagesRepository {
  Future<({List<ChatThread> threads, int totalUnread})> inbox();

  /// [afterId] fetches only newer messages (polling); [beforeId] an older
  /// page (history), newest first within the page.
  Future<ThreadPage> thread(String threadCode,
      {int afterId = 0, int beforeId = 0});

  /// [replyToId] quotes a message of the thread; [mediaToken] (from
  /// [uploadPhoto]) makes it a photo message, [body] then being its caption.
  Future<SendResult> send(int recipientUserId, String body,
      {int? replyToId, String? mediaToken});
  Future<void> markRead(String threadCode, int lastMessageId);

  /// Sets ([emoji]) or clears (null) my reaction; returns the new totals.
  Future<List<ChatReaction>> react(int messageId, String? emoji);

  /// Uploads a chat photo; returns the single-use token to send it with.
  Future<String> uploadPhoto(String path);

  /// Answers a message request: accept moves it to the main box, decline
  /// hides it until the sender writes again.
  Future<void> decideRequest(String threadCode, {required bool accept});

  /// "Sessize al" / "Sesi aç": a muted thread sends no notification and
  /// does not count in the inbox badge; messages still arrive.
  Future<void> setMuted(String threadCode, {required bool muted});
}

abstract interface class NotificationsRepository {
  Future<({List<AppNotification> items, int unread})> list();
  Future<void> markRead(int id);
  Future<void> markAllRead();
}

List<T> _list<T>(Object? l, T Function(Map<String, Object?>) f) => l is List
    ? l
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) => f(m.cast<String, Object?>()))
        .toList(growable: false)
    : <T>[];

class ApiMessagesRepository implements MessagesRepository {
  ApiMessagesRepository(this._api);
  final ApiClient _api;

  @override
  Future<({List<ChatThread> threads, int totalUnread})> inbox() async {
    final Object? r =
        await _api.get(kDmPath, query: <String, Object?>{'action': 'inbox'});
    final Map<Object?, Object?> m =
        r is Map ? r as Map<Object?, Object?> : <Object?, Object?>{};
    return (
      threads: _list(m['threads'], ChatThread.fromJson),
      totalUnread: int.tryParse('${m['totalUnread'] ?? 0}') ?? 0,
    );
  }

  @override
  Future<ThreadPage> thread(String threadCode,
      {int afterId = 0, int beforeId = 0}) async {
    final Object? r = await _api.get(kDmPath, query: <String, Object?>{
      'threadCode': threadCode,
      if (afterId > 0) 'afterId': afterId,
      if (beforeId > 0) 'beforeId': beforeId,
    });
    final Map<Object?, Object?> m =
        r is Map ? r as Map<Object?, Object?> : <Object?, Object?>{};
    final Object? other = m['other'];
    return (
      messages: _list(m['messages'], ChatMessage.fromJson),
      other: other is Map
          ? ChatPerson.fromJson(other.cast<String, Object?>())
          : null,
      contactRevealed: m['contactRevealed'] == true,
      hasMore: m['hasMore'] == true,
      isRequest: m['isRequest'] == true,
      muted: m['muted'] == true,
    );
  }

  @override
  Future<SendResult> send(int recipientUserId, String body,
      {int? replyToId, String? mediaToken}) async {
    final Object? r = await _api.post(kDmPath, <String, Object?>{
      'recipientUserId': recipientUserId,
      'messageBody': body,
      if (replyToId != null) 'replyToMessageId': replyToId,
      if (mediaToken != null) ...<String, Object?>{
        'messageType': 'PHOTO',
        'mediaToken': mediaToken,
      },
    });
    if (r is! Map || r['message'] is! Map) {
      throw ApiException('Mesaj gönderilemedi.');
    }
    return (
      message: ChatMessage.fromJson(
          (r['message'] as Map<Object?, Object?>).cast<String, Object?>()),
      threadCode: '${r['threadCode'] ?? ''}',
      masked: r['masked'] == true,
    );
  }

  @override
  Future<void> markRead(String threadCode, int lastMessageId) =>
      _api.post(kDmPath, <String, Object?>{
        'action': 'read',
        'threadCode': threadCode,
        'lastMessageId': lastMessageId
      });

  @override
  Future<List<ChatReaction>> react(int messageId, String? emoji) async {
    final Object? r = await _api.post(kDmPath, <String, Object?>{
      'action': 'react',
      'messageId': messageId,
      'emoji': emoji,
    });
    return chatReactionsFrom(r is Map ? r['reactions'] : null);
  }

  @override
  Future<void> decideRequest(String threadCode, {required bool accept}) =>
      _api.post(kDmPath, <String, Object?>{
        'action': 'request',
        'threadCode': threadCode,
        'decision': accept ? 'accept' : 'decline',
      });

  @override
  Future<void> setMuted(String threadCode, {required bool muted}) =>
      _api.post(kDmPath, <String, Object?>{
        'action': 'mute',
        'threadCode': threadCode,
        'muted': muted,
      });

  @override
  Future<String> uploadPhoto(String path) async {
    final Object? r = await _api.upload(kDmMediaPath,
        fileField: 'photo', filePath: path, fields: const <String, Object?>{});
    final Object? token = r is Map ? r['mediaToken'] : null;
    if (token is! String || token.isEmpty) {
      throw ApiException('Fotoğraf gönderilemedi.');
    }
    return token;
  }
}

class ApiNotificationsRepository implements NotificationsRepository {
  ApiNotificationsRepository(this._api);
  final ApiClient _api;

  @override
  Future<({List<AppNotification> items, int unread})> list() async {
    final Object? r = await _api
        .get(kNotificationsPath, query: <String, Object?>{'action': 'list'});
    final Map<Object?, Object?> m =
        r is Map ? r as Map<Object?, Object?> : <Object?, Object?>{};
    return (
      items: _list(m['notifications'], AppNotification.fromJson),
      unread: int.tryParse('${m['unreadCount'] ?? 0}') ?? 0,
    );
  }

  @override
  Future<void> markRead(int id) => _api
      .post(kNotificationsPath, <String, Object?>{'action': 'read', 'id': id});

  @override
  Future<void> markAllRead() =>
      _api.post(kNotificationsPath, <String, Object?>{'action': 'read_all'});
}

/// Demo chat with one pro; masks contact info exactly like the server.
class DemoMessagesRepository implements MessagesRepository {
  DemoMessagesRepository() {
    final DateTime now = DateTime.now();
    _threads['DM-1-2'] = <ChatMessage>[
      ChatMessage(
          id: 1,
          body: 'Merhaba, panoyu yarın sabah değiştirebilirim.',
          mine: false,
          createdAt: now.subtract(const Duration(minutes: 40))),
      ChatMessage(
          id: 2,
          body: 'Malzeme dahil mi?',
          mine: true,
          createdAt: now.subtract(const Duration(minutes: 35))),
      ChatMessage(
          id: 3,
          body: 'Evet, sigortalar ve kaçak akım rölesi dahil.',
          mine: false,
          createdAt: now.subtract(const Duration(minutes: 5))),
    ];
    _threads['DM-1-9'] = <ChatMessage>[
      ChatMessage(
          id: 50,
          body: 'Merhaba, bahçe duvarı için fiyat alabilir miyim?',
          mine: false,
          createdAt: now.subtract(const Duration(hours: 2))),
    ];
  }

  static const ChatPerson _pro = ChatPerson(
      userId: 2,
      name: 'Mehmet Kaya',
      handle: '@mehmet.elektrik',
      isPro: true,
      isVerified: true);

  final Map<String, List<ChatMessage>> _threads = <String, List<ChatMessage>>{};
  int _readUpTo = 2;
  int _nextId = 10;

  /// Demo message request: a stranger writing to the user.
  static const ChatPerson _stranger =
      ChatPerson(userId: 9, name: 'Kemal Yıldız', isPro: false);
  final Set<String> _requests = <String>{'DM-1-9'};
  final Set<String> _muted = <String>{};

  ChatPerson _personOf(String code) => code == 'DM-1-9' ? _stranger : _pro;

  @override
  Future<({List<ChatThread> threads, int totalUnread})> inbox() async {
    final List<ChatThread> t = _threads.entries
        .where((MapEntry<String, List<ChatMessage>> e) => e.value.isNotEmpty)
        .map((MapEntry<String, List<ChatMessage>> e) {
      final ChatMessage last = e.value.last;
      return ChatThread(
        threadCode: e.key,
        other: _personOf(e.key),
        lastMessage: last.body,
        lastAt: last.createdAt,
        lastMine: last.mine,
        unread: e.value
            .where((ChatMessage m) => !m.mine && m.id > _readUpTo)
            .length,
        isRequest: _requests.contains(e.key),
        muted: _muted.contains(e.key),
      );
    }).toList();
    return (
      threads: t,
      // The badge counts the main box only, without muted threads, like the server.
      totalUnread: t
          .where((ChatThread x) => !x.isRequest && !x.muted)
          .fold<int>(0, (int a, ChatThread x) => a + x.unread)
    );
  }

  @override
  Future<void> setMuted(String threadCode, {required bool muted}) async {
    muted ? _muted.add(threadCode) : _muted.remove(threadCode);
  }

  @override
  Future<void> decideRequest(String threadCode, {required bool accept}) async {
    _requests.remove(threadCode);
    if (!accept) _threads.remove(threadCode);
  }

  @override
  Future<ThreadPage> thread(String threadCode,
          {int afterId = 0, int beforeId = 0}) async =>
      (
        messages: (_threads[threadCode] ?? const <ChatMessage>[])
            .where((ChatMessage m) =>
                m.id > afterId && (beforeId == 0 || m.id < beforeId))
            .toList(),
        other: _personOf(threadCode),
        contactRevealed: false,
        hasMore: false,
        isRequest: _requests.contains(threadCode),
        muted: _muted.contains(threadCode),
      );

  @override
  Future<SendResult> send(int recipientUserId, String body,
      {int? replyToId, String? mediaToken}) async {
    final String text = body.trim().isEmpty && mediaToken != null
        ? kDmPhotoPlaceholder
        : body.trim();
    final String safe = maskContactInfo(text);
    final List<ChatMessage> thread = _threads['DM-1-2'] ??= <ChatMessage>[];
    final ChatMessage? quoted =
        thread.where((ChatMessage m) => m.id == replyToId).firstOrNull;
    final ChatMessage m = ChatMessage(
      id: _nextId++,
      body: safe,
      mine: true,
      createdAt: DateTime.now(),
      // Demo: the "token" is the local file itself.
      mediaUrl: mediaToken,
      replyTo: quoted == null
          ? null
          : ChatReplyQuote(
              id: quoted.id,
              preview:
                  quoted.caption.isEmpty ? kDmPhotoPlaceholder : quoted.caption,
              senderUserId: quoted.mine ? 1 : 2),
    );
    thread.add(m);
    return (message: m, threadCode: 'DM-1-2', masked: safe != text);
  }

  /// Demo: my reaction per message id.
  final Map<int, String> _myReactions = <int, String>{};

  @override
  Future<List<ChatReaction>> react(int messageId, String? emoji) async {
    if (emoji == null) {
      _myReactions.remove(messageId);
    } else {
      _myReactions[messageId] = emoji;
    }
    final List<ChatReaction> out = <ChatReaction>[
      if (emoji != null) ChatReaction(emoji: emoji, count: 1, mine: true),
    ];
    for (final List<ChatMessage> t in _threads.values) {
      for (int i = 0; i < t.length; i++) {
        if (t[i].id == messageId) t[i] = t[i].withReactions(out);
      }
    }
    return out;
  }

  @override
  Future<String> uploadPhoto(String path) async => path;

  @override
  Future<void> markRead(String threadCode, int lastMessageId) async {
    if (lastMessageId > _readUpTo) _readUpTo = lastMessageId;
  }
}

class DemoNotificationsRepository implements NotificationsRepository {
  final List<AppNotification> _items = <AppNotification>[
    AppNotification(
        id: 1,
        type: 'NEW_MESSAGE',
        title: 'Mehmet Kaya sana mesaj gönderdi',
        body: 'Evet, sigortalar ve kaçak akım rölesi dahil.',
        deepLink: '/messages/DM-1-2',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(minutes: 5))),
    AppNotification(
        id: 2,
        type: 'NEW_OFFER',
        title: 'Talebine yeni teklif geldi',
        body: 'Mehmet Kaya · Sigorta panosu yenileme · 1.400,00 ₺',
        deepLink: '/requests/1/offers',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(hours: 2))),
    AppNotification(
        id: 3,
        type: 'OFFER_ACCEPTED',
        title: 'Teklifin kabul edildi',
        body:
            'Kombi bakımı · 850,00 ₺ · Ödeme alındı. İş onaylanana kadar tutar PayTR\'de bekler.',
        deepLink: '/jobs',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(hours: 5))),
    AppNotification(
        id: 4,
        type: 'OFFER_REJECTED',
        title: 'Talep başka bir uzmana verildi',
        body:
            'Banyo tadilatı için teklifin seçilmedi. Yeni talepler seni bekliyor.',
        deepLink: '/requests/3/offer',
        isRead: true,
        createdAt: DateTime.now().subtract(const Duration(days: 1))),
    AppNotification(
        id: 5,
        type: 'JOB_STATUS',
        title: 'İtiraz sonuçlandı',
        body:
            'Mutfak dolabı montajı · Kısmi uzlaşma: uzman 528,00 ₺, müşteri iadesi 400,00 ₺.',
        deepLink: '/jobs',
        isRead: true,
        createdAt: DateTime.now().subtract(const Duration(days: 2))),
  ];

  @override
  Future<({List<AppNotification> items, int unread})> list() async => (
        items: List<AppNotification>.of(_items),
        unread: _items.where((AppNotification n) => !n.isRead).length,
      );

  @override
  Future<void> markRead(int id) async {
    final int i = _items.indexWhere((AppNotification n) => n.id == id);
    if (i >= 0) _items[i] = _items[i].read();
  }

  @override
  Future<void> markAllRead() async {
    for (int i = 0; i < _items.length; i++) {
      _items[i] = _items[i].read();
    }
  }
}

final Provider<MessagesRepository> messagesRepositoryProvider =
    Provider<MessagesRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiMessagesRepository(api)
      : DemoMessagesRepository();
});

final Provider<NotificationsRepository> notificationsRepositoryProvider =
    Provider<NotificationsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiNotificationsRepository(api)
      : DemoNotificationsRepository();
});

final FutureProvider<({List<ChatThread> threads, int totalUnread})>
    inboxProvider =
    FutureProvider<({List<ChatThread> threads, int totalUnread})>(
  (Ref ref) => ref.watch(messagesRepositoryProvider).inbox(),
);

final FutureProvider<({List<AppNotification> items, int unread})>
    notificationsProvider =
    FutureProvider<({List<AppNotification> items, int unread})>(
  (Ref ref) => ref.watch(notificationsRepositoryProvider).list(),
);
