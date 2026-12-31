import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/social/hashtag_screen.dart';
import 'package:ustanomi_flutter/features/social/linked_text.dart';

List<String> _kinds(String text) => <String>[
      for (final TextPart p in parseLinkedText(text))
        switch (p) {
          PlainPart() => 'plain:${p.text}',
          TagPart(:final String tag) => 'tag:$tag',
          MentionPart(:final String handle) => 'at:$handle',
        }
    ];

/// Taps the span of [text] inside the first RichText that contains it.
void _tapSpan(WidgetTester tester, String text) {
  final RichText rich = tester
      .widgetList<RichText>(find.byType(RichText))
      .firstWhere((RichText r) => r.text.toPlainText().contains(text));
  bool done = false;
  rich.text.visitChildren((InlineSpan span) {
    if (!done && span is TextSpan && span.text == text) {
      (span.recognizer! as TapGestureRecognizer).onTap!();
      done = true;
    }
    return !done;
  });
  expect(done, isTrue, reason: 'span "$text" not found');
}

void main() {
  group('parseLinkedText', () {
    test('splits text, tags and mentions', () {
      expect(_kinds('Salon #Boya bitti, @ali_usta sağ ol'), <String>[
        'plain:Salon ',
        'tag:boya',
        'plain: bitti, ',
        'at:ali_usta',
        'plain: sağ ol',
      ]);
    });
    test('Turkish-aware tag lowercase', () {
      expect(
          _kinds('#İzmir #IŞIK'), <String>['tag:izmir', 'plain: ', 'tag:ışık']);
    });
    test('not links: a#b, e-mail, one letter', () {
      expect(_kinds('a#b usta@site.com #a'),
          <String>['plain:a#b usta@site.com #a']);
    });
    test('trailing dot of a mention is punctuation', () {
      expect(_kinds('Teşekkürler @mehmet.elektrik.'), <String>[
        'plain:Teşekkürler ',
        'at:mehmet.elektrik',
        'plain:.',
      ]);
    });
    test('plain text stays one part', () {
      expect(_kinds('Kaçak tespiti'), <String>['plain:Kaçak tespiti']);
    });
  });

  group('Demo hashtag page data', () {
    test('filters demo videos by tag', () async {
      final FeedRepository repo = FeedRepository(ApiClient(Dio()));
      final FeedPage p = await repo.fetchPage(tag: 'boya');
      expect(p.items.map((FeedVideo v) => v.handle), <String>['ayse.boya']);
      expect((await repo.fetchPage(tag: 'yok')).items, isEmpty);
    });
  });

  group('LinkedText', () {
    testWidgets('tag and mention open their pages',
        (WidgetTester tester) async {
      final GoRouter router = GoRouter(routes: <RouteBase>[
        GoRoute(
            path: '/',
            builder: (_, __) =>
                const Scaffold(body: LinkedText('Bak #Boya ve @ayse.boya'))),
        GoRoute(
            path: '$kTagPath/:tag',
            builder: (_, GoRouterState s) =>
                Text('TAG ${s.pathParameters['tag']}')),
        GoRoute(
            path: '/pro/:h',
            builder: (_, GoRouterState s) =>
                Text('PRO ${s.pathParameters['h']}')),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      _tapSpan(tester, '#Boya');
      await tester.pumpAndSettle();
      expect(find.text('TAG boya'), findsOneWidget);

      router.go('/');
      await tester.pumpAndSettle();
      _tapSpan(tester, '@ayse.boya');
      await tester.pumpAndSettle();
      expect(find.text('PRO ayse.boya'), findsOneWidget);
    });
  });

  group('HashtagScreen', () {
    testWidgets('shows the tag, count and grid', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(home: HashtagScreen(tag: '#Boya')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('#boya'), findsWidgets);
      expect(find.text('1 video'), findsOneWidget);
      expect(find.text('Ustaları keşfet'), findsOneWidget);
      expect(
          find.widgetWithText(FilledButton, 'Talep oluştur'), findsOneWidget);
    });

    testWidgets('empty tag', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(home: HashtagScreen(tag: 'yok')),
      ));
      await tester.pumpAndSettle();
      expect(
          find.text('Bu etiketle henüz video paylaşılmadı.'), findsOneWidget);
    });
  });
}
