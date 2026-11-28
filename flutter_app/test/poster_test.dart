import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/poster_image.dart';
import 'package:ustanomi_flutter/features/social/video_grid.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';

FeedVideo _v(String? poster) => FeedVideo(
      id: 'v1',
      videoUrl: 'https://x/v.mp4',
      proName: 'Usta',
      handle: 'usta',
      category: 'Elektrik',
      caption: 'Pano',
      city: 'İstanbul',
      rating: 5,
      likesCount: 3,
      verifiedKyc: true,
      posterUrl: poster,
    );

void main() {
  test('poster source: network, local file, or none', () {
    expect(posterSourceKind(null), PosterSource.none);
    expect(posterSourceKind('  '), PosterSource.none);
    expect(posterSourceKind('https://cdn/p.jpg'), PosterSource.network);
    expect(posterSourceKind('http://cdn/p.jpg'), PosterSource.network);
    expect(posterSourceKind('/data/user/0/app/cache/p.jpg'), PosterSource.file);
    expect(posterSourceKind(r'C:\tmp\p.jpg'), PosterSource.file,
        reason: 'a drive letter is not a URL scheme we fetch');
  });

  testWidgets('PosterImage shows the fallback when there is no poster',
      (WidgetTester tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: PosterImage(url: null, fallback: Text('yok')),
    ));
    expect(find.text('yok'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('grid tiles draw the poster only when the video has one',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VideoGrid(videos: <FeedVideo>[
              _v(null),
              _v('/tmp/does-not-exist.jpg'),
            ]),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(PosterImage), findsOneWidget);
    expect(find.text('Pano'), findsNWidgets(2));
  });

  test('a device-made poster travels with the upload and into the feed card',
      () async {
    const VideoUploadDraft d = VideoUploadDraft(
      filePath: '/tmp/v.mp4',
      title: 'Pano yenileme',
      category: 'Elektrik',
      description: '',
      startingPriceKurus: 0,
      duration: Duration(seconds: 10),
      sizeBytes: 1000,
      posterPath: '/tmp/v.jpg',
    );
    expect(d.validate(), isEmpty);
    expect(d.fields().containsKey('poster'), isFalse,
        reason: 'the poster is a file part, not a text field');
    final FeedVideo v =
        await DemoUploadRepository(step: Duration.zero).upload(d);
    expect(v.posterUrl, '/tmp/v.jpg');
  });
}
