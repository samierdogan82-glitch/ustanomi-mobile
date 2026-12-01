import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'feed_models.dart';

/// Keeps at most three controllers alive (previous, current, next) so swiping is
/// instant while memory stays flat no matter how long the feed is.
class VideoPool extends ChangeNotifier {
  VideoPool(this._videos);

  List<FeedVideo> _videos;
  final Map<int, VideoPlayerController> _controllers =
      <int, VideoPlayerController>{};
  int _current = -1;
  bool _muted = false;
  bool _disposed = false;

  bool get muted => _muted;
  VideoPlayerController? controllerFor(int index) => _controllers[index];

  void updateVideos(List<FeedVideo> videos, {int? focusIndex}) {
    if (identical(videos, _videos)) return;
    _videos = videos;
    for (final VideoPlayerController c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    if (videos.isEmpty) {
      _current = -1;
      return;
    }
    final int target =
        focusIndex ?? (_current < 0 ? 0 : _current.clamp(0, videos.length - 1));
    _current = -1;
    focus(target);
  }

  /// Called when the visible page changes.
  Future<void> focus(int index) async {
    if (index == _current || index < 0 || index >= _videos.length) return;
    _current = index;
    final Set<int> keep = <int>{index - 1, index, index + 1};
    for (final int i in _controllers.keys.toList()) {
      if (!keep.contains(i)) _controllers.remove(i)?.dispose();
    }
    for (final int i in keep) {
      if (i >= 0 && i < _videos.length) _ensure(i);
    }
    for (final MapEntry<int, VideoPlayerController> e in _controllers.entries) {
      if (e.key != index) {
        e.value.pause();
        if (e.value.value.isInitialized) e.value.seekTo(Duration.zero);
      }
    }
    await _playCurrent();
  }

  Future<void> _playCurrent() async {
    final VideoPlayerController? c = _controllers[_current];
    if (c == null) return;
    if (!c.value.isInitialized) return; // _ensure() plays it once ready.
    await c.setVolume(_muted ? 0 : 1);
    await c.play();
  }

  void _ensure(int i) {
    if (_controllers.containsKey(i)) return;
    final String url = _videos[i].videoUrl;
    // Photo posts have nothing to play.
    if (url.isEmpty) return;
    final VideoPlayerOptions opts = VideoPlayerOptions(mixWithOthers: true);
    // Own uploads play from the device until the server returns a URL.
    final VideoPlayerController c = isRemoteVideo(url)
        ? VideoPlayerController.networkUrl(Uri.parse(url),
            videoPlayerOptions: opts)
        : VideoPlayerController.file(File(url), videoPlayerOptions: opts);
    _controllers[i] = c;
    c.setLooping(true);
    c.initialize().then((_) {
      if (_disposed || _controllers[i] != c) return;
      if (i == _current) _playCurrent();
      notifyListeners();
    }).catchError((Object _) {
      if (!_disposed) notifyListeners(); // UI shows retry state via hasError.
    });
  }

  void togglePlay() {
    final VideoPlayerController? c = _controllers[_current];
    if (c == null || !c.value.isInitialized) return;
    c.value.isPlaying ? c.pause() : c.play();
    notifyListeners();
  }

  void toggleMute() {
    _muted = !_muted;
    _controllers[_current]?.setVolume(_muted ? 0 : 1);
    notifyListeners();
  }

  /// Pause when the app/tab is hidden; resume when it returns.
  void setActive(bool active) {
    final VideoPlayerController? c = _controllers[_current];
    if (c == null || !c.value.isInitialized) return;
    active ? c.play() : c.pause();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final VideoPlayerController c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    super.dispose();
  }
}

bool isRemoteVideo(String url) =>
    url.startsWith('http://') || url.startsWith('https://');
