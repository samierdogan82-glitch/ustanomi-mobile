import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'feed_models.dart';

/// Keeps at most three controllers alive (previous, current, next) so swiping is
/// instant while memory stays flat no matter how long the feed is.
/// What to play for [v]: its HLS stream when there is one and the platform
/// plays HLS, unless that stream already failed here; the MP4 otherwise.
String playbackUrl(FeedVideo v,
    {required bool preferHls, bool hlsFailed = false}) {
  final String? hls = v.hlsUrl;
  final bool useHls = preferHls &&
      !hlsFailed &&
      hls != null &&
      hls.isNotEmpty &&
      isRemoteVideo(hls) &&
      isRemoteVideo(v.videoUrl);
  return useHls ? hls : v.videoUrl;
}

class VideoPool extends ChangeNotifier {
  /// [preferHls] defaults to every platform but the web: there the browser
  /// plays HLS only in Safari, so the MP4 is the safe choice.
  VideoPool(this._videos, {bool? preferHls})
      : _preferHls = preferHls ?? !kIsWeb;

  List<FeedVideo> _videos;
  final bool _preferHls;

  /// Posts whose HLS stream failed to open in this session: they play the
  /// MP4 from then on instead of failing again on every swipe.
  final Set<String> _hlsFailed = <String>{};
  final Map<int, VideoPlayerController> _controllers =
      <int, VideoPlayerController>{};
  int _current = -1;
  bool _muted = false;
  bool _disposed = false;

  bool get muted => _muted;
  VideoPlayerController? controllerFor(int index) => _controllers[index];

  /// The list changed (next page appended, a new upload on top, an edit):
  /// controllers follow their video by id, so the one playing keeps playing
  /// from where it was instead of being rebuilt from zero.
  void updateVideos(List<FeedVideo> videos, {int? focusIndex}) {
    if (identical(videos, _videos)) return;
    final String? currentId = _current >= 0 && _current < _videos.length
        ? _videos[_current].id
        : null;
    final Map<String, VideoPlayerController> byId =
        <String, VideoPlayerController>{
      for (final MapEntry<int, VideoPlayerController> e in _controllers.entries)
        if (e.key < _videos.length &&
            _videos[e.key].videoUrl ==
                videos
                    .firstWhere((FeedVideo v) => v.id == _videos[e.key].id,
                        orElse: () => _videos[e.key])
                    .videoUrl)
          _videos[e.key].id: e.value,
    };
    _videos = videos;
    final Map<int, VideoPlayerController> kept = <int, VideoPlayerController>{};
    for (int i = 0; i < videos.length; i++) {
      final VideoPlayerController? c = byId.remove(videos[i].id);
      if (c != null) kept[i] = c;
    }
    for (final VideoPlayerController orphan in byId.values) {
      orphan.dispose();
    }
    for (final MapEntry<int, VideoPlayerController> e in _controllers.entries) {
      if (!kept.containsValue(e.value) && !byId.containsValue(e.value)) {
        e.value.dispose();
      }
    }
    _controllers
      ..clear()
      ..addAll(kept);
    if (videos.isEmpty) {
      _current = -1;
      return;
    }
    final int sameVideo = currentId == null
        ? -1
        : videos.indexWhere((FeedVideo v) => v.id == currentId);
    final int target = focusIndex ??
        (sameVideo >= 0 ? sameVideo : _current.clamp(0, videos.length - 1));
    if (target == sameVideo && focusIndex == null) {
      // Still on the same clip: only make sure its neighbours are warm.
      _current = target;
      final Set<int> keep = <int>{target - 1, target, target + 1};
      for (final int i in _controllers.keys.toList()) {
        if (!keep.contains(i)) _controllers.remove(i)?.dispose();
      }
      for (final int i in keep) {
        if (i >= 0 && i < _videos.length) _ensure(i);
      }
      notifyListeners();
      return;
    }
    _current = -1;
    focus(target);
  }

  /// Throws the failed controller away and loads the clip again.
  void retry(int index) {
    if (index < 0 || index >= _videos.length) return;
    _controllers.remove(index)?.dispose();
    _ensure(index);
    notifyListeners();
  }

  /// Called when the visible page changes.
  Future<void> focus(int index) async {
    if (index == _current || index < 0 || index >= _videos.length) return;
    _current = index;
    _userPaused = false;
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
    final FeedVideo video = _videos[i];
    // Photo posts have nothing to play.
    if (video.videoUrl.isEmpty) return;
    final String url = playbackUrl(video,
        preferHls: _preferHls, hlsFailed: _hlsFailed.contains(video.id));
    final bool isHls = url != video.videoUrl;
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
      if (_disposed) return;
      if (isHls && _controllers[i] == c) {
        // The adaptive stream would not open: play the MP4 instead.
        _hlsFailed.add(video.id);
        _controllers.remove(i);
        c.dispose();
        _ensure(i);
      }
      notifyListeners(); // UI shows retry state via hasError.
    });
  }

  /// True after the user paused by hand: coming back from the background
  /// must not restart a clip they stopped.
  bool _userPaused = false;

  void togglePlay() {
    final VideoPlayerController? c = _controllers[_current];
    if (c == null || !c.value.isInitialized) return;
    _userPaused = c.value.isPlaying;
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
    if (active) {
      if (!_userPaused) c.play();
    } else {
      c.pause();
    }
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
