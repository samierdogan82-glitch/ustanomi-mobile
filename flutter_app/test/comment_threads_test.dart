import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/social/comments_sheet.dart';
import 'package:ustanomi_flutter/features/social/social_controller.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

Future<DemoSocialRepository> _pumpSheet(WidgetTester tester,
    {bool isOwner = false, DemoSocialRepository? repo}) async {
  final DemoSocialRepository social = repo ?? DemoSocialRepository();
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [socialRepositoryProvider.overrideWithValue(social)],
    child: MaterialApp(
      home: Scaffold(body: CommentsSheet(postId: 'd1', isOwner: isOwner)),
    ),
  ));
  await tester.pumpAndSettle();
  return social;
}

void main() {
  group('VideoComment.fromJson', () {
    test('reads thread fields', () {
      final VideoComment c = VideoComment.fromJson(<String, Object?>{
        'id': 3,
        'parentId': 1,
        'authorName': 'Ali',
        'body': 'Teşekkürler',
        'likesCount': 4,
        'repliesCount': 0,
        'likedByMe': true,
        'pinned': false,
      });
      expect(c.parentId, 1);
      expect(c.isReply, isTrue);
      expect(c.likesCount, 4);
      expect(c.likedByMe, isTrue);
    });
    test('top-level defaults', () {
      final VideoComment c =
          VideoComment.fromJson(<String, Object?>{'id': 1, 'parentId': null});
      expect(c.isReply, isFalse);
      expect(c.likesCount, 0);
      expect(c.pinned, isFalse);
    });
  });

  group('DemoSocialRepository threads', () {
    test('a reply to a reply attaches to the top-level comment', () async {
      final DemoSocialRepository r = DemoSocialRepository();
      final VideoComment a = await r.addComment('d1', 'Soru', parentId: 1);
      final VideoComment b = await r.addComment('d1', 'Cevap', parentId: a.id);
      expect(a.parentId, 1);
      expect(b.parentId, 1);
      expect((await r.replies(1)).map((VideoComment c) => c.body),
          <String>['Soru', 'Cevap']);
      final VideoComment top = (await r.comments('d1')).single;
      expect(top.repliesCount, 2);
    });

    test('pin moves a comment first; delete takes replies along', () async {
      final DemoSocialRepository r = DemoSocialRepository();
      final VideoComment mine = await r.addComment('d1', 'Yeni');
      expect((await r.comments('d1')).first.id, mine.id);
      await r.pinComment(1, on: true);
      final List<VideoComment> list = await r.comments('d1');
      expect(list.first.id, 1);
      expect(list.first.pinned, isTrue);

      await r.addComment('d1', 'Yanıt', parentId: 1);
      await r.deleteComment(1);
      expect((await r.comments('d1')).map((VideoComment c) => c.id),
          <int>[mine.id]);
      expect(await r.replies(1), isEmpty);
    });

    test('comment like counts once', () async {
      final DemoSocialRepository r = DemoSocialRepository();
      await r.setCommentLike(1, on: true);
      final VideoComment c = (await r.comments('d1')).single;
      expect(c.likedByMe, isTrue);
      expect(c.likesCount, 1);
    });
  });

  group('CommentsSheet', () {
    testWidgets('reply: chip, send, thread opens under the comment',
        (WidgetTester tester) async {
      await _pumpSheet(tester);
      expect(find.text('Çok temiz işçilik, teşekkürler!'), findsOneWidget);
      await tester.tap(find.text('Yanıtla'));
      await tester.pump();
      expect(find.textContaining('kişisine yanıt veriliyor'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Rica ederim');
      await tester.pump();
      await tester.tap(find.byTooltip('Gönder'));
      await tester.pumpAndSettle();
      expect(find.text('Rica ederim'), findsOneWidget);
      expect(find.text('Yanıtları gizle'), findsOneWidget);
      expect(find.textContaining('kişisine yanıt veriliyor'), findsNothing);
      expect(find.text('2 yorum'), findsOneWidget);

      await tester.tap(find.text('Yanıtları gizle'));
      await tester.pumpAndSettle();
      expect(find.text('Rica ederim'), findsNothing);
      expect(find.text('1 yanıtı gör'), findsOneWidget);
    });

    testWidgets('quick reaction lands in the box, send stays explicit',
        (WidgetTester tester) async {
      await _pumpSheet(tester);
      await tester.tap(find.text(kQuickReactions.first));
      await tester.pump();
      final TextField box = tester.widget<TextField>(find.byType(TextField));
      expect(box.controller!.text, kQuickReactions.first);
      expect(find.text('2 yorum'), findsNothing, reason: 'not sent yet');
      await tester.tap(find.byTooltip('Gönder'));
      await tester.pumpAndSettle();
      expect(find.text('2 yorum'), findsOneWidget);
    });

    testWidgets('like toggles the heart and the count',
        (WidgetTester tester) async {
      await _pumpSheet(tester);
      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.favorite));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });

    testWidgets('owner pins from the menu; others have no pin',
        (WidgetTester tester) async {
      await _pumpSheet(tester, isOwner: true);
      await tester.tap(find.byTooltip('Seçenekler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sabitle'));
      await tester.pumpAndSettle();
      expect(find.text('Sabitlendi'), findsOneWidget);
    });

    testWidgets('viewer who is not the owner sees no pin',
        (WidgetTester tester) async {
      await _pumpSheet(tester);
      await tester.tap(find.byTooltip('Seçenekler'));
      await tester.pumpAndSettle();
      expect(find.text('Sabitle'), findsNothing);
      expect(find.text('Şikâyet et'), findsOneWidget);
    });

    testWidgets('deleting a top-level comment drops its replies from the count',
        (WidgetTester tester) async {
      final DemoSocialRepository repo = DemoSocialRepository();
      final VideoComment mine = await repo.addComment('d1', 'Benim yorumum');
      await repo.addComment('d1', 'Alt yanıt', parentId: mine.id);
      late WidgetRef capturedRef;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [socialRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(body: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
            capturedRef = ref;
            return const CommentsSheet(postId: 'd1');
          })),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('3 yorum'), findsOneWidget);
      // First menu belongs to the newest (own) comment.
      await tester.tap(find.byTooltip('Seçenekler').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();
      expect(find.text('Benim yorumum'), findsNothing);
      expect(find.text('1 yorum'), findsOneWidget);
      expect(capturedRef.read(commentDeltasProvider)['d1'], -2);
    });

    testWidgets('UST-150 015 CommentsSheet shows subtitle and Gönder pill',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          socialRepositoryProvider.overrideWithValue(DemoSocialRepository())
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: CommentsSheet(postId: 'd1', subtitle: 'Dolap montajı'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Dolap montajı'), findsOneWidget);
      expect(find.text('Yorumunu yaz…'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Gönder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
