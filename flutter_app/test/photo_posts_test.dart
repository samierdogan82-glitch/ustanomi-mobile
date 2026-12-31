import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/feed/before_after_screen.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/photo_carousel.dart';
import 'package:ustanomi_flutter/features/social/video_grid.dart';
import 'package:ustanomi_flutter/features/upload/photo_upload_screen.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';

class _FeedServer implements HttpClientAdapter {
  _FeedServer(this.body);
  final Object body;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(jsonEncode(body), 200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          });

  @override
  void close({bool force = false}) {}
}

const FeedVideo _photoPost = FeedVideo(
  id: '9',
  videoUrl: '',
  photos: <String>[
    'https://cdn/a.jpg',
    'https://cdn/b.jpg',
    'https://cdn/c.jpg'
  ],
  posterUrl: 'https://cdn/a.jpg',
  proName: 'Ali',
  handle: 'ali',
  category: 'Boya',
  caption: 'Önce / sonra',
  city: '',
  rating: 0,
  likesCount: 0,
  verifiedKyc: false,
);

void main() {
  group('FeedVideo photos', () {
    test('reads photos; a photo post has no video', () {
      final FeedVideo v = FeedVideo.fromJson(<String, Object?>{
        'id': 9,
        'mediaType': 'PHOTO',
        'photos': <Object?>['https://cdn/a.jpg', '', 3, 'https://cdn/b.jpg'],
      });
      expect(v.photos, <String>['https://cdn/a.jpg', 'https://cdn/b.jpg']);
      expect(v.isPhoto, isTrue);
      expect(FeedVideo.fromJson(<String, Object?>{'videoUrl': 'x'}).isPhoto,
          isFalse);
    });

    test('the feed keeps photo posts (they have no videoUrl)', () async {
      final FeedRepository repo = FeedRepository(
          ApiClient(Dio(BaseOptions(baseUrl: 'https://example.invalid'))
            ..httpClientAdapter = _FeedServer(<String, Object?>{
              'status': 'ok',
              'talents': <Object?>[
                <String, Object?>{'id': 1, 'videoUrl': 'https://cdn/v.mp4'},
                <String, Object?>{
                  'id': 2,
                  'mediaType': 'PHOTO',
                  'photos': <String>['https://cdn/p.jpg']
                },
                <String, Object?>{'id': 3},
              ],
            })));
      expect((await repo.fetchFeed()).map((FeedVideo v) => v.id),
          <String>['1', '2']);
    });
  });

  group('PhotoUploadDraft', () {
    PhotoUploadDraft d(List<String> photos,
            {String title = 'Mutfak tadilatı'}) =>
        PhotoUploadDraft(
            photoPaths: photos,
            title: title,
            category: 'Boya',
            description: '',
            startingPriceKurus: 0);

    test('needs 1-10 photos and a title', () {
      expect(d(<String>[]).validate()['photos'], isNotNull);
      expect(
          d(List<String>.filled(11, '/p.jpg')).validate()['photos'], isNotNull);
      expect(
          d(<String>['/p.jpg'], title: 'abc').validate()['title'], isNotNull);
      expect(d(<String>['/p.jpg']).validate(), isEmpty);
    });

    test('files are photos[0..n-1] in order', () {
      expect(d(<String>['/a.jpg', '/b.jpg']).files(), <String, String>{
        'photos[0]': '/a.jpg',
        'photos[1]': '/b.jpg',
      });
    });
  });

  testWidgets('carousel: swipe sideways, counter and dots follow',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
        home:
            Scaffold(body: PhotoCarousel(photos: <String>['/a', '/b', '/c']))));
    expect(find.text('1/3'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    expect(find.bySemanticsLabel('Fotoğraf 2 / 3'), findsOneWidget);
  });

  testWidgets('one photo: no counter', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: PhotoCarousel(photos: <String>['/a']))));
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets('grid tile: stack icon instead of play',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: VideoGrid(videos: <FeedVideo>[_photoPost])))));
    expect(find.byIcon(Icons.collections_outlined), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  });

  testWidgets('photo upload: pick, remove, publish',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final List<int> asked = <int>[];
    final List<FeedVideo> published = <FeedVideo>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        photoPickerProvider.overrideWithValue((int max) async {
          asked.add(max);
          return <String>['/p/1.jpg', '/p/2.jpg', '/p/3.jpg'];
        }),
        uploadRepositoryProvider.overrideWithValue(
            DemoUploadRepository(step: const Duration(milliseconds: 10))),
      ],
      child: MaterialApp(home: PhotoUploadScreen(onPublished: published.add)),
    ));
    await tester.tap(find.bySemanticsLabel('Fotoğraf seç'));
    await tester.pumpAndSettle();
    expect(asked, <int>[kMaxPhotos]);
    expect(find.text('3/10 fotoğraf · ilki kapak'), findsOneWidget);
    expect(find.text('Kapak'), findsOneWidget);

    await tester.tap(find.byTooltip('Fotoğrafı çıkar').first);
    await tester.pump();
    expect(find.text('2/10 fotoğraf · ilki kapak'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Salon boyası');
    final Finder cat = find.text('Boya & Badana');
    await tester.scrollUntilVisible(cat, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(cat);
    await tester.pumpAndSettle();
    await tester.tap(cat);
    final Finder publish = find.text('Paylaş');
    await tester.scrollUntilVisible(publish, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(publish);
    await tester.pumpAndSettle();
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(published.single.photos, <String>['/p/2.jpg', '/p/3.jpg']);
    expect(published.single.isPhoto, isTrue);
  });

  testWidgets(
      'UST-150 014 BeforeAfterScreen shows photo, pro card and Teklif al',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: buildUstanomiTheme(brightness: Brightness.light),
        home: const BeforeAfterScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Öncesi ve sonrası'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('Marangoz · Selçuklu'), findsOneWidget);
    expect(find.text('28 yorum'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Teklif al'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
