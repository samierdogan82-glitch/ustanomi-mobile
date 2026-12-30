import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/inbox_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';

class _Server implements HttpClientAdapter {
  final List<Object?> posts = <Object?>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method == 'POST') posts.add(options.data);
    return ResponseBody.fromString(
        jsonEncode(<String, Object?>{'status': 'ok', 'csrfToken': 't'}), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

/// Inbox -> requests -> chat, all on the demo repository.
Future<DemoMessagesRepository> _pumpApp(WidgetTester tester) async {
  _phone(tester);
  final DemoMessagesRepository repo = DemoMessagesRepository();
  final GoRouter router = GoRouter(routes: <RouteBase>[
    GoRoute(path: '/', builder: (_, __) => const InboxScreen()),
    GoRoute(
        path: kMessageRequestsPath,
        builder: (_, __) => const MessageRequestsScreen()),
    GoRoute(
        path: '/messages/:code',
        builder: (_, GoRouterState s) => ChatScreen(
            threadCode: s.pathParameters['code'], pollInterval: null)),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [messagesRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  test('ChatThread reads isRequest', () {
    expect(ChatThread.fromJson(<String, Object?>{'isRequest': true}).isRequest,
        isTrue);
    expect(ChatThread.fromJson(<String, Object?>{}).isRequest, isFalse);
  });

  test('decideRequest posts the decision', () async {
    final _Server s = _Server();
    final ApiMessagesRepository repo = ApiMessagesRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    await repo.decideRequest('DM-1-9', accept: true);
    await repo.decideRequest('DM-1-9', accept: false);
    expect(s.posts, <Object?>[
      <String, Object?>{
        'action': 'request',
        'threadCode': 'DM-1-9',
        'decision': 'accept'
      },
      <String, Object?>{
        'action': 'request',
        'threadCode': 'DM-1-9',
        'decision': 'decline'
      },
    ]);
  });

  test('demo badge counts the main box only', () async {
    final ({List<ChatThread> threads, int totalUnread}) i =
        await DemoMessagesRepository().inbox();
    final ChatThread req = i.threads.firstWhere((ChatThread t) => t.isRequest);
    expect(req.unread, 1);
    expect(
        i.totalUnread,
        i.threads
            .where((ChatThread t) => !t.isRequest)
            .fold<int>(0, (int a, ChatThread t) => a + t.unread));
  });

  testWidgets('inbox: requests sit behind their own row',
      (WidgetTester tester) async {
    await _pumpApp(tester);
    expect(find.text('Mesaj istekleri (1)'), findsOneWidget);
    expect(find.text('Kemal Yıldız'), findsNothing,
        reason: 'not in the main list');
    expect(find.text('Mehmet Kaya'), findsOneWidget);

    await tester.tap(find.text('Mesaj istekleri (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Kemal Yıldız'), findsOneWidget);
  });

  testWidgets('accept: the banner goes and the chat moves to the main box',
      (WidgetTester tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Mesaj istekleri (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kemal Yıldız'));
    await tester.pumpAndSettle();
    expect(find.text('Kemal Yıldız sana mesaj göndermek istiyor.'),
        findsOneWidget);

    await tester.tap(find.text('Kabul et'));
    await tester.pumpAndSettle();
    expect(
        find.text('Kemal Yıldız sana mesaj göndermek istiyor.'), findsNothing);

    // Back to the inbox: no requests row, Kemal is in the main list.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Mesaj istekleri'), findsNothing);
    expect(find.text('Kemal Yıldız'), findsOneWidget);
  });

  testWidgets('delete: leaves the chat and the request is gone',
      (WidgetTester tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Mesaj istekleri (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kemal Yıldız'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(find.text('Mesaj isteği yok.'), findsOneWidget);
  });

  testWidgets('replying accepts too', (WidgetTester tester) async {
    _phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        messagesRepositoryProvider.overrideWithValue(DemoMessagesRepository()),
      ],
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-9', pollInterval: null)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Kabul et'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Merhaba, bakalım');
    await tester.pump();
    await tester.tap(find.byTooltip('Gönder'));
    await tester.pumpAndSettle();
    expect(find.text('Kabul et'), findsNothing);
  });
}
