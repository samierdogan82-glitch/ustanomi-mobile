import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/stories/highlights.dart';
import 'package:ustanomi_flutter/features/stories/stories_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';
import 'package:ustanomi_flutter/features/stories/story_viewer_screen.dart';

const StoryDraft _photo =
    StoryDraft(filePath: '/tmp/a.jpg', isVideo: false, caption: '');

/// A demo repository whose "me" can be changed (account switch).
class _Repo extends DemoStoriesRepository {
  _Repo() : super(currentUserId: () => _uid);
  static int _uid = 1;
}

ProviderContainer _container() => ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    ]);

ProviderContainer _with(StoriesRepository r) => ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      storiesRepositoryProvider.overrideWithValue(r),
    ]);

Future<void> _signIn(ProviderContainer c, String phone) async {
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone);
  await a.verify(kDemoOtp, ageConfirmed: true);
}

Future<void> _host(WidgetTester tester, Widget child,
    {required ProviderContainer container, double width = 432}) async {
  tester.view.physicalSize = Size(width * 2.5, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child:
          MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: child))));
  await tester.pumpAndSettle();
}

void main() {
  test('models read the server shape', () {
    final StoryHighlight h = StoryHighlight.fromJson(<String, Object?>{
      'id': 4,
      'title': 'Banyo',
      'count': 2,
      'coverStoryId': 9,
      'coverUrl': 'https://x/api/story_media.php?id=9',
      'coverIsVideo': false,
      'coverCloseFriends': true,
    });
    expect(h.id, 4);
    expect(h.count, 2);
    expect(h.coverStoryId, 9);
    expect(h.coverCloseFriends, isTrue);
    final StoryHighlight empty =
        StoryHighlight.fromJson(<String, Object?>{'id': 1, 'title': 'x'});
    expect(empty.coverUrl, isNull, reason: 'fallback cover is drawn');
    expect(empty.coverStoryId, isNull);

    final ArchivedStory a = ArchivedStory.fromJson(<String, Object?>{
      'id': 3,
      'mediaType': 'VIDEO',
      'mediaUrl': 'u',
      'closeFriends': true,
      'expired': true,
      'createdAt': '2026-11-01 10:00:00',
    });
    expect(a.isVideo, isTrue);
    expect(a.expired, isTrue);
    expect(a.closeFriends, isTrue);
  });

  group('DemoStoriesRepository highlights', () {
    late _Repo r;
    late int s1, s2;
    setUp(() async {
      _Repo._uid = 1;
      r = _Repo();
      s1 = (await r.publish(_photo)).id;
      s2 = (await r.publish(_photo)).id;
    });

    test('create, rename, cover, add/remove, delete keeps the story', () async {
      final int a = await r.createHighlight('Banyo', <int>[s1, s2]);
      expect((await r.highlights(1)).single.coverStoryId, s1);
      await r.updateHighlight(a, title: 'Mutfak', coverStoryId: s2);
      StoryHighlight h = (await r.highlights(1)).single;
      expect(h.title, 'Mutfak');
      expect(h.coverStoryId, s2);
      await r.editHighlightItems(a, remove: <int>[s2]);
      h = (await r.highlights(1)).single;
      expect(h.count, 1);
      expect(h.coverStoryId, s1, reason: 'removed cover falls back');
      await r.deleteHighlight(a);
      expect(await r.highlights(1), isEmpty);
      expect((await r.archive()).map((ArchivedStory x) => x.id),
          containsAll(<int>[s1, s2]),
          reason: 'stories stay in the archive');
    });

    test('removing from one highlight leaves the others', () async {
      final int a = await r.createHighlight('A', <int>[s1]);
      final int b = await r.createHighlight('B', <int>[s1]);
      await r.editHighlightItems(a, remove: <int>[s1]);
      final List<StoryHighlight> all = await r.highlights(1);
      expect(all.firstWhere((StoryHighlight x) => x.id == b).count, 1);
      expect(all.firstWhere((StoryHighlight x) => x.id == a).count, 0);
    });

    test('a deleted story is no longer reachable', () async {
      final int a = await r.createHighlight('A', <int>[s1, s2]);
      await r.delete(s1);
      expect((await r.highlight(a)).group.stories.map((StoryItem s) => s.id),
          <int>[s2]);
      await r.delete(s2);
      await expectLater(r.highlight(a), throwsA(isA<ApiException>()));
    });

    test('bad title, foreign cover and others\' stories are refused', () async {
      await expectLater(
          r.createHighlight('', <int>[s1]), throwsA(isA<ApiException>()));
      await expectLater(
          r.createHighlight('x' * 31, <int>[s1]), throwsA(isA<ApiException>()));
      await expectLater(
          r.createHighlight('A', <int>[101]), throwsA(isA<ApiException>()),
          reason: '101 is Mehmet\'s demo story');
      final int a = await r.createHighlight('A', <int>[s1]);
      await expectLater(
          r.updateHighlight(a, coverStoryId: s2), throwsA(isA<ApiException>()));
    });

    test('another account cannot see or touch my highlight', () async {
      final int a = await r.createHighlight('A', <int>[s1]);
      _Repo._uid = 7;
      expect(await r.highlights(1), isEmpty);
      expect(await r.highlights(7), isEmpty);
      await expectLater(r.updateHighlight(a, title: 'Ele geçir'),
          throwsA(isA<ApiException>()));
      await expectLater(r.deleteHighlight(a), throwsA(isA<ApiException>()));
      await expectLater(r.highlight(a), throwsA(isA<ApiException>()));
      _Repo._uid = 1;
      expect((await r.highlights(1)).single.title, 'A');
    });
  });

  test('account switch drops the cached highlights', () async {
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    await _signIn(c, '0555 111 22 33'); // demo pro, id 2
    final StoriesRepository repo = c.read(storiesRepositoryProvider);
    final int s = (await repo.publish(_photo)).id;
    await repo.createHighlight('Vitrin', <int>[s]);
    c.listen(highlightsProvider(2), (_, __) {});
    expect((await c.read(highlightsProvider(2).future)).single.title, 'Vitrin');

    await c.read(authControllerProvider.notifier).addAccount();
    await _signIn(c, '0532 123 45 67'); // customer, id 1
    expect(c.read(authControllerProvider).user?.id, 1);
    expect(await c.read(highlightsProvider(2).future), isEmpty,
        reason: 'rebuilt for the new account, old covers not reused');
  });

  testWidgets('others: no row while empty; owner: "Yeni" circle',
      (WidgetTester tester) async {
    final ProviderContainer c = _with(DemoStoriesRepository());
    addTearDown(c.dispose);
    await _host(tester, const HighlightsRow(userId: 2, isMe: false),
        container: c);
    expect(find.text('Yeni'), findsNothing);
    expect(find.byType(ListView), findsNothing);
    await _host(tester, const HighlightsRow(userId: 1, isMe: true),
        container: c);
    expect(find.text('Yeni'), findsOneWidget);
  });

  testWidgets('owner row: load error shows retry, not an empty success',
      (WidgetTester tester) async {
    final ProviderContainer c = _with(_Failing());
    addTearDown(c.dispose);
    await _host(tester, const HighlightsRow(userId: 1, isMe: true),
        container: c);
    expect(find.text('Öne çıkanlar yüklenemedi.'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);
  });

  testWidgets('editor: pick from archive, title capped at 30, create',
      (WidgetTester tester) async {
    final DemoStoriesRepository repo = DemoStoriesRepository();
    await tester.runAsync(() async {
      await repo.publish(_photo);
      await repo.publish(_photo);
    });
    final ProviderContainer c = _with(repo);
    addTearDown(c.dispose);
    await _host(tester, const HighlightEditorScreen(), container: c);
    expect(find.text('Oluştur'), findsOneWidget);
    expect(find.text('Hikâyeler (0 seçili)'), findsOneWidget);

    await tester.enterText(find.byType(TextField),
        'Çok uzun bir Türkçe başlık: İşçilik, şömine, ığdır');
    await tester.pump();
    final TextField f = tester.widget<TextField>(find.byType(TextField));
    expect(f.controller!.text.length, 30);

    await tester.tap(find.bySemanticsLabel('Fotoğraf hikâye').first);
    await tester.pump();
    expect(find.text('Hikâyeler (1 seçili)'), findsOneWidget);
    expect(find.text('Kapak'), findsOneWidget);
    await tester.tap(find.text('Oluştur'));
    await tester.pumpAndSettle();
    final StoryHighlight h = (await repo.highlights(1)).single;
    expect(h.title.length, 30);
    expect(h.count, 1);
  });

  testWidgets('editor: failure is shown, nothing claims success',
      (WidgetTester tester) async {
    final _FailCreate repo = _FailCreate();
    await tester.runAsync(() => repo.publish(_photo));
    final ProviderContainer c = _with(repo);
    addTearDown(c.dispose);
    await _host(tester, const HighlightEditorScreen(), container: c);
    await tester.enterText(find.byType(TextField), 'A');
    await tester.tap(find.bySemanticsLabel('Fotoğraf hikâye').first);
    await tester.pump();
    await tester.tap(find.text('Oluştur'));
    await tester.pumpAndSettle();
    expect(find.text('Sunucuya ulaşılamadı.'), findsOneWidget);
    expect(find.text('Öne çıkan oluşturuldu.'), findsNothing);
    expect(find.text('Oluştur'), findsOneWidget, reason: 'still on screen');
  });

  testWidgets('editor: a retried save reuses its request key',
      (WidgetTester tester) async {
    final _Flaky repo = _Flaky();
    await tester.runAsync(() => repo.publish(_photo));
    final ProviderContainer c = _with(repo);
    addTearDown(c.dispose);
    await _host(tester, const HighlightEditorScreen(), container: c);
    await tester.enterText(find.byType(TextField), 'A');
    await tester.tap(find.bySemanticsLabel('Fotoğraf hikâye').first);
    await tester.pump();
    await tester.tap(find.text('Oluştur'));
    await tester.pumpAndSettle();
    expect(find.text('Bağlantı koptu.'), findsOneWidget);
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(repo.keys.length, 2);
    expect(repo.keys.toSet().length, 1, reason: 'same key both times');
    expect((await repo.highlights(1)).length, 1);
  });

  testWidgets('editor (edit): rename, delete keeps the story',
      (WidgetTester tester) async {
    final ProviderContainer c = _container();
    addTearDown(c.dispose);
    late int hid, sid;
    await tester.runAsync(() async {
      await _signIn(c, '0555 111 22 33');
      final StoriesRepository r = c.read(storiesRepositoryProvider);
      sid = (await r.publish(_photo)).id;
      hid = await r.createHighlight('Eski', <int>[sid]);
    });
    await tester.runAsync(() =>
        _host(tester, HighlightEditorScreen(highlightId: hid), container: c));
    await tester.pumpAndSettle();
    expect(find.text('Hikâyeler (1 seçili)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Yeni ad');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    final StoriesRepository r = c.read(storiesRepositoryProvider);
    expect((await r.highlights(2)).single.title, 'Yeni ad');

    await _host(tester, HighlightEditorScreen(highlightId: hid), container: c);
    await tester.tap(find.byTooltip('Öne çıkanı kaldır'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldır'));
    await tester.pumpAndSettle();
    expect(await r.highlights(2), isEmpty);
    expect((await r.archive()).map((ArchivedStory a) => a.id), contains(sid));
  });

  testWidgets('viewer: owner adds the story to a new highlight',
      (WidgetTester tester) async {
    final DemoStoriesRepository repo = DemoStoriesRepository();
    late StoryGroup mine;
    await tester.runAsync(() async {
      await repo.publish(_photo);
      mine = (await repo.feed()).firstWhere((StoryGroup g) => g.isMe);
    });
    final ProviderContainer c = _with(repo);
    addTearDown(c.dispose);
    await _host(
        tester, StoryViewerScreen(groups: <StoryGroup>[mine], autoPlay: false),
        container: c);
    await tester.tap(find.byTooltip('Öne Çıkanlar\'a ekle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yeni öne çıkan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tadilat');
    await tester.pump();
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(find.text('"Tadilat" öne çıkanı oluşturuldu.'), findsOneWidget);
    expect((await repo.highlights(1)).single.count, 1);
  });

  testWidgets('viewer: no highlight action on someone else\'s story',
      (WidgetTester tester) async {
    final DemoStoriesRepository repo = DemoStoriesRepository();
    late List<StoryGroup> groups;
    await tester.runAsync(() async => groups = await repo.feed());
    final ProviderContainer c = _with(repo);
    addTearDown(c.dispose);
    await _host(tester,
        StoryViewerScreen(groups: <StoryGroup>[groups.first], autoPlay: false),
        container: c);
    expect(find.byTooltip('Öne Çıkanlar\'a ekle'), findsNothing);
  });

  for (final double w in <double>[320, 390, 430]) {
    testWidgets('row and editor fit at ${w.toInt()} px with long titles',
        (WidgetTester tester) async {
      final DemoStoriesRepository repo = DemoStoriesRepository();
      await tester.runAsync(() async {
        final int s = (await repo.publish(_photo)).id;
        await repo.createHighlight('Şömine ve Işıklandırma Çalışmaları',
            <int>[s]).catchError((Object _) => 0); // 34 chars: refused
        await repo.createHighlight('Şömine ve Işıklandırma İşleri', <int>[s]);
        await repo.createHighlight('Banyo', <int>[s]);
      });
      final ProviderContainer c = _with(repo);
      addTearDown(c.dispose);
      await _host(tester, const HighlightsRow(userId: 1, isMe: true),
          container: c, width: w);
      expect(find.text('Şömine ve Işıklandırma İşleri'), findsOneWidget);
      await _host(tester, const HighlightEditorScreen(),
          container: c, width: w);
      await tester.tap(find.bySemanticsLabel('Fotoğraf hikâye').first);
      await tester.pump();
      expect(find.text('Kapak'), findsOneWidget);
      // An overflow fails the test by itself.
    });
  }
}

class _Failing extends DemoStoriesRepository {
  @override
  Future<List<StoryHighlight>> highlights(int userId) async =>
      throw ApiException('Sunucuya ulaşılamadı.');
}

class _FailCreate extends DemoStoriesRepository {
  @override
  Future<int> createHighlight(String title, List<int> storyIds,
          {int? coverStoryId, String? requestId}) async =>
      throw ApiException('Sunucuya ulaşılamadı.');
}

/// First create fails after reaching the server; the retry must not copy.
class _Flaky extends DemoStoriesRepository {
  final List<String?> keys = <String?>[];
  @override
  Future<int> createHighlight(String title, List<int> storyIds,
      {int? coverStoryId, String? requestId}) async {
    keys.add(requestId);
    final int id = await super.createHighlight(title, storyIds,
        coverStoryId: coverStoryId, requestId: requestId);
    if (keys.length == 1) throw ApiException('Bağlantı koptu.');
    return id;
  }
}
