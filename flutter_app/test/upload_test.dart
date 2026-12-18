import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/poster_image.dart';
import 'package:ustanomi_flutter/features/feed/video_pool.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';
import 'package:ustanomi_flutter/features/upload/upload_screen.dart';

VideoUploadDraft _draft({
  String title = 'Banyo seramiği',
  String category = 'Tesisat',
  Duration duration = const Duration(seconds: 30),
  int size = 10 * 1024 * 1024,
}) =>
    VideoUploadDraft(
      filePath: '/tmp/v.mp4',
      title: title,
      category: category,
      description: '',
      startingPriceKurus: 75000,
      duration: duration,
      sizeBytes: size,
    );

/// The button sits below the fold of the lazy ListView.
Future<void> tapPublish(WidgetTester tester) async {
  final Finder btn = find.widgetWithText(FilledButton, 'Paylaş');
  await tester.scrollUntilVisible(btn, 100,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
}

void main() {
  group('VideoUploadDraft', () {
    test('valid draft passes', () => expect(_draft().validate(), isEmpty));
    test('rejects long, large, untitled videos', () {
      expect(_draft(duration: const Duration(seconds: 61)).validate(),
          contains('video'));
      expect(_draft(size: kMaxVideoBytes + 1).validate(), contains('video'));
      expect(_draft(title: 'abc', category: '').validate().keys,
          containsAll(<String>['title', 'category']));
    });
    test('fields match talent_feed share_talent contract', () {
      final Map<String, Object?> f = _draft().fields();
      expect(f['action'], 'share_talent');
      expect(f['skillTitle'], 'Banyo seramiği');
      expect(f['clusterCode'], 'HOME_TECH');
      expect(f['startingPriceTl'], '750.00');
    });
  });

  test('isRemoteVideo distinguishes URLs from device files', () {
    expect(isRemoteVideo('https://x/y.mp4'), isTrue);
    expect(isRemoteVideo('/data/user/0/app/cache/v.mp4'), isFalse);
  });

  test('demo upload reports progress and lands on top of the feed', () async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    final List<double> progress = <double>[];
    final FeedVideo v = await DemoUploadRepository(step: Duration.zero)
        .upload(_draft(), onProgress: progress.add);
    expect(progress.last, 1.0);
    expect(v.videoUrl, '/tmp/v.mp4');

    c.read(myUploadsProvider.notifier).add(v);
    final List<FeedVideo> feed = await c
        .read(remoteFeedProvider(FeedScope.forYou).future)
        .then((_) => c.read(feedProvider(FeedScope.forYou)).value!);
    expect(feed.first.id, v.id);
    expect(feed.length, demoFeed.length + 1);
  });

  testWidgets('pick from gallery, validate, publish with progress',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    FeedVideo? published;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        videoPickerProvider.overrideWithValue((ImageSource _) async =>
            const PickedVideo(
                path: '/tmp/pick.mp4',
                sizeBytes: 5 * 1024 * 1024,
                duration: Duration(seconds: 20))),
        uploadRepositoryProvider.overrideWithValue(
            DemoUploadRepository(step: const Duration(milliseconds: 10))),
        // No platform plugin in widget tests: pretend a poster was made.
        posterGeneratorProvider
            .overrideWithValue((String _) async => '/tmp/pick.jpg'),
      ],
      child: MaterialApp(
        home: UploadScreen(
            showPreview: false, onPublished: (FeedVideo v) => published = v),
      ),
    ));

    await tester.tap(find.text('Galeriden seç'));
    await tester.pumpAndSettle();
    expect(find.textContaining('20 sn'), findsOneWidget);
    expect(find.byType(PosterImage), findsOneWidget,
        reason: 'the generated cover shows next to the video details');

    await tapPublish(tester);
    await tester.pump();
    expect(find.text('Başlık en az 4 karakter olmalı.'), findsOneWidget);
    expect(published, isNull);

    await tester.ensureVisible(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).first, 'Mutfak dolabı montajı');
    await tester.pumpAndSettle();
    final Finder cat = find.widgetWithText(FilterChip, 'Mobilya Montaj');
    await tester.scrollUntilVisible(cat, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(cat);
    await tester.pumpAndSettle();
    await tester.tap(cat);
    await tester.pumpAndSettle();
    await tapPublish(tester);
    await tester.pump(const Duration(milliseconds: 35));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(published?.category, 'Mobilya Montaj');
    expect(published?.videoUrl, '/tmp/pick.mp4');
  });
}
