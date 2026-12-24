import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/radar_frame.dart';
import '../utils/radar_image.dart';

/// Cohesive controller for radar animation playhead, playback timer, and frame synchronization.
///
/// Hides timer management, play/pause state transitions, and smooth playhead
/// latching across background frame updates.
class RadarController extends ChangeNotifier {
  RadarController({
    Duration frameDuration = const Duration(milliseconds: 600),
  }) : _frameDuration = frameDuration;

  final Duration _frameDuration;

  List<RadarFrame> _frames = const [];
  int _currentIndex = 0;
  Timer? _timer;

  List<RadarFrame> get frames => _frames;
  int get currentIndex => _currentIndex;
  RadarFrame? get currentFrame => _frames.isEmpty ? null : _frames[_currentIndex];
  bool get isPlaying => _timer != null;

  /// False while the radar gives no images at all: nothing to control.
  bool get hasImages => _hasImages;
  bool _hasImages = true;
  set hasImages(bool value) {
    if (_hasImages == value) return;
    _hasImages = value;
    notifyListeners();
  }

  /// How far the image of a frame is; playback waits for images that load and
  /// skips the ones that are missing. Set by the map.
  RadarImageState Function(RadarFrame frame)? stateOf;

  /// True until the user plays or moves the radar: it then shows the present.
  bool get followsNow => _followsNow;
  bool _followsNow = true;

  /// True while playback waits for an image.
  bool get isWaiting => isPlaying && _isWaiting;
  bool _isWaiting = false;

  void _setWaiting(bool value) {
    if (_isWaiting == value) return;
    _isWaiting = value;
    notifyListeners();
  }

  /// Updates the active frame timeline.
  ///
  /// Shows the last frame before [now], or, once the user played or moved the
  /// radar, stays at the same time. Playback goes on.
  void updateFrames(List<RadarFrame> newFrames, {DateTime? now}) {
    if (newFrames.isEmpty) {
      pause();
      _frames = const [];
      _currentIndex = 0;
      _followsNow = true;
      notifyListeners();
      return;
    }

    final shown = currentFrame?.time;
    _frames = List.unmodifiable(newFrames);
    // A time that is over is no longer what the user wanted to see.
    if (shown == null || shown.isBefore(newFrames.first.time)) {
      _followsNow = !isPlaying;
    }
    _currentIndex = switch ((_followsNow, now, shown)) {
      (true, final now?, _) => _latestFrameIndex(_frames, now),
      (false, _, final shown?) => _findClosestFrameIndex(_frames, shown),
      _ => 0,
    };
    notifyListeners();
  }

  /// When the user last played or moved the radar.
  DateTime? _usedAt;

  /// Moves along with the time. A time the user picked stays for a while.
  void followNow(DateTime now) {
    if (!isPlaying &&
        (_usedAt == null || now.difference(_usedAt!) > _pickedTimeStays)) {
      _followsNow = true;
    }
    if (!_followsNow || _frames.isEmpty) return;
    final index = _latestFrameIndex(_frames, now);
    if (index == _currentIndex) return;
    _currentIndex = index;
    notifyListeners();
  }

  static const Duration _pickedTimeStays = Duration(minutes: 2);

  /// Starts or resumes periodic playback.
  void play() {
    if (_frames.isEmpty) return;
    _followsNow = false;
    _isWaiting = false;
    _timer?.cancel();
    _timer = Timer.periodic(_frameDuration, (_) => _advance());
    notifyListeners();
  }

  void _advance() {
    for (var step = 1; step < _frames.length; step++) {
      final index = (_currentIndex + step) % _frames.length;
      switch (stateOf?.call(_frames[index]) ?? RadarImageState.current) {
        case RadarImageState.loading:
          _setWaiting(true);
          return;
        case RadarImageState.missing:
          continue;
        case RadarImageState.current || RadarImageState.old:
          _currentIndex = index;
          _isWaiting = false;
          notifyListeners();
          return;
      }
    }
  }

  /// Pauses playback and cancels any active timer.
  void pause() {
    if (_timer == null) return;
    _usedAt = clock.now();
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  /// Toggles between playing and paused states.
  void togglePlay() {
    if (isPlaying) {
      pause();
    } else {
      play();
    }
  }

  /// Jumps the playhead to the frame closest in time to [target] and pauses.
  void seekTo(DateTime target) {
    if (_frames.isEmpty) return;

    final closestIndex = _findClosestFrameIndex(_frames, target);
    final wasPlaying = isPlaying;
    _followsNow = false;
    _usedAt = clock.now();
    _currentIndex = closestIndex;
    if (wasPlaying) {
      _timer?.cancel();
      _timer = null;
    }
    notifyListeners();
  }

  /// Moves the playhead [frames] steps and pauses, for screen readers.
  void step(int frames) {
    if (_frames.isEmpty) return;
    seekTo(_frames[(_currentIndex + frames).clamp(0, _frames.length - 1)].time);
  }

  /// The present: a later frame would show rain that is still to come.
  static int _latestFrameIndex(List<RadarFrame> frames, DateTime now) =>
      math.max(0, frames.lastIndexWhere((f) => !f.time.isAfter(now)));

  static int _findClosestFrameIndex(List<RadarFrame> frames, DateTime target) {
    var closestIndex = 0;
    var minDiff = 86400000; // 24 hours in ms

    for (var i = 0; i < frames.length; i++) {
      final diff = frames[i].time.difference(target).inMilliseconds.abs();
      if (diff < minDiff) {
        minDiff = diff;
        closestIndex = i;
      }
    }
    return closestIndex;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
