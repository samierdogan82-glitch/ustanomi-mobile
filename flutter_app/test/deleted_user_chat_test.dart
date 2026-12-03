import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/inbox_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';

/// A thread whose other party deleted their account: the server sends
/// "Silinmiş Kullanıcı", no handle, isDeleted and blank bodies for their
/// messages (api/dm_chat_escrow.php + includes/account-deletion.php).
class _DeletedCounterpartRepo implements MessagesRepository {
  _DeletedCounterpartRepo() {
    final DateTime now = DateTime.now();
    _messages = <ChatMessage>[
      ChatMessage(
          id: 1,
          body: '',
          mine: false,
          createdAt: now.subtract(const Duration(hours: 2))),
      ChatMessage(
          id: 2,
          body: 'Teşekkürler, yarın görüşürüz.',
          mine: true,
          createdAt: now.subtract(const Duration(hours: 1))),
    ];
  }

  late final List<ChatMessage> _messages;
  int sendCalls = 0;

  static final ChatPerson other = ChatPerson.fromJson(<String, Object?>{
    'userId': 3,
    'name': 'Silinmiş Kullanıcı',
    'handle': null,
    'isPro': false,
    'isVerified': false,
    'isDeleted': true,
  });

  @override
  Future<({List<ChatThread> threads, int totalUnread})> inbox() async => (
        threads: <ChatThread>[
          ChatThread(
            threadCode: 'DM-1-3',
            other: other,
            lastMessage: _messages.last.body,
            lastAt: _messages.last.createdAt,
            lastMine: true,
            unread: 0,
          ),
        ],
        totalUnread: 0,
      );

  @override
  Future<ThreadPage> thread(String threadCode,
          {int afterId = 0, int beforeId = 0}) async =>
      (
        messages: _messages.where((ChatMessage m) => m.id > afterId).toList(),
        other: other,
        contactRevealed: false,
        hasMore: false,
        isRequest: false,
        muted: false,
      );

  @override
  Future<SendResult> send(int recipientUserId, String body,
      {int? replyToId, String? mediaToken}) async {
    sendCalls++;
    throw StateError('server refuses: recipient deleted');
  }

  @override
  Future<void> markRead(String threadCode, int lastMessageId) async {}

  @override
  Future<List<ChatReaction>> react(int messageId, String? emoji) async =>
      const <ChatReaction>[];

  @override
  Future<String> uploadPhoto(String path) async => path;

  @override
  Future<void> decideRequest(String threadCode, {required bool accept}) async {}

  @override
  Future<void> setMuted(String threadCode, {required bool muted}) async {}
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  test('ChatPerson.fromJson: deleted flag wins over stale fields', () {
    final ChatPerson p = ChatPerson.fromJson(<String, Object?>{
      'userId': '3',
      'name': 'Ali Çelik',
      'handle': '@ali',
      'isPro': true,
      'isVerified': true,
      'isDeleted': true,
    });
    expect(p.isDeleted, isTrue);
    expect(p.name, kDeletedUserName);
    expect(p.handle, isNull);
    expect(p.isPro, isFalse);
    expect(p.isVerified, isFalse);
    expect(p.userId, 3);

    final ChatPerson live = ChatPerson.fromJson(
        <String, Object?>{'userId': 2, 'name': 'Mehmet Kaya', 'handle': '@m'});
    expect(live.isDeleted, isFalse);
    expect(live.handle, '@m');
  });

  testWidgets('chat with a deleted counterpart: read-only, no profile link',
      (WidgetTester tester) async {
    _phone(tester);
    final _DeletedCounterpartRepo repo = _DeletedCounterpartRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [messagesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-3', pollInterval: null)),
    ));
    await tester.pumpAndSettle();

    // Title shows the placeholder name, no verified badge, and is not a link.
    expect(find.text(kDeletedUserName), findsOneWidget);
    expect(find.byIcon(Icons.verified), findsNothing);
    final InkWell title = tester.widget<InkWell>(find.ancestor(
        of: find.text(kDeletedUserName), matching: find.byType(InkWell)));
    expect(title.onTap, isNull);

    // No block menu: there is nobody left to block.
    expect(find.byTooltip('Daha fazla'), findsNothing);

    // History still readable; their blanked message gets a placeholder.
    expect(find.text('Teşekkürler, yarın görüşürüz.'), findsOneWidget);
    expect(find.text(kDeletedMessageLabel), findsOneWidget);

    // Composer replaced by the notice; nothing can be sent.
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Gönder'), findsNothing);
    expect(find.textContaining('hesabını sildi'), findsOneWidget);
    expect(find.textContaining('ödeme havuza alınana kadar'), findsNothing);
    expect(repo.sendCalls, 0);
  });

  testWidgets('inbox lists the deleted counterpart by placeholder name',
      (WidgetTester tester) async {
    _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        messagesRepositoryProvider.overrideWithValue(_DeletedCounterpartRepo()),
      ],
      child: const MaterialApp(home: InboxScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(kDeletedUserName), findsOneWidget);
  });
}
