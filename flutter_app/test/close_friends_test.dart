import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';
import 'package:ustanomi_flutter/features/stories/close_friends_screen.dart';
import 'package:ustanomi_flutter/features/stories/stories_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';
import 'package:ustanomi_flutter/features/stories/story_ring.dart';
import 'package:ustanomi_flutter/features/stories/story_upload_screen.dart';
import 'package:ustanomi_flutter/features/stories/story_viewer_screen.dart';

class _Recording extends DemoStoriesRepository {
  final List<StoryDraft> published = <StoryDraft>[];
  @override
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress}) {
    published.add(draft);
    return super.publish(draft);
  }
}

Future<void> _host(WidgetTester tester, Widget child,
    {List<Override> overrides = const <Override>[]}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: MaterialApp(home: child)));
  await tester.pumpAndSettle();
}

StoryItem _story(
        {bool cf = true, String url = 'https://x/api/story_media.php?id=5'}) =>
    StoryItem(
      id: 5,
      isVideo: false,
      mediaUrl: url,
      duration: const Duration(seconds: 5),
      caption: '',
      createdAt: DateTime(2026, 12, 1),
      seen: false,
      closeFriends: cf,
    );

void main() {
  test('model reads closeFriends; green ring wins over the gradient', () {
    expect(
        StoryItem.fromJson(<String, Object?>{'closeFriends': true})
            .closeFriends,
        isTrue);
    expect(StoryItem.fromJson(<String, Object?>{}).closeFriends, isFalse);
    expect(storyRingStateOf(true, true), StoryRingState.closeFriends);
    expect(storyRingStateOf(true, false), StoryRingState.unseen);
    expect(storyRingStateOf(false, false), StoryRingState.seen);
  });

  test('request ids are unique UUID-shaped keys', () {
    final String a = newStoryRequestId();
    expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
            .hasMatch(a),
        isTrue);
    expect(newStoryRequestId(), isNot(a));
  });

  group('DemoStoriesRepository', () {
    const StoryDraft cf = StoryDraft(
        filePath: '/p.jpg',
        isVideo: false,
        caption: '',
        audience: StoryAudience.closeFriends,
        requestId: 'aaaaaaaa-bbbb');

    test('empty list: refused, never posted to everyone', () async {
      final DemoStoriesRepository r = DemoStoriesRepository();
      await expectLater(
          r.publish(cf),
          throwsA(isA<ApiException>().having(
              (ApiException e) => e.errorCode, 'code', kCloseFriendsEmpty)));
      expect((await r.feed()).any((StoryGroup g) => g.isMe), isFalse);
    });

    test('retry with the same key makes one story', () async {
      final DemoStoriesRepository r = DemoStoriesRepository();
      await r.setCloseFriend(2, on: true);
      final StoryItem a = await r.publish(cf);
      final StoryItem b = await r.publish(cf);
      expect(b.id, a.id);
      expect(a.closeFriends, isTrue);
      final StoryGroup mine =
          (await r.feed()).firstWhere((StoryGroup g) => g.isMe);
      expect(mine.stories.length, 1);
    });
  });

  testWidgets('close friends screen: add, remove, search',
      (WidgetTester tester) async {
    final DemoStoriesRepository stories = DemoStoriesRepository();
    await _host(tester, const CloseFriendsScreen(), overrides: [
      storiesRepositoryProvider.overrideWithValue(stories),
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    expect(find.text('Listende (0)'), findsOneWidget);
    expect(find.text('Ali Çelik'), findsOneWidget); // a demo follower

    await tester.tap(find.widgetWithText(FilledButton, 'Ekle').first);
    await tester.pumpAndSettle();
    expect(find.text('Listende (1)'), findsOneWidget);
    expect((await stories.closeFriends()).length, 1);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(
        find.text('Eklenecek kişi yok. Takipçilerin ve takip ettiğin '
            'uzmanlar burada çıkar.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    await tester.tap(find.widgetWithText(OutlinedButton, 'Çıkar'));
    await tester.pumpAndSettle();
    expect(find.text('Listende (0)'), findsOneWidget);
    expect(await stories.closeFriends(), isEmpty);
  });

  testWidgets(
      'upload to close friends: empty list prompt, add, media kept, publish',
      (WidgetTester tester) async {
    final _Recording stories = _Recording();
    int picks = 0;
    await _host(tester, const StoryUploadScreen(showPreview: false),
        overrides: [
          storiesRepositoryProvider.overrideWithValue(stories),
          socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
          storyMediaPickerProvider
              .overrideWithValue((ImageSource s, bool v) async {
            picks++;
            return PickedStoryMedia(path: '/tmp/p.jpg', isVideo: v);
          }),
        ]);
    await tester.tap(find.text('Galeriden fotoğraf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yakın Arkadaşlar'));
    await tester.pumpAndSettle();
    expect(find.text('Yakın arkadaş listen boş.'), findsOneWidget);

    // Publishing now is refused locally; nothing is sent.
    await tester.tap(find.text('Hikâyeni paylaş'));
    await tester.pumpAndSettle();
    expect(stories.published, isEmpty);
    expect(find.textContaining('Önce listeye kişi ekle'), findsOneWidget);

    await tester.tap(find.text('Kişi ekle'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Ekle').first);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Yakın arkadaş listen boş.'), findsNothing);
    expect(find.text('Hikâyeni paylaş'), findsOneWidget,
        reason: 'back on the same draft, media still picked');
    expect(picks, 1);

    await tester.tap(find.text('Hikâyeni paylaş'));
    await tester.pumpAndSettle();
    expect(stories.published.single.audience, StoryAudience.closeFriends);
    expect(stories.published.single.requestId, isNotNull);
  });

  testWidgets('viewer: badge, and private media asked with the session cookie',
      (WidgetTester tester) async {
    final SessionInterceptor session = SessionInterceptor()
      ..restore(<String, String>{'PHPSESSID': 'abc'}, 't');
    final ApiClient api = ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid')),
        session: session);
    final StoryGroup g = StoryGroup(
        proUserId: 9,
        handle: '@a',
        displayName: 'A',
        isVerified: false,
        isMe: false,
        stories: <StoryItem>[_story()]);
    await _host(
        tester, StoryViewerScreen(groups: <StoryGroup>[g], autoPlay: false),
        overrides: [
          apiClientProvider.overrideWithValue(api),
          storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        ]);
    expect(find.text('Yakın Arkadaşlar'), findsOneWidget);
    final Image img = tester.widget<Image>(find.byType(Image).first);
    expect((img.image as NetworkImage).headers,
        <String, String>{'Cookie': 'PHPSESSID=abc'});
  });

  testWidgets('viewer: public media carries no cookie',
      (WidgetTester tester) async {
    final StoryGroup g = StoryGroup(
        proUserId: 9,
        handle: '@a',
        displayName: 'A',
        isVerified: false,
        isMe: false,
        stories: <StoryItem>[
          _story(cf: false, url: 'https://x/uploads/stories/a.jpg')
        ]);
    await _host(
        tester, StoryViewerScreen(groups: <StoryGroup>[g], autoPlay: false),
        overrides: [
          storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
        ]);
    expect(find.text('Yakın Arkadaşlar'), findsNothing);
    final Image img = tester.widget<Image>(find.byType(Image).first);
    expect((img.image as NetworkImage).headers, isEmpty);
  });

  for (final double w in <double>[320, 390, 430]) {
    testWidgets('upload audience row fits at ${w.toInt()} px',
        (WidgetTester tester) async {
      tester.view.physicalSize = Size(w * 3, 700 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          storiesRepositoryProvider.overrideWithValue(DemoStoriesRepository()),
          storyMediaPickerProvider.overrideWithValue(
              (ImageSource s, bool v) async =>
                  PickedStoryMedia(path: '/tmp/p.jpg', isVideo: v)),
        ],
        child: const MaterialApp(home: StoryUploadScreen(showPreview: false)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Galeriden fotoğraf'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yakın Arkadaşlar'));
      await tester.pumpAndSettle();
      expect(find.text('Yakın arkadaş listen boş.'), findsOneWidget);
      // An overflow fails the test by itself (flutter_test reports it).
    });
  }
}
