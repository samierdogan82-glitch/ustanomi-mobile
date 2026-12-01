import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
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
        jsonEncode(<String, Object?>{'status': 'ok', 'csrf_token': 't'}), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

Future<DemoMessagesRepository> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final DemoMessagesRepository repo = DemoMessagesRepository();
  final GoRouter router = GoRouter(routes: <RouteBase>[
    GoRoute(path: '/', builder: (_, __) => const InboxScreen()),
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
  test('ChatThread reads muted', () {
    expect(ChatThread.fromJson(<String, Object?>{'muted': true}).muted, isTrue);
    expect(ChatThread.fromJson(<String, Object?>{}).muted, isFalse);
  });

  test('setMuted posts the mute action', () async {
    final _Server s = _Server();
    final ApiMessagesRepository repo = ApiMessagesRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    await repo.setMuted('DM-1-2', muted: true);
    await repo.setMuted('DM-1-2', muted: false);
    expect(s.posts, <Object?>[
      <String, Object?>{
        'action': 'mute',
        'threadCode': 'DM-1-2',
        'muted': true
      },
      <String, Object?>{
        'action': 'mute',
        'threadCode': 'DM-1-2',
        'muted': false
      },
    ]);
  });

  test('demo: a muted thread leaves the badge but keeps its unread count',
      () async {
    final DemoMessagesRepository repo = DemoMessagesRepository();
    final ({List<ChatThread> threads, int totalUnread}) before =
        await repo.inbox();
    final ChatThread main = before.threads
        .firstWhere((ChatThread t) => !t.isRequest && t.unread > 0);
    await repo.setMuted(main.threadCode, muted: true);
    final ({List<ChatThread> threads, int totalUnread}) after =
        await repo.inbox();
    final ChatThread muted = after.threads
        .firstWhere((ChatThread t) => t.threadCode == main.threadCode);
    expect(muted.muted, isTrue);
    expect(muted.unread, main.unread);
    expect(after.totalUnread, before.totalUnread - main.unread);
    expect((await repo.thread(main.threadCode)).muted, isTrue);
    await repo.setMuted(main.threadCode, muted: false);
    expect((await repo.inbox()).totalUnread, before.totalUnread);
  });

  testWidgets('chat menu mutes and unmutes; inbox shows the muted icon',
      (WidgetTester tester) async {
    final DemoMessagesRepository repo = await _pumpApp(tester);
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);

    await tester.tap(find.text('Mehmet Kaya'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Daha fazla'));
    await tester.pumpAndSettle();
    expect(find.text('Sessize al'), findsOneWidget);
    expect(find.text('Engelle'), findsOneWidget);
    await tester.tap(find.text('Sessize al'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sessize alındı'), findsOneWidget);
    expect((await repo.inbox()).threads.any((ChatThread t) => t.muted), isTrue);

    // The menu now offers the opposite action.
    await tester.tap(find.byTooltip('Daha fazla'));
    await tester.pumpAndSettle();
    expect(find.text('Sesi aç'), findsOneWidget);
    expect(find.text('Sessize al'), findsNothing);
    await tester.tapAt(const Offset(5, 5)); // close the menu
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
  });
}
