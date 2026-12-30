import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/feed_feedback.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/home/post_card.dart';

class _Repo implements FeedFeedbackRepository {
  bool personal = true;
  bool fail = false;
  bool failLoad = false;
  final List<(String, bool)> marks = <(String, bool)>[];

  @override
  Future<void> setNotInterested(String postId, {required bool on}) async {
    if (fail) throw ApiException('Sunucuya ulaşılamadı.');
    marks.add((postId, on));
  }

  @override
  Future<bool> loadPersonal() async {
    if (failLoad) throw Exception('offline');
    return personal;
  }

  @override
  Future<bool> savePersonal(bool enabled) async {
    if (fail) throw ApiException('Bu ayar henüz kullanılamıyor.');
    return personal = enabled;
  }
}

class _Server implements HttpClientAdapter {
  final List<Object?> posts = <Object?>[];
  Map<String, Object?> get = <String, Object?>{'status': 'ok'};
  Map<String, Object?> post = <String, Object?>{'status': 'ok'};

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    if (o.method == 'POST') posts.add(o.data);
    final Map<String, Object?> body = o.method == 'POST'
        ? post
        : <String, Object?>{...get, 'csrf_token': 't'};
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

ApiFeedFeedbackRepository _api(_Server s) => ApiFeedFeedbackRepository(
    ApiClient(Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = s));

Future<void> _pumpTile(WidgetTester tester, _Repo repo) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [feedFeedbackRepositoryProvider.overrideWithValue(repo)],
    child: const MaterialApp(home: Scaffold(body: FeedPersonalTile())),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('api: not interested posts the action with a numeric id', () async {
    final _Server s = _Server();
    await _api(s).setNotInterested('42', on: true);
    await _api(s).setNotInterested('42', on: false);
    final List<Map<String, Object?>> sent = s.posts
        .map((Object? p) =>
            (p! as Map<Object?, Object?>).cast<String, Object?>())
        .toList();
    expect(sent[0], containsPair('action', 'not_interested'));
    expect(sent[0]['talentPostId'], 42);
    expect(sent[0]['on'], isTrue);
    expect(sent[1]['on'], isFalse);
  });

  test('api: personalisation is on unless the server says off', () async {
    final _Server s = _Server();
    expect(await _api(s).loadPersonal(), isTrue);
    s.get = <String, Object?>{'status': 'ok', 'feedPersonal': false};
    expect(await _api(s).loadPersonal(), isFalse);
    s.post = <String, Object?>{'status': 'ok', 'feedPersonal': false};
    expect(await _api(s).savePersonal(false), isFalse);
    final Map<String, Object?> sent =
        (s.posts.single! as Map<Object?, Object?>).cast<String, Object?>();
    expect(sent['action'], 'set_feed_personal');
    expect(sent['enabled'], isFalse);
  });

  test('marks: set, undo, and roll back when the server refuses', () async {
    final _Repo repo = _Repo();
    final ProviderContainer c = ProviderContainer(
        overrides: [feedFeedbackRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    final NotInterestedPosts n = c.read(notInterestedPostsProvider.notifier);
    await n.set('7', on: true);
    expect(c.read(notInterestedPostsProvider), <String>{'7'});
    await n.set('7', on: false);
    expect(c.read(notInterestedPostsProvider), isEmpty);
    expect(repo.marks, <(String, bool)>[('7', true), ('7', false)]);
    repo.fail = true;
    await expectLater(n.set('9', on: true), throwsA(isA<ApiException>()));
    expect(c.read(notInterestedPostsProvider), isEmpty);
  });

  testWidgets('switch: shows the saved value and saves a change',
      (WidgetTester tester) async {
    final _Repo repo = _Repo();
    await _pumpTile(tester, repo);
    expect(find.text('Kişiselleştirilmiş akış'), findsOneWidget);
    expect(find.textContaining('ilgi alanı kaydın silinir'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);
    await tester.tap(find.byKey(const Key('feed-personal-switch')));
    await tester.pumpAndSettle();
    expect(repo.personal, isFalse);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
  });

  testWidgets('switch: a refused save goes back and says why',
      (WidgetTester tester) async {
    final _Repo repo = _Repo()..fail = true;
    await _pumpTile(tester, repo);
    await tester.tap(find.byKey(const Key('feed-personal-switch')));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);
    expect(find.text('Bu ayar henüz kullanılamıyor.'), findsOneWidget);
  });

  testWidgets('switch: hidden when the value cannot be loaded',
      (WidgetTester tester) async {
    await _pumpTile(tester, _Repo()..failLoad = true);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('post card: "İlgilenmiyorum" collapses the card; undo restores',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _Repo repo = _Repo();
    await tester.pumpWidget(ProviderScope(
      overrides: [feedFeedbackRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PostCard(video: demoFeed.first, videos: demoFeed, index: 0),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-not-interested')));
    await tester.pumpAndSettle();
    expect(repo.marks, <(String, bool)>[(demoFeed.first.id, true)]);
    expect(find.textContaining('Bu gönderiyi gizledin'), findsOneWidget);
    expect(find.text('@${demoFeed.first.handle}'), findsNothing);

    await tester.tap(find.byKey(const Key('not-interested-undo')));
    await tester.pumpAndSettle();
    expect(repo.marks.last, (demoFeed.first.id, false));
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);
  });
}
