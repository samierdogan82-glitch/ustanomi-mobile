import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/stories/stories_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';
import 'package:ustanomi_flutter/features/stories/story_sticker.dart';
import 'package:ustanomi_flutter/features/stories/story_upload_screen.dart';
import 'package:ustanomi_flutter/features/stories/story_viewer_screen.dart';

const StorySticker _poll = StorySticker(
    type: StickerType.poll,
    text: 'Hangisi?',
    options: <String>['Mat', 'Parlak'],
    y: 0.5);

class _RecordingStories extends DemoStoriesRepository {
  final List<StoryDraft> published = <StoryDraft>[];
  @override
  Future<StoryItem> publish(StoryDraft draft,
      {void Function(double progress)? onProgress}) async {
    published.add(draft);
    return super.publish(draft);
  }
}

Future<void> _host(WidgetTester tester, Widget child,
    {List<Override> overrides = const <Override>[]}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
      overrides: overrides, child: MaterialApp(home: Scaffold(body: child))));
  await tester.pumpAndSettle();
}

void main() {
  group('StorySticker JSON', () {
    test('round trip per type', () {
      for (final StorySticker s in <StorySticker>[
        const StorySticker(
            type: StickerType.text, text: 'İndirim!', y: 0.3, color: '#FFB020'),
        _poll,
        const StorySticker(type: StickerType.question, text: 'Sor'),
      ]) {
        final StorySticker back = StorySticker.fromJson(s.toJson())!;
        expect(back.type, s.type);
        expect(back.text, s.text);
        expect(back.options, s.options);
        expect(back.y, s.y);
      }
    });
    test('poll sends options, text sends colour, nothing else leaks', () {
      expect(_poll.toJson().containsKey('color'), isFalse);
      expect(_poll.toJson()['options'], <String>['Mat', 'Parlak']);
    });
    test('unknown type / bad colour / bad y are tamed', () {
      expect(StorySticker.fromJson(<String, Object?>{'type': 'LINK'}), isNull);
      final StorySticker s = StorySticker.fromJson(<String, Object?>{
        'type': 'TEXT',
        'text': 'x',
        'color': 'red',
        'y': 7
      })!;
      expect(s.color, '#FFFFFF');
      expect(s.y, 0.9);
    });
    test('poll percent', () {
      const StoryPoll p = StoryPoll(counts: <int>[1, 3]);
      expect(p.total, 4);
      expect(p.percent(0), 25);
      expect(p.percent(1), 75);
      expect(const StoryPoll().percent(0), 0);
    });
  });

  group('StickerOverlay', () {
    testWidgets('poll: buttons before voting, percentages after',
        (WidgetTester tester) async {
      final List<int> votes = <int>[];
      await _host(tester, StickerOverlay(sticker: _poll, onVote: votes.add));
      await tester.tap(find.bySemanticsLabel('Oy ver: Parlak'));
      expect(votes, <int>[1]);

      await _host(
          tester,
          const StickerOverlay(
              sticker: _poll, poll: StoryPoll(counts: <int>[1, 3], myVote: 1)));
      expect(find.text('%75'), findsOneWidget);
      expect(find.text('4 oy'), findsOneWidget);
      expect(find.bySemanticsLabel('Oy ver: Parlak'), findsNothing);
    });

    testWidgets('owner sees poll results without voting',
        (WidgetTester tester) async {
      await _host(
          tester,
          const StickerOverlay(
              sticker: _poll,
              isMine: true,
              poll: StoryPoll(counts: <int>[2, 2])));
      expect(find.text('%50'), findsNWidgets(2));
    });

    testWidgets('question: viewers answer, the owner sees answers',
        (WidgetTester tester) async {
      const StorySticker q =
          StorySticker(type: StickerType.question, text: 'Sor bakalım');
      int answers = 0;
      await _host(
          tester, StickerOverlay(sticker: q, onAnswer: () => answers++));
      await tester.tap(find.bySemanticsLabel('Soruyu yanıtla'));
      expect(answers, 1);
      await _host(tester,
          const StickerOverlay(sticker: q, isMine: true, answerCount: 3));
      expect(find.text('Yanıtlar (3)'), findsOneWidget);
    });
  });

  group('StoryViewerScreen', () {
    testWidgets('vote on a poll story, results show at once',
        (WidgetTester tester) async {
      final DemoStoriesRepository repo = DemoStoriesRepository();
      final List<StoryGroup> groups = await repo.feed();
      // Demo: Mehmet's 2nd story (102) carries the poll.
      final StoryGroup mehmet = groups.first.mapStories(
          (StoryItem s) => s.id == 101 ? s.copyWith(seen: true) : s);
      await _host(tester,
          StoryViewerScreen(groups: <StoryGroup>[mehmet], autoPlay: false),
          overrides: [storiesRepositoryProvider.overrideWithValue(repo)]);
      expect(find.text('Hangisi daha iyi?'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Oy ver: Sonrası'));
      await tester.pumpAndSettle();
      expect(find.text('21 oy'), findsOneWidget);
      expect(find.text('%86'), findsOneWidget);
    });

    testWidgets('answer a question sticker', (WidgetTester tester) async {
      final DemoStoriesRepository repo = DemoStoriesRepository();
      final List<StoryGroup> groups = await repo.feed();
      await _host(tester,
          StoryViewerScreen(groups: <StoryGroup>[groups[1]], autoPlay: false),
          overrides: [storiesRepositoryProvider.overrideWithValue(repo)]);
      await tester.tap(find.bySemanticsLabel('Soruyu yanıtla'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Kaç saat sürdü?');
      await tester.tap(find.text('Gönder'));
      await tester.pumpAndSettle();
      expect(find.text('Yanıtın gönderildi.'), findsOneWidget);
      expect((await repo.answers(201)).single.body, 'Kaç saat sürdü?');
    });
  });

  testWidgets('upload: add a poll sticker, it goes with the story',
      (WidgetTester tester) async {
    final _RecordingStories repo = _RecordingStories();
    await _host(tester, const StoryUploadScreen(showPreview: false),
        overrides: [
          storiesRepositoryProvider.overrideWithValue(repo),
          storyMediaPickerProvider.overrideWithValue(
              (ImageSource s, bool v) async =>
                  PickedStoryMedia(path: '/tmp/p.jpg', isVideo: v)),
        ]);
    await tester.tap(find.text('Galeriden fotoğraf'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Çıkartma ekle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anket'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Soru'), 'Hangi renk?');
    await tester.pump(); // the field enables "Ekle"
    await tester.tap(find.text('Ekle'));
    await tester.pumpAndSettle();
    expect(find.text('Hangi renk?'), findsOneWidget, reason: 'previewed');

    await tester.tap(find.byTooltip('Çıkartmayı aşağı taşı'));
    await tester.pump();
    await tester.tap(find.text('Hikâyeni paylaş'));
    await tester.pumpAndSettle();
    final StorySticker st = repo.published.single.sticker!;
    expect(st.type, StickerType.poll);
    expect(st.text, 'Hangi renk?');
    expect(st.options, <String>['Evet', 'Hayır']);
    expect(st.y, closeTo(0.8, 0.001));
  });
}
