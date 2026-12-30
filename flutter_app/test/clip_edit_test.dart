import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/upload/clip_edit_screen.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';
import 'package:ustanomi_flutter/features/upload/upload_screen.dart';

const Duration _s = Duration(seconds: 1);

VideoUploadDraft _draft(
        {Duration duration = const Duration(seconds: 30), ClipEdit? edit}) =>
    VideoUploadDraft(
      filePath: '/v.mp4',
      title: 'Banyo seramiği',
      category: 'Elektrik',
      description: '',
      startingPriceKurus: 0,
      duration: duration,
      sizeBytes: 1000,
      edit: edit,
    );

void main() {
  group('clampClipRange', () {
    test('keeps a valid range', () {
      final r = clampClipRange(_s * 2, _s * 10, _s * 30, movedStart: true);
      expect(r.start, _s * 2);
      expect(r.end, _s * 10);
    });
    test('at least 1 s: the moved thumb wins', () {
      final a = clampClipRange(_s * 10, _s * 10, _s * 30, movedStart: true);
      expect(a.start, _s * 9);
      expect(a.end, _s * 10);
      final b = clampClipRange(_s * 10, _s * 10, _s * 30, movedStart: false);
      expect(b.start, _s * 10);
      expect(b.end, _s * 11);
    });
    test('at most 60 s: the other thumb follows', () {
      final r = clampClipRange(_s * 5, _s * 90, _s * 120, movedStart: false);
      expect(r.start, _s * 30);
      expect(r.end, _s * 90);
    });
    test('stays inside the video', () {
      final r = clampClipRange(-_s, _s * 40, _s * 20, movedStart: true);
      expect(r.start, Duration.zero);
      expect(r.end, _s * 20);
    });
  });

  group('VideoUploadDraft with a clip', () {
    test('no edit: whole video, no trim fields', () {
      final Map<String, Object?> f = _draft().fields();
      expect(f['durationMs'], 30000);
      expect(f.containsKey('trimStartMs'), isFalse);
      expect(f.containsKey('coverMs'), isFalse);
    });

    test('trim sends the range and the clip length', () {
      final Map<String, Object?> f =
          _draft(edit: ClipEdit(start: _s * 2, end: _s * 12, coverAt: _s * 5))
              .fields();
      expect(f['trimStartMs'], 2000);
      expect(f['trimEndMs'], 12000);
      expect(f['durationMs'], 10000);
      expect(f['coverMs'], 5000);
    });

    test('a cover on the whole video sends no trim', () {
      final Map<String, Object?> f = _draft(
              edit:
                  ClipEdit(start: Duration.zero, end: _s * 30, coverAt: _s * 7))
          .fields();
      expect(f.containsKey('trimStartMs'), isFalse);
      expect(f['coverMs'], 7000);
    });

    test('a long gallery video is valid once trimmed to 60 s', () {
      expect(_draft(duration: _s * 90).validate()['video'],
          contains('Kırp ve kapak seç'));
      expect(
          _draft(
                  duration: _s * 90,
                  edit: ClipEdit(start: _s * 10, end: _s * 70))
              .validate(),
          isEmpty);
    });
  });

  group('ClipEditScreen', () {
    Future<List<ClipEditResult?>> pump(WidgetTester tester,
        {Duration duration = const Duration(seconds: 90)}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final List<ClipEditResult?> out = <ClipEditResult?>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          coverFrameProvider.overrideWithValue(
              (String path, int ms) async => '/cover_$ms.jpg'),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async => out.add(await Navigator.of(context)
                  .push<ClipEditResult>(MaterialPageRoute<ClipEditResult>(
                builder: (_) => ClipEditScreen(
                    video: PickedVideo(
                        path: '/v.mp4', sizeBytes: 1, duration: duration),
                    showPreview: false),
              ))),
              child: const Text('aç'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      return out;
    }

    testWidgets('a long video starts trimmed to the first 60 s',
        (WidgetTester tester) async {
      final List<ClipEditResult?> out = await pump(tester);
      expect(find.text('0:00 – 1:00 (60 sn)'), findsOneWidget);
      await tester.tap(find.text('Tamam'));
      await tester.pumpAndSettle();
      expect(out.single!.edit.start, Duration.zero);
      expect(out.single!.edit.end, _s * 60);
    });

    testWidgets('moving the cover makes a cover frame',
        (WidgetTester tester) async {
      final List<ClipEditResult?> out = await pump(tester, duration: _s * 20);
      final Rect slider = tester.getRect(find.byType(Slider));
      await tester.tapAt(slider.center);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tamam'));
      await tester.pumpAndSettle();
      final ClipEditResult r = out.single!;
      expect(r.edit.coverAt!.inSeconds, inInclusiveRange(8, 12));
      expect(r.posterPath, '/cover_${r.edit.coverAt!.inMilliseconds}.jpg');
    });
  });
}
