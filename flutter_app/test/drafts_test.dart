import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/upload/drafts.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';
import 'package:ustanomi_flutter/features/upload/upload_screen.dart';

const Duration _s = Duration(seconds: 1);

VideoDraft _d(String id, String video,
        {DateTime? at, String title = 'Banyo', String? poster}) =>
    VideoDraft(
      id: id,
      videoPath: video,
      posterPath: poster,
      title: title,
      category: 'Elektrik',
      priceKurus: 75000,
      duration: _s * 40,
      sizeBytes: 10,
      edit: ClipEdit(start: _s * 2, end: _s * 12, coverAt: _s * 4),
      savedAt: at ?? DateTime(2026, 12, 1, 10),
    );

void main() {
  test('VideoDraft JSON round trip keeps trim and cover', () {
    final VideoDraft back = VideoDraft.fromJson(_d('a', '/v.mp4').toJson());
    expect(back.title, 'Banyo');
    expect(back.priceKurus, 75000);
    expect(back.duration, _s * 40);
    expect(back.edit!.start, _s * 2);
    expect(back.edit!.end, _s * 12);
    expect(back.edit!.coverAt, _s * 4);
    expect(back.savedAt, DateTime(2026, 12, 1, 10));
  });

  group('FileDraftStore', () {
    late Directory root;
    late FileDraftStore store;
    late File video;
    late File poster;

    setUp(() {
      root = Directory.systemTemp.createTempSync('drafts_test');
      store = FileDraftStore(() async => root);
      final Directory cache = Directory('${root.path}/cache')..createSync();
      video = File('${cache.path}/pick.mp4')..writeAsBytesSync(<int>[1, 2, 3]);
      poster = File('${cache.path}/pick.jpg')..writeAsBytesSync(<int>[9]);
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('save copies the files out of the cache', () async {
      final VideoDraft s =
          await store.save(_d('a', video.path, poster: poster.path));
      expect(s.videoPath, isNot(video.path));
      expect(s.videoPath, isNot(contains('/'))); // relative filename only
      video.deleteSync(); // the OS clears its cache
      poster.deleteSync();
      final List<VideoDraft> list = await store.list();
      expect(list.single.videoPath, s.videoPath);
      final Directory draftFolder = Directory('${root.path}/drafts/a');
      final PickedVideo resolved = list.single.resolveIn(draftFolder);
      expect(File(resolved.posterPath!).readAsBytesSync(), <int>[9]);
    });

    test('newest first; saving the same id replaces it', () async {
      await store.save(_d('a', video.path, at: DateTime(2026, 1, 1)));
      await store.save(_d('b', video.path, at: DateTime(2026, 2, 1)));
      await store
          .save(_d('a', video.path, at: DateTime(2026, 3, 1), title: 'Yeni'));
      final List<VideoDraft> list = await store.list();
      expect(list.map((VideoDraft d) => d.id), <String>['a', 'b']);
      expect(list.first.title, 'Yeni');
    });

    test('delete removes the entry and its folder', () async {
      await store.save(_d('a', video.path));
      await store.delete('a');
      expect(await store.list(), isEmpty);
      expect(Directory('${root.path}/drafts/a').existsSync(), isFalse);
    });

    test('a draft whose video vanished is dropped', () async {
      final VideoDraft s = await store.save(_d('a', video.path));
      final Directory draftFolder = Directory('${root.path}/drafts/a');
      File('${draftFolder.path}/${s.videoPath}').deleteSync();
      expect(await store.list(), isEmpty);
    });

    test('a broken index reads as empty', () async {
      Directory('${root.path}/drafts').createSync();
      File('${root.path}/drafts/index.json').writeAsStringSync('{bozuk');
      expect(await store.list(), isEmpty);
    });
  });

  group('Upload screen', () {
    Future<(ProviderContainer, List<FeedVideo>, List<int>)> pump(
        WidgetTester tester, MemoryDraftStore store,
        {VideoDraft? draft}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final List<FeedVideo> published = <FeedVideo>[];
      final List<int> saved = <int>[];
      final ProviderContainer c = ProviderContainer(overrides: [
        draftStoreProvider.overrideWithValue(store),
        videoPickerProvider.overrideWithValue((ImageSource _) async =>
            const PickedVideo(
                path: '/tmp/pick.mp4',
                sizeBytes: 1024,
                duration: Duration(seconds: 20))),
        uploadRepositoryProvider.overrideWithValue(
            DemoUploadRepository(step: const Duration(milliseconds: 10))),
        posterGeneratorProvider
            .overrideWithValue((String _) async => '/tmp/pick.jpg'),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(
            body: UploadScreen(
              showPreview: false,
              draft: draft,
              onPublished: published.add,
              onDraftSaved: () => saved.add(1),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (c, published, saved);
    }

    testWidgets('"Taslak" keeps the form and the video',
        (WidgetTester tester) async {
      final MemoryDraftStore store = MemoryDraftStore();
      final (_, _, List<int> saved) = await pump(tester, store);
      await tester.tap(find.text('Galeriden seç'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Pano yenileme');
      await tester.scrollUntilVisible(find.text('Taslak'), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Taslak'));
      await tester.pumpAndSettle();
      expect(saved, <int>[1]);
      final VideoDraft d = (await store.list()).single;
      expect(d.title, 'Pano yenileme');
      expect(d.videoPath, '/tmp/pick.mp4');
      expect(d.posterPath, '/tmp/pick.jpg');
      expect(d.duration, _s * 20);
    });

    testWidgets('opening a draft fills the form; publishing deletes it',
        (WidgetTester tester) async {
      final MemoryDraftStore store = MemoryDraftStore();
      await store.save(_d('a', '/tmp/pick.mp4'));
      final (_, List<FeedVideo> published, _) =
          await pump(tester, store, draft: (await store.list()).single);
      expect(find.text('Banyo'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('750'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('750'), findsOneWidget);
      expect(find.textContaining('Kırpıldı: 0:02 – 0:12'), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextField, 'Banyo'), 'Banyo seramiği');
      final Finder publish = find.text('Paylaş');
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(published.single.title, 'Banyo seramiği');
      expect(await store.list(), isEmpty);
    });
  });
}
