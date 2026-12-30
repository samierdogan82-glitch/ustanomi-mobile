import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';

/// Records POST bodies; answers each with [reply].
class _Server implements HttpClientAdapter {
  _Server(this.reply);
  final Object reply;
  final List<Object?> posts = <Object?>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method == 'POST') posts.add(options.data);
    final Object body = options.method == 'GET'
        ? <String, Object?>{'status': 'ok', 'csrfToken': 't'}
        : reply;
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

ApiMessagesRepository _api(_Server s) => ApiMessagesRepository(ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = s));

Future<void> _pumpChat(WidgetTester tester, {String? photo}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      messagesRepositoryProvider.overrideWithValue(DemoMessagesRepository()),
      chatPhotoPickerProvider.overrideWithValue(() async => photo),
    ],
    child: const MaterialApp(
        home: ChatScreen(threadCode: 'DM-1-2', pollInterval: null)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('ChatMessage.fromJson', () {
    test('reads reply quote, photo and reactions', () {
      final ChatMessage m = ChatMessage.fromJson(<String, Object?>{
        'id': 7,
        'messageBody': kDmPhotoPlaceholder,
        'mediaUrl': 'https://cdn/dm/a.jpg',
        'replyTo': <String, Object?>{
          'id': 3,
          'preview': 'Tamam',
          'senderUserId': 2
        },
        'reactions': <Object?>[
          <String, Object?>{'emoji': '❤️', 'count': 2, 'mine': true},
        ],
      });
      expect(m.isPhoto, isTrue);
      expect(m.caption, '', reason: 'the placeholder is not a caption');
      expect(m.replyTo!.id, 3);
      expect(m.replyTo!.preview, 'Tamam');
      expect(m.reactions.single.count, 2);
      expect(m.reactions.single.mine, isTrue);
    });

    test('plain text message', () {
      final ChatMessage m = ChatMessage.fromJson(
          <String, Object?>{'id': 1, 'messageBody': 'Merhaba', 'mediaUrl': ''});
      expect(m.isPhoto, isFalse);
      expect(m.caption, 'Merhaba');
      expect(m.replyTo, isNull);
      expect(m.reactions, isEmpty);
    });
  });

  group('ApiMessagesRepository', () {
    final Map<String, Object?> sent = <String, Object?>{
      'status': 'ok',
      'threadCode': 'DM-1-2',
      'message': <String, Object?>{'id': 9, 'messageBody': 'x', 'mine': true},
    };

    test('send passes the reply and the photo token', () async {
      final _Server s = _Server(sent);
      await _api(s).send(2, 'Bak', replyToId: 3, mediaToken: 'abc.jpg');
      expect(s.posts.single, <String, Object?>{
        'recipientUserId': 2,
        'messageBody': 'Bak',
        'replyToMessageId': 3,
        'messageType': 'PHOTO',
        'mediaToken': 'abc.jpg',
      });
    });

    test('plain send has no extra fields', () async {
      final _Server s = _Server(sent);
      await _api(s).send(2, 'Selam');
      expect(s.posts.single,
          <String, Object?>{'recipientUserId': 2, 'messageBody': 'Selam'});
    });

    test('react sends the emoji (null clears) and reads the totals', () async {
      final _Server s = _Server(<String, Object?>{
        'status': 'ok',
        'reactions': <Object?>[
          <String, Object?>{'emoji': '👍', 'count': 1, 'mine': true}
        ],
      });
      final List<ChatReaction> r = await _api(s).react(5, '👍');
      expect(s.posts.single,
          <String, Object?>{'action': 'react', 'messageId': 5, 'emoji': '👍'});
      expect(r.single.emoji, '👍');
      await _api(s).react(5, null);
      expect((s.posts.last! as Map<Object?, Object?>)['emoji'], isNull);
    });
  });

  group('ChatScreen', () {
    testWidgets('long-press: react, the chip shows; tap again removes it',
        (WidgetTester tester) async {
      await _pumpChat(tester);
      await tester.longPress(find.text('Malzeme dahil mi?')); // my own message
      await tester.pumpAndSettle();
      expect(find.text('Şikâyet et'), findsNothing,
          reason: 'own messages are not reported');
      await tester.tap(find.bySemanticsLabel('Tepki ❤️'));
      await tester.pumpAndSettle();
      // The chip reads as part of its bubble: "Malzeme dahil mi? | … | ❤️ 1".
      expect(
          find.bySemanticsLabel(
              RegExp(r'Malzeme dahil mi\?.*❤️ 1', dotAll: true)),
          findsOneWidget);

      await tester.tap(find.text('❤️'));
      await tester.pumpAndSettle();
      expect(find.text('❤️'), findsNothing);
    });

    testWidgets('reply: quote above the input, then inside the new bubble',
        (WidgetTester tester) async {
      await _pumpChat(tester);
      await tester
          .longPress(find.text('Evet, sigortalar ve kaçak akım rölesi dahil.'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yanıtla'));
      await tester.pumpAndSettle();
      expect(find.text('Yanıt: Evet, sigortalar ve kaçak akım rölesi dahil.'),
          findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Süper, yarın görüşürüz');
      await tester.pump();
      await tester.tap(find.byTooltip('Gönder'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Yanıt: '), findsNothing);
      expect(find.text('Süper, yarın görüşürüz'), findsOneWidget);
      // The quote now shows in the sent bubble too.
      expect(find.text('Evet, sigortalar ve kaçak akım rölesi dahil.'),
          findsNWidgets(2));
    });

    testWidgets('photo: picked, sent with the typed caption',
        (WidgetTester tester) async {
      await _pumpChat(tester, photo: '/tmp/kacak.jpg');
      await tester.enterText(find.byType(TextField), 'Kaçak burada');
      await tester.pump();
      await tester.tap(find.byTooltip('Fotoğraf gönder'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Fotoğraf')), findsOneWidget);
      expect(find.text('Kaçak burada'), findsOneWidget);
    });

    testWidgets('photo picker cancelled: nothing is sent',
        (WidgetTester tester) async {
      await _pumpChat(tester);
      await tester.tap(find.byTooltip('Fotoğraf gönder'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Fotoğraf')), findsNothing);
    });
  });
}
