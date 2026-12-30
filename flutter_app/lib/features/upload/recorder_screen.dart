import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'upload_repository.dart' show kMaxVideoDuration;
import 'upload_screen.dart' show PickedVideo, videoPickerProvider;

/// What the recorder needs from a camera: the camera plugin in the app, a
/// fake in widget tests (there is no camera there).
abstract interface class RecorderCamera {
  /// Opens the front or back lens; throws [RecorderAccessDenied] when the
  /// user refused the camera or microphone, [RecorderUnavailable] otherwise.
  Future<void> open({required bool front});

  /// Both lenses exist (the flip button is hidden otherwise).
  bool get canFlip;
  Future<void> setTorch(bool on);
  Future<void> start();

  /// Stops and returns the recorded file.
  Future<({String path, int sizeBytes})> stop();
  Widget preview();
  Future<void> close();
}

class RecorderAccessDenied implements Exception {}

class RecorderUnavailable implements Exception {}

/// Builds the camera the recorder screen uses. Overridable in tests.
final Provider<RecorderCamera Function()> recorderCameraProvider =
    Provider<RecorderCamera Function()>((Ref ref) => PluginRecorderCamera.new);

/// [RecorderCamera] over package:camera.
class PluginRecorderCamera implements RecorderCamera {
  CameraController? _c;
  List<CameraDescription> _all = const <CameraDescription>[];

  @override
  bool get canFlip =>
      _all.any((CameraDescription d) =>
          d.lensDirection == CameraLensDirection.front) &&
      _all.any(
          (CameraDescription d) => d.lensDirection == CameraLensDirection.back);

  @override
  Future<void> open({required bool front}) async {
    try {
      if (_all.isEmpty) _all = await availableCameras();
      if (_all.isEmpty) throw RecorderUnavailable();
      final CameraLensDirection want =
          front ? CameraLensDirection.front : CameraLensDirection.back;
      final CameraDescription d = _all.firstWhere(
          (CameraDescription d) => d.lensDirection == want,
          orElse: () => _all.first);
      await _c?.dispose();
      final CameraController c =
          CameraController(d, ResolutionPreset.high, enableAudio: true);
      _c = c;
      await c.initialize();
      await c.prepareForVideoRecording();
    } on CameraException catch (e) {
      // CameraAccessDenied, CameraAccessDeniedWithoutPrompt,
      // CameraAccessRestricted, AudioAccessDenied, ...
      if (e.code.contains('AccessDenied') || e.code.contains('Restricted')) {
        throw RecorderAccessDenied();
      }
      throw RecorderUnavailable();
    }
  }

  @override
  Future<void> setTorch(bool on) async {
    try {
      await _c?.setFlashMode(on ? FlashMode.torch : FlashMode.off);
    } on CameraException {
      // Front lenses usually have no torch; the button just does nothing.
    }
  }

  @override
  Future<void> start() async => _c?.startVideoRecording();

  @override
  Future<({String path, int sizeBytes})> stop() async {
    final XFile f = await _c!.stopVideoRecording();
    return (path: f.path, sizeBytes: await f.length());
  }

  @override
  Widget preview() {
    final CameraController? c = _c;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return CameraPreview(c);
  }

  @override
  Future<void> close() async {
    await _c?.dispose();
    _c = null;
  }
}

/// Countdown choices of the timer button, cycled in this order.
const List<int> kRecorderCountdowns = <int>[0, 3, 10];

enum _Phase { opening, ready, countdown, recording, stopping, failed }

/// Full-screen in-app recorder; pops with a [PickedVideo] (recorded or
/// picked from the gallery) or null when closed.
class RecorderScreen extends ConsumerStatefulWidget {
  const RecorderScreen({super.key, this.maxDuration = kMaxVideoDuration});
  final Duration maxDuration;

  @override
  ConsumerState<RecorderScreen> createState() => _RecorderScreenState();
}

class _RecorderScreenState extends ConsumerState<RecorderScreen>
    with WidgetsBindingObserver {
  late final RecorderCamera _cam = ref.read(recorderCameraProvider)();
  _Phase _phase = _Phase.opening;
  String? _error;
  bool _front = false;
  bool _torch = false;
  int _countdownChoice = 0;
  int _countdownLeft = 0;
  Duration _elapsed = Duration.zero;
  Timer? _tick;

  /// The app went to the background and the camera was released; it is
  /// reopened when the app comes back.
  bool _suspended = false;

  static const Duration _step = Duration(milliseconds: 100);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _cam.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_suspended || !mounted) return;
        _suspended = false;
        _open();
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _background();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  /// iOS and Android stop the camera of a backgrounded app: save what is being
  /// recorded, otherwise release the camera and reopen it on return.
  void _background() {
    switch (_phase) {
      case _Phase.recording:
        _stop();
      case _Phase.ready || _Phase.countdown:
        _tick?.cancel();
        _suspended = true;
        setState(() => _phase = _Phase.opening);
        _cam.close();
      case _Phase.opening:
        _suspended = true;
      case _Phase.stopping || _Phase.failed:
        break;
    }
  }

  /// Back button / swipe while recording: ask before throwing the clip away.
  Future<void> _confirmDiscard() async {
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('Kayıt silinsin mi?'),
        content: const Text('Çıkarsan şu ana kadar çekilen video kaybolur.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const Text('Devam et')),
          TextButton(
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Sil ve çık')),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _tick?.cancel();
    try {
      await _cam.stop();
    } on Object {
      // Nothing to keep anyway.
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _open() async {
    setState(() => _phase = _Phase.opening);
    try {
      await _cam.open(front: _front);
      if (_torch) await _cam.setTorch(true);
      if (mounted) setState(() => _phase = _Phase.ready);
    } on RecorderAccessDenied {
      _fail('Kamera veya mikrofon izni verilmedi. '
          'Ayarlar’dan izin verebilir ya da galeriden seçebilirsiniz.');
    } on Object {
      _fail('Kamera açılamadı. Galeriden video seçebilirsiniz.');
    }
  }

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _phase = _Phase.failed;
        _error = message;
      });
    }
  }

  Future<void> _flip() async {
    if (_phase != _Phase.ready) return;
    _front = !_front;
    _torch = false;
    await _open();
  }

  Future<void> _toggleTorch() async {
    if (_phase != _Phase.ready && _phase != _Phase.recording) return;
    setState(() => _torch = !_torch);
    await _cam.setTorch(_torch);
  }

  void _cycleCountdown() {
    if (_phase != _Phase.ready) return;
    setState(() =>
        _countdownChoice = (_countdownChoice + 1) % kRecorderCountdowns.length);
  }

  void _onRecordTap() {
    switch (_phase) {
      case _Phase.ready:
        final int n = kRecorderCountdowns[_countdownChoice];
        if (n == 0) {
          _start();
        } else {
          _startCountdown(n);
        }
      case _Phase.countdown:
        // Tapping during the countdown cancels it.
        _tick?.cancel();
        setState(() => _phase = _Phase.ready);
      case _Phase.recording:
        _stop();
      case _Phase.opening || _Phase.stopping || _Phase.failed:
        break;
    }
  }

  void _startCountdown(int seconds) {
    setState(() {
      _phase = _Phase.countdown;
      _countdownLeft = seconds;
    });
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return t.cancel();
      if (_countdownLeft <= 1) {
        t.cancel();
        _start();
      } else {
        setState(() => _countdownLeft--);
      }
    });
  }

  Future<void> _start() async {
    try {
      await _cam.start();
    } on Object {
      _fail('Kayıt başlatılamadı.');
      return;
    }
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    setState(() {
      _phase = _Phase.recording;
      _elapsed = Duration.zero;
    });
    _tick?.cancel();
    _tick = Timer.periodic(_step, (Timer t) {
      if (!mounted) return t.cancel();
      setState(() => _elapsed += _step);
      // The limit stops the recording by itself.
      if (_elapsed >= widget.maxDuration) _stop();
    });
  }

  Future<void> _stop() async {
    if (_phase != _Phase.recording) return;
    _tick?.cancel();
    setState(() => _phase = _Phase.stopping);
    try {
      final ({String path, int sizeBytes}) f = await _cam.stop();
      if (!mounted) return;
      Navigator.of(context).pop(PickedVideo(
          path: f.path, sizeBytes: f.sizeBytes, duration: _elapsed));
    } on Object {
      _fail('Kayıt kaydedilemedi, tekrar deneyin.');
    }
  }

  Future<void> _gallery() async {
    if (_phase == _Phase.recording || _phase == _Phase.countdown) return;
    final PickedVideo? v =
        await ref.read(videoPickerProvider)(ImageSource.gallery);
    if (v != null && mounted) Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _phase != _Phase.recording,
        onPopInvokedWithResult: (bool didPop, Object? _) {
          if (!didPop) _confirmDiscard();
        },
        child: DarkSurface(child: Builder(builder: _dark)),
      );

  Widget _dark(BuildContext context) {
    final bool busy = _phase == _Phase.recording || _phase == _Phase.countdown;
    final int countdown = kRecorderCountdowns[_countdownChoice];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: <Widget>[
          if (_phase != _Phase.failed && _phase != _Phase.opening)
            Center(child: _cam.preview()),
          if (_phase == _Phase.opening)
            const Center(child: CircularProgressIndicator()),
          if (_phase == _Phase.failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child:
                    Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  const Icon(Icons.videocam_off_outlined,
                      size: 48, color: Colors.white54),
                  const SizedBox(height: 12),
                  Text(_error ?? '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _gallery,
                    icon: const Icon(Icons.video_library_outlined),
                    label: const Text('Galeriden seç'),
                    style:
                        OutlinedButton.styleFrom(foregroundColor: Colors.white),
                  ),
                ]),
              ),
            ),
          if (_phase == _Phase.countdown)
            Center(
              child: Text('$_countdownLeft',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 120,
                      fontWeight: FontWeight.w900,
                      shadows: <Shadow>[Shadow(blurRadius: 12)])),
            ),
          // Top bar: close and, while recording, the elapsed time.
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Row(children: <Widget>[
                IconButton(
                  tooltip: 'Kapat',
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
                const Spacer(),
                if (_phase == _Phase.recording)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: UstanomiTokens.accentCoral,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_clock(_elapsed),
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
                const Spacer(),
                const SizedBox(width: 48),
              ]),
            ),
          ),
          // Right rail: flip, torch, countdown.
          if (_phase != _Phase.failed)
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 56, right: 4),
                  child:
                      Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                    if (_cam.canFlip || _phase == _Phase.opening)
                      _RailIcon(
                        icon: Icons.cameraswitch_outlined,
                        label: 'Çevir',
                        onTap: busy ? null : _flip,
                      ),
                    _RailIcon(
                      icon: _torch ? Icons.flash_on : Icons.flash_off,
                      label: 'Işık',
                      onTap: _toggleTorch,
                    ),
                    _RailIcon(
                      icon: Icons.timer_outlined,
                      label: countdown == 0 ? 'Süre' : '$countdown sn',
                      onTap: busy ? null : _cycleCountdown,
                    ),
                  ]),
                ),
              ),
            ),
          // Bottom: gallery and the record button with its progress ring.
          if (_phase != _Phase.failed)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Row(children: <Widget>[
                    Expanded(
                      child: Center(
                        child: busy
                            ? const SizedBox.shrink()
                            : _RailIcon(
                                icon: Icons.video_library_outlined,
                                label: 'Yükle',
                                onTap: _gallery),
                      ),
                    ),
                    _RecordButton(
                      recording: _phase == _Phase.recording,
                      progress: _elapsed.inMilliseconds /
                          widget.maxDuration.inMilliseconds,
                      onTap:
                          _phase == _Phase.opening || _phase == _Phase.stopping
                              ? null
                              : _onRecordTap,
                    ),
                    const Expanded(child: SizedBox.shrink()),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _RailIcon extends StatelessWidget {
  const _RailIcon({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color c = onTap == null ? Colors.white38 : Colors.white;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Icon(icon,
                color: c,
                size: 30,
                shadows: const <Shadow>[Shadow(blurRadius: 8)]),
            Text(label,
                style: TextStyle(
                    color: c, fontSize: 11, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton(
      {required this.recording, required this.progress, this.onTap});
  final bool recording;
  final double progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: recording ? 'Kaydı durdur' : 'Kaydet',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 84,
          height: 84,
          child: Stack(alignment: Alignment.center, children: <Widget>[
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: recording ? progress.clamp(0, 1) : 0,
                strokeWidth: 5,
                color: UstanomiTokens.accentCoral,
                backgroundColor: Colors.white54,
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: recording ? 30 : 62,
              height: recording ? 30 : 62,
              decoration: BoxDecoration(
                color: UstanomiTokens.accentCoral,
                borderRadius: BorderRadius.circular(recording ? 6 : 31),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
