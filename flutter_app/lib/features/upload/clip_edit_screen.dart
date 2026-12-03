import 'dart:io' show File;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/theme.dart';
import '../feed/poster_image.dart';
import 'upload_repository.dart';
import 'upload_screen.dart' show PickedVideo, coverFrameProvider;

/// What the clip editor hands back: the range / cover and, when it could be
/// made on the device, the cover image.
class ClipEditResult {
  const ClipEditResult(this.edit, {this.posterPath});
  final ClipEdit edit;
  final String? posterPath;
}

/// "0:07" / "1:02".
String formatClipTime(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Keeps a trim range valid: at least [kMinClipDuration], at most
/// [kMaxVideoDuration], inside [0, full]. The thumb the user moved
/// ([movedStart]) wins; the other one follows.
({Duration start, Duration end}) clampClipRange(
    Duration start, Duration end, Duration full,
    {required bool movedStart}) {
  Duration s = start < Duration.zero ? Duration.zero : start;
  Duration e = end > full ? full : end;
  if (movedStart) {
    if (e - s < kMinClipDuration) s = e - kMinClipDuration;
    if (e - s > kMaxVideoDuration) e = s + kMaxVideoDuration;
  } else {
    if (e - s < kMinClipDuration) e = s + kMinClipDuration;
    if (e - s > kMaxVideoDuration) s = e - kMaxVideoDuration;
  }
  if (s < Duration.zero) s = Duration.zero;
  if (e > full) e = full;
  return (start: s, end: e);
}

/// Trim (range slider) and cover frame (slider inside the range), with a
/// looping preview of the chosen part.
class ClipEditScreen extends ConsumerStatefulWidget {
  const ClipEditScreen(
      {super.key, required this.video, this.initial, this.showPreview = true});

  final PickedVideo video;
  final ClipEdit? initial;

  /// Off in widget tests (no native video player there).
  final bool showPreview;

  @override
  ConsumerState<ClipEditScreen> createState() => _ClipEditScreenState();
}

class _ClipEditScreenState extends ConsumerState<ClipEditScreen> {
  late final Duration _full = widget.video.duration;
  late Duration _start = widget.initial?.start ?? Duration.zero;
  late Duration _end = widget.initial?.end ??
      (_full > kMaxVideoDuration ? kMaxVideoDuration : _full);
  late Duration _cover = widget.initial?.coverAt ?? _start;
  String? _coverPath;
  bool _makingCover = false;
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.showPreview) _openPreview();
  }

  Future<void> _openPreview() async {
    final VideoPlayerController c =
        VideoPlayerController.file(File(widget.video.path));
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.seekTo(_start);
      await c.play();
      c.addListener(_loop);
      if (mounted) {
        setState(() => _c = c);
      } else {
        await c.dispose();
      }
    } on Object {
      await c.dispose();
    }
  }

  /// Plays only the chosen part, over and over.
  void _loop() {
    final VideoPlayerController? c = _c;
    if (c != null && c.value.isPlaying && c.value.position >= _end) {
      c.seekTo(_start);
    }
  }

  @override
  void dispose() {
    _c?.removeListener(_loop);
    _c?.dispose();
    super.dispose();
  }

  void _onRange(RangeValues v) {
    final bool movedStart = Duration(milliseconds: v.start.round()) != _start;
    final ({Duration start, Duration end}) r = clampClipRange(
        Duration(milliseconds: v.start.round()),
        Duration(milliseconds: v.end.round()),
        _full,
        movedStart: movedStart);
    setState(() {
      _start = r.start;
      _end = r.end;
      if (_cover < _start) _cover = _start;
      if (_cover > _end) _cover = _end;
    });
    _c?.seekTo(movedStart ? _start : _end - const Duration(milliseconds: 300));
  }

  Future<void> _onCoverEnd(double ms) async {
    final Duration at = Duration(milliseconds: ms.round());
    setState(() {
      _cover = at;
      _makingCover = true;
    });
    await _c?.pause();
    await _c?.seekTo(at);
    final String? path = await ref.read(coverFrameProvider)(
        widget.video.path, at.inMilliseconds);
    if (!mounted) return;
    setState(() {
      _coverPath = path ?? _coverPath;
      _makingCover = false;
    });
  }

  void _done() => Navigator.of(context).pop(ClipEditResult(
        ClipEdit(start: _start, end: _end, coverAt: _cover),
        posterPath: _coverPath,
      ));

  @override
  Widget build(BuildContext context) =>
      DarkSurface(child: Builder(builder: _dark));

  Widget _dark(BuildContext context) {
    final VideoPlayerController? c = _c;
    final double fullMs = _full.inMilliseconds.toDouble();
    return Scaffold(
      backgroundColor: UstanomiTokens.bgPrimary,
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        title: const Text('Kırp ve kapak seç'),
        actions: <Widget>[
          TextButton(onPressed: _done, child: const Text('Tamam')),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: <Widget>[
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 180,
                  height: 320,
                  color: Colors.black,
                  child: c != null && c.value.isInitialized
                      ? FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                              width: c.value.size.width,
                              height: c.value.size.height,
                              child: VideoPlayer(c)),
                        )
                      : PosterImage(
                          url: _coverPath ?? widget.video.posterPath,
                          fallback: const Icon(Icons.movie_outlined,
                              size: 48, color: Colors.white38)),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(children: <Widget>[
              const Text('Kırp',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const Spacer(),
              Text(
                '${formatClipTime(_start)} – ${formatClipTime(_end)} '
                '(${(_end - _start).inSeconds} sn)',
                style: const TextStyle(color: UstanomiTokens.textMuted),
              ),
            ]),
            RangeSlider(
              values: RangeValues(_start.inMilliseconds.toDouble(),
                  _end.inMilliseconds.toDouble()),
              max: fullMs,
              activeColor: UstanomiTokens.accentAmber,
              semanticFormatterCallback: (double v) =>
                  formatClipTime(Duration(milliseconds: v.round())),
              onChanged: _onRange,
            ),
            Text(
              'En az ${kMinClipDuration.inSeconds} sn, en fazla '
              '${kMaxVideoDuration.inSeconds} sn.',
              style: const TextStyle(
                  color: UstanomiTokens.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 24),
            Row(children: <Widget>[
              const Text('Kapak',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const Spacer(),
              Text(formatClipTime(_cover),
                  style: const TextStyle(color: UstanomiTokens.textMuted)),
            ]),
            Slider(
              value: _cover.inMilliseconds
                  .clamp(_start.inMilliseconds, _end.inMilliseconds)
                  .toDouble(),
              min: _start.inMilliseconds.toDouble(),
              max: _end.inMilliseconds.toDouble(),
              activeColor: UstanomiTokens.accentCoral,
              semanticFormatterCallback: (double v) =>
                  'Kapak karesi ${formatClipTime(Duration(milliseconds: v.round()))}',
              onChanged: (double v) {
                final Duration at = Duration(milliseconds: v.round());
                setState(() => _cover = at);
                _c?.pause();
                _c?.seekTo(at);
              },
              onChangeEnd: _onCoverEnd,
            ),
            Row(children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 54,
                  height: 96,
                  child: _makingCover
                      ? const Center(
                          child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2)))
                      : PosterImage(
                          url: _coverPath ?? widget.video.posterPath,
                          fallback: const ColoredBox(color: Colors.black)),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                    'Akışta ve profilinde videodan önce bu kare görünür.',
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
