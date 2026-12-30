import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/upload/recorder_screen.dart';
import 'package:ustanomi_flutter/features/upload/upload_screen.dart';

class _FakeCamera implements RecorderCamera {
  _FakeCamera({this.deny = false, this.flip = true});
  final bool deny;
  final bool flip;
  final List<String> calls = <String>[];

  @override
  bool get canFlip => flip;

  @override
  Future<void> open({required bool front}) async {
    calls.add('open:${front ? 'front' : 'back'}');
    if (deny) throw RecorderAccessDenied();
  }

  @override
  Future<void> setTorch(bool on) async => calls.add('torch:$on');

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<({String path, int sizeBytes})> stop() async {
    calls.add('stop');
    return (path: '/tmp/rec.mp4', sizeBytes: 1234);
  }

  @override
  Widget preview() => const ColoredBox(color: Color(0xFF222222));

  @override
  Future<void> close() async => calls.add('close');
}

/// Opens the recorder from a button and keeps what it pops with.
Future<List<PickedVideo?>> _pump(WidgetTester tester, _FakeCamera cam,
    {Duration max = const Duration(seconds: 60), PickedVideo? gallery}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final List<PickedVideo?> results = <PickedVideo?>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      recorderCameraProvider.overrideWithValue(() => cam),
      videoPickerProvider.overrideWithValue((ImageSource s) async => gallery),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (BuildContext context) => TextButton(
          onPressed: () async => results.add(await Navigator.of(context)
              .push<PickedVideo>(MaterialPageRoute<PickedVideo>(
                  builder: (_) => RecorderScreen(maxDuration: max)))),
          child: const Text('aç'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('aç'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  testWidgets('record, stop, pop with the file and its length',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out = await _pump(tester, cam);
    expect(cam.calls, <String>['open:back']);
    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:02'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Kaydı durdur'));
    await tester.pumpAndSettle();
    expect(cam.calls, containsAllInOrder(<String>['start', 'stop', 'close']));
    expect(out.single!.path, '/tmp/rec.mp4');
    expect(out.single!.sizeBytes, 1234);
    expect(out.single!.duration, const Duration(seconds: 2));
  });

  testWidgets('the time limit stops the recording by itself',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out =
        await _pump(tester, cam, max: const Duration(seconds: 3));
    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(cam.calls, contains('stop'));
    expect(out.single!.duration, const Duration(seconds: 3));
  });

  testWidgets('countdown 3 s, then recording; tap during it cancels',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    await _pump(tester, cam);
    await tester.tap(find.bySemanticsLabel('Süre'));
    await tester.pump();
    expect(find.bySemanticsLabel('3 sn'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Kaydet')); // cancel
    await tester.pump(const Duration(seconds: 5));
    expect(cam.calls, isNot(contains('start')));

    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(cam.calls, contains('start'));
    await tester.tap(find.bySemanticsLabel('Kaydı durdur'));
    await tester.pumpAndSettle();
  });

  testWidgets('flip reopens the other lens; torch toggles',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    await _pump(tester, cam);
    await tester.tap(find.bySemanticsLabel('Çevir'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Işık'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Işık'));
    await tester.pump();
    expect(cam.calls,
        <String>['open:back', 'open:front', 'torch:true', 'torch:false']);
  });

  testWidgets('one lens only: no flip button', (WidgetTester tester) async {
    await _pump(tester, _FakeCamera(flip: false));
    expect(find.bySemanticsLabel('Çevir'), findsNothing);
  });

  testWidgets('permission denied: message and gallery fallback',
      (WidgetTester tester) async {
    const PickedVideo g = PickedVideo(path: '/g.mp4', sizeBytes: 9);
    final List<PickedVideo?> out =
        await _pump(tester, _FakeCamera(deny: true), gallery: g);
    expect(find.textContaining('izni verilmedi'), findsOneWidget);
    await tester.tap(find.text('Galeriden seç'));
    await tester.pumpAndSettle();
    expect(out.single!.path, '/g.mp4');
  });

  testWidgets('background releases the camera; coming back reopens it',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    await _pump(tester, cam);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(cam.calls, <String>['open:back', 'close']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(cam.calls, <String>['open:back', 'close', 'open:back']);
    expect(find.bySemanticsLabel('Kaydet'), findsOneWidget);
  });

  testWidgets('background while recording saves the clip',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out = await _pump(tester, cam);
    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump(const Duration(seconds: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(); // let the stop finish (frames are off while paused)
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(cam.calls, containsAllInOrder(<String>['start', 'stop', 'close']));
    expect(out.single!.path, '/tmp/rec.mp4');
  });

  testWidgets('back while recording asks first; "Devam et" keeps recording',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out = await _pump(tester, cam);
    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Kayıt silinsin mi?'), findsOneWidget);
    await tester.tap(find.text('Devam et'));
    await tester.pumpAndSettle();
    expect(out, isEmpty);
    expect(cam.calls, isNot(contains('stop')));
    expect(find.bySemanticsLabel('Kaydı durdur'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Kaydı durdur'));
    await tester.pumpAndSettle();
  });

  testWidgets('back while recording: "Sil ve çık" discards and pops null',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out = await _pump(tester, cam);
    await tester.tap(find.bySemanticsLabel('Kaydet'));
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil ve çık'));
    await tester.pumpAndSettle();
    expect(out.single, isNull);
    expect(cam.calls, containsAllInOrder(<String>['start', 'stop', 'close']));
  });

  testWidgets('back when not recording just closes',
      (WidgetTester tester) async {
    final List<PickedVideo?> out = await _pump(tester, _FakeCamera());
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Kayıt silinsin mi?'), findsNothing);
    expect(out.single, isNull);
  });

  testWidgets('close pops null and releases the camera',
      (WidgetTester tester) async {
    final _FakeCamera cam = _FakeCamera();
    final List<PickedVideo?> out = await _pump(tester, cam);
    await tester.tap(find.byTooltip('Kapat'));
    await tester.pumpAndSettle();
    expect(out.single, isNull);
    expect(cam.calls.last, 'close');
  });
}
