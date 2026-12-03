import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/stories/stories_bar.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart'
    show FollowUser;
import 'package:ustanomi_flutter/features/stories/stories_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';
import 'package:ustanomi_flutter/features/stories/story_playback.dart';
import 'package:ustanomi_flutter/features/stories/story_upload_screen.dart';
import 'package:ustanomi_flutter/features/stories/story_viewer_screen.dart';

StoryItem _item(int id, {bool seen = false, String url = ''}) => StoryItem(
      id: id,
      isVideo: false,
      mediaUrl: url,
      duration: const Duration(seconds: 5),
      caption: 'c$id',
      createdAt: DateTime(2026, 1, 10),
      seen: seen,
    );

StoryGroup _group(int pro, List<StoryItem> items, {bool isMe = false}) =>
    StoryGroup(
        proUserId: pro,
        handle: '@pro$pro',
        displayName: 'Pro $pro',
        isVerified: true,
        isMe: isMe,
        stories: items);

/// Offline repo: no network URLs, so the viewer draws placeholders in tests.
/// Fails the feed until [fail] is cleared (bar error state + retry).
class _FailingStories extends _OfflineStories {
  bool fail = true;
  @override
  Future<List<StoryGroup>> feed() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (fail) throw Exception('ağ yok');
    return super.feed();
  }
}

class _OfflineStories implements StoriesRepository {
  List<StoryGroup> groups = <StoryGroup>[
    _group(2, <StoryItem>[_item(1, seen: true), _item(2), _item(3)]),
    _group(4, <StoryItem>[_item(4)]),
  ];
  final List<int> viewed = <int>[];
  final List<StoryDraft> published = <StoryDraft>[];

  @override
  Future<List<StoryGroup>> feed() async => groups;
  @override
  Future<void> markViewed(int storyId) async {
    viewed.add(storyId);
    groups = groups.map((StoryGroup g) => g.markSeen(storyId)).toList();
  }

  @override
  Future<StoryItem> publish(StoryDraft d,
      {void Function(double)? onProgress}) async {
    published.add(d);
    onProgress?.call(1);
    return _item(99, seen: true);
  }

  @override
  Future<void> delete(int storyId) async {}

  @override
  Future<StoryPoll> vote(int storyId, int option) async => const StoryPoll();

  @override
  Future<void> answer(int storyId, String body) async {}

  @override
  Future<List<StoryAnswer>> answers(int storyId) async => const <StoryAnswer>[];
  @override
  Future<List<StoryViewer>> viewers(int storyId) async => const <StoryViewer>[];
  @override
  Future<List<FollowUser>> closeFriends() async => const <FollowUser>[];

  @override
  Future<void> setCloseFriend(int userId, {required bool on}) async {}
  @override
  Future<List<StoryHighlight>> highlights(int userId) async =>
      const <StoryHighlight>[];

  @override
  Future<({String title, StoryGroup group})> highlight(int id) async =>
      throw UnimplementedError();

  @override
  Future<List<ArchivedStory>> archive() async => const <ArchivedStory>[];

  @override
  Future<int> createHighlight(String title, List<int> storyIds,
          {int? coverStoryId, String? requestId}) async =>
      1;

  @override
  Future<void> updateHighlight(int id,
      {String? title, int? coverStoryId}) async {}

  @override
  Future<void> editHighlightItems(int id,
      {List<int> add = const <int>[],
      List<int> remove = const <int>[]}) async {}

  @override
  Future<void> deleteHighlight(int id) async {}
}

void main() {
  group('StoryGroup', () {
    test('fromJson and firstUnseenIndex', () {
      final StoryGroup g = StoryGroup.fromJson(<String, Object?>{
        'proUserId': 7,
        'handle': '@ali',
        'displayName': 'Ali',
        'isVerified': true,
        'isMe': false,
        'stories': <Object?>[
          <String, Object?>{
            'id': 1,
            'mediaType': 'IMAGE',
            'durationMs': 5000,
            'seen': true,
            'createdAt': '2026-01-10 12:00:00'
          },
          <String, Object?>{
            'id': 2,
            'mediaType': 'VIDEO',
            'durationMs': 9000,
            'seen': false,
            'mediaUrl': 'https://x/v.mp4'
          },
        ],
      });
      expect(g.stories.length, 2);
      expect(g.stories[1].isVideo, isTrue);
      expect(g.stories[1].duration, const Duration(seconds: 9));
      expect(g.hasUnseen, isTrue);
      expect(g.firstUnseenIndex, 1);
      expect(g.markSeen(2).hasUnseen, isFalse);
    });
  });

  group('StoryPlayback', () {
    test('starts at first unseen, walks stories then groups, ends', () {
      final StoryPlayback pb = StoryPlayback(<StoryGroup>[
        _group(2, <StoryItem>[_item(1, seen: true), _item(2), _item(3)]),
        _group(4, <StoryItem>[_item(4)]),
      ]);
      expect(pb.story.id, 2);
      expect(pb.next(), isTrue);
      expect(pb.story.id, 3);
      expect(pb.next(), isTrue); // crosses into group 4
      expect((pb.groupIndex, pb.story.id), (1, 4));
      expect(pb.next(), isFalse); // session over
    });

    test('previous crosses back to the previous group last story', () {
      final StoryPlayback pb = StoryPlayback(<StoryGroup>[
        _group(2, <StoryItem>[_item(1), _item(2)]),
        _group(4, <StoryItem>[_item(4)]),
      ], groupIndex: 1);
      expect(pb.previous(), isTrue);
      expect((pb.groupIndex, pb.story.id), (0, 2));
      pb.previous();
      expect(pb.story.id, 1);
      expect(pb.previous(), isTrue, reason: 'restarts at the very beginning');
      expect(pb.story.id, 1);
    });

    test('tap zones', () {
      expect(StoryPlayback.isBackTap(50, 400), isTrue);
      expect(StoryPlayback.isBackTap(200, 400), isFalse);
    });
  });

  testWidgets('stories bar: add tile first, unseen ring, opens viewer',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _OfflineStories repo = _OfflineStories();
    // A guest never gets the add tile: publishing needs an account.
    await tester.pumpWidget(ProviderScope(
      overrides: [storiesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: Scaffold(body: StoriesBar())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Hikâye ekle'), findsNothing);
    expect(find.text('pro2'), findsOneWidget);

    // Signed in as a demo customer (532…): the add tile comes first, for
    // every account and not only pros.
    final ProviderContainer c = ProviderContainer(overrides: [
      storiesRepositoryProvider.overrideWithValue(repo),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
    expect(c.read(authControllerProvider).isPro, isFalse);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: Scaffold(body: StoriesBar())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Hikâye ekle'), findsOneWidget);
    expect(find.text('pro2'), findsOneWidget);
    expect(find.text('pro4'), findsOneWidget);

    await tester.tap(find.text('pro2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // route transition
    expect(find.byType(StoryViewerScreen), findsOneWidget);
    // Opened at the first unseen story of pro 2 and marked it viewed.
    expect(find.text('c2'), findsOneWidget);
    expect(repo.viewed, <int>[2]);
  });

  testWidgets('viewer: tap right advances, tap left goes back, last tap closes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _OfflineStories repo = _OfflineStories();
    // Signed in: "seen" is recorded (guests skip the request: the server
    // answers them 401).
    final ProviderContainer c = ProviderContainer(overrides: [
      storiesRepositoryProvider.overrideWithValue(repo),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  openStoryViewer(context, repo.groups, 0, autoPlay: false),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('c2'), findsOneWidget);

    final Size size = tester.getSize(find.byType(StoryViewerScreen));
    await tester.tapAt(Offset(size.width * 0.8, size.height / 2));
    await tester.pump();
    expect(find.text('c3'), findsOneWidget);

    await tester.tapAt(Offset(size.width * 0.1, size.height / 2));
    await tester.pump();
    expect(find.text('c2'), findsOneWidget);

    await tester.tapAt(Offset(size.width * 0.8, size.height / 2)); // c3
    await tester.pump();
    await tester
        .tapAt(Offset(size.width * 0.8, size.height / 2)); // group 4: c4
    await tester.pump();
    expect(find.text('c4'), findsOneWidget);
    await tester
        .tapAt(Offset(size.width * 0.8, size.height / 2)); // end -> close
    await tester.pumpAndSettle();
    expect(find.byType(StoryViewerScreen), findsNothing);
    expect(repo.viewed, <int>[2, 3, 4]);
  });

  testWidgets('guest viewer never sends "view"; expired stories are dropped',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _OfflineStories repo = _OfflineStories();
    final StoryItem gone = StoryItem(
        id: 7,
        isVideo: false,
        mediaUrl: '',
        duration: const Duration(seconds: 5),
        caption: 'c7',
        createdAt: DateTime(2026, 1, 10),
        seen: false,
        expiresAt: DateTime(2026, 1, 11));
    expect(gone.isExpired, isTrue);
    repo.groups = <StoryGroup>[
      _group(2, <StoryItem>[_item(2), gone]),
      _group(5, <StoryItem>[gone]),
    ];
    final List<StoryGroup> live = liveStoryGroups(repo.groups);
    expect(live.map((StoryGroup g) => g.proUserId), <int>[2]);
    expect(live.first.stories.map((StoryItem s) => s.id), <int>[2]);

    await tester.pumpWidget(ProviderScope(
      overrides: [storiesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: Scaffold(body: StoriesBar())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('pro5'), findsNothing, reason: 'only expired stories');
    await tester.tap(find.text('pro2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('c2'), findsOneWidget);
    expect(repo.viewed, isEmpty, reason: 'guest: no view request');
  });

  testWidgets('stories bar: loading shimmer, then an error with retry',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _FailingStories repo = _FailingStories();
    await tester.pumpWidget(ProviderScope(
      // No automatic retry: the bar must show the failure itself.
      retry: (int _, Object __) => null,
      overrides: [storiesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: Scaffold(body: StoriesBar())),
    ));
    await tester.pump();
    expect(find.byKey(const Key('stories-loading')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byKey(const Key('stories-error')), findsOneWidget);
    expect(find.text('Hikâyeler yüklenemedi'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Tekrar dene'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stories-error')), findsNothing);
    expect(find.text('pro2'), findsOneWidget);
  });

  test('StoryItem parses expiresAt and the owner-only viewCount', () {
    final StoryItem s = StoryItem.fromJson(<String, Object?>{
      'id': 1,
      'mediaType': 'IMAGE',
      'mediaUrl': 'https://x/y.jpg',
      'expiresAt': '2099-01-01 00:00:00',
      'viewCount': 12,
    });
    expect(s.isExpired, isFalse);
    expect(s.viewCount, 12);
    expect(s.copyWith(seen: true).expiresAt, isNotNull);
    expect(
        StoryItem.fromJson(<String, Object?>{'id': 2, 'viewCount': null})
            .viewCount,
        isNull);
    final StoryViewer v = StoryViewer.fromJson(<String, Object?>{
      'userId': 3,
      'displayName': 'Ayşe',
      'handle': '@ayse',
      'viewedAt': '2026-01-10 10:00:00',
    });
    expect(v.handle, '@ayse');
    expect(v.viewedAt, isNotNull);
  });

  testWidgets('upload: pick a photo, caption, publish',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final _OfflineStories repo = _OfflineStories();
    StoryItem? done;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storiesRepositoryProvider.overrideWithValue(repo),
        storyMediaPickerProvider.overrideWithValue(
            (ImageSource s, bool v) async =>
                PickedStoryMedia(path: '/tmp/p.jpg', isVideo: v)),
      ],
      child: MaterialApp(
        home: StoryUploadScreen(
            showPreview: false, onPublished: (StoryItem s) => done = s),
      ),
    ));
    await tester.tap(find.text('Galeriden fotoğraf'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Bugünkü iş');
    await tester.tap(find.text('Hikâyeni paylaş'));
    await tester.pumpAndSettle();
    expect(repo.published.single.caption, 'Bugünkü iş');
    expect(repo.published.single.isVideo, isFalse);
    expect(done?.id, 99);
  });
}
