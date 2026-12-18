import 'dart:convert';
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
      store = FileDraftStore(() async => root, userId: 1);
      final Directory cache = Directory('${root.path}/cache')..createSync();
      video = File('${cache.path}/pick.mp4')..writeAsBytesSync(<int>[1, 2, 3]);
      poster = File('${cache.path}/pick.jpg')..writeAsBytesSync(<int>[9]);
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('save copies the files out of the cache', () async {
      final VideoDraft s =
          await store.save(_d('a', video.path, poster: poster.path));
      expect(s.videoPath, isNot(video.path));
      expect(s.videoPath, contains('/drafts/u1/a/'));
      video.deleteSync(); // the OS clears its cache
      poster.deleteSync();
      final List<VideoDraft> list = await store.list();
      expect(list.single.videoPath, s.videoPath);
      expect(File(list.single.posterPath!).readAsBytesSync(), <int>[9]);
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
      expect(Directory('${root.path}/drafts/u1/a').existsSync(), isFalse);
    });

    test('a draft whose video vanished is dropped', () async {
      final VideoDraft s = await store.save(_d('a', video.path));
      File(s.videoPath).deleteSync();
      expect(await store.list(), isEmpty);
    });

    test('a broken index reads as empty', () async {
      Directory('${root.path}/drafts/u1').createSync(recursive: true);
      File('${root.path}/drafts/u1/index.json').writeAsStringSync('{bozuk');
      expect(await store.list(), isEmpty);
    });

    test('re-saving a stored draft keeps its video (no self copy)', () async {
      final VideoDraft s = await store.save(_d('a', video.path));
      final VideoDraft again = await store.save(s.copyWith());
      expect(again.videoPath, s.videoPath);
      expect(File(again.videoPath).readAsBytesSync(), <int>[1, 2, 3]);
      expect(video.existsSync(), isTrue); // the source is never removed
    });

    test('index.json holds relative paths; list returns full ones', () async {
      final VideoDraft s = await store.save(_d('a', video.path));
      final String raw =
          File('${root.path}/drafts/u1/index.json').readAsStringSync();
      expect(raw, contains('"videoPath":"a/video.mp4"'));
      final VideoDraft back = (await store.list()).single;
      expect(back.videoPath, s.videoPath);
      expect(File(back.picked.path).existsSync(), isTrue);
    });

    test('an old absolute path still loads, even after a container move',
        () async {
      final Directory dir = Directory('${root.path}/drafts/u1/a')
        ..createSync(recursive: true);
      File('${dir.path}/video.mp4').writeAsBytesSync(<int>[7]);
      final File index = File('${root.path}/drafts/u1/index.json');
      index.writeAsStringSync(jsonEncode(<Object?>[
        _d('a', '/var/old-container/drafts/a/video.mp4').toJson(),
      ]));
      expect((await store.list()).single.videoPath,
          '${root.path}/drafts/u1/a/video.mp4');

      // An absolute path that still exists is kept as it is.
      index.writeAsStringSync(jsonEncode(<Object?>[
        _d('a', '${dir.path}/video.mp4').toJson(),
      ]));
      expect((await store.list()).single.videoPath, '${dir.path}/video.mp4');
    });

    test('resolveIn joins relative paths onto the base', () {
      final VideoDraft d =
          _d('a', 'a/video.mp4', poster: 'a/cover.jpg').resolveIn('/base');
      expect(d.videoPath, '/base/a/video.mp4');
      expect(d.posterPath, '/base/a/cover.jpg');
    });

    test('drafts are isolated per account', () async {
      final FileDraftStore other = FileDraftStore(() async => root, userId: 2);
      final FileDraftStore guest = FileDraftStore(() async => root);
      await store.save(_d('a', video.path, title: 'Birinin'));
      expect(await other.list(), isEmpty);
      expect(await guest.list(), isEmpty);
      await other.save(_d('a', video.path, title: 'Ötekinin'));
      expect((await store.list()).single.title, 'Birinin');
      await store.delete('a');
      expect((await other.list()).single.title, 'Ötekinin');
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
      expect(find.textContaining('Kırpıldı: 0:02 – 0:12'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextField, 'Banyo'), 'Banyo seramiği');
      await tester.scrollUntilVisible(find.text('750'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('750'), findsOneWidget);

      final Finder publish = find.text('Paylaş');
      await tester.scrollUntilVisible(publish, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(published.single.title, 'Banyo seramiği');
      expect(await store.list(), isEmpty);
    });
  });
}
