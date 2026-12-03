import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../app_config.dart';
import '../../theme/app_theme.dart';

/// The horizontal swipe that steps through the styles.
///
/// The gesture only counts away from the edges of the screen and when the
/// movement is clearly horizontal, so a vertical flick is left to the rest of
/// the screen.
class StyleSwipeGesture {
  /// The distance that the finger has to travel.
  static const double threshold = 48;

  /// How much more horizontal than vertical the swipe has to be.
  static const double horizontalDominanceRatio = 1.5;

  Offset _start = Offset.zero;
  Offset _distance = Offset.zero;
  bool _multiTouch = false;

  /// Starts watching a swipe at [globalPosition].
  void start(Offset globalPosition) {
    _start = globalPosition;
    _distance = Offset.zero;
    _multiTouch = false;
  }

  /// Gives up the swipe: a second finger landed, so this is a pinch.
  ///
  /// It holds until the next [start], even if the fingers travel sideways
  /// together or the first one had already moved far enough to count.
  void markMultiTouch() => _multiTouch = true;

  /// Follows the finger to [globalPosition].
  ///
  /// A second finger turns the gesture into a pinch for good: the swipe is
  /// ignored even if the fingers end up travelling sideways together.
  void update(Offset globalPosition, {int pointerCount = 1}) {
    if (pointerCount > 1) _multiTouch = true;
    _distance = globalPosition - _start;
  }

  /// The step of the style that the swipe asks for.
  ///
  /// Returns 1 for the next style, -1 for the previous one and null when the
  /// swipe has to be ignored. [width] is the width of the screen, where the
  /// dead zones of the edges live.
  int? end(double width) {
    if (_multiTouch ||
        _start.dx < AppTheme.swipeEdgeDeadZone ||
        _start.dx > width - AppTheme.swipeEdgeDeadZone ||
        _distance.dx.abs() < threshold ||
        _distance.dx.abs() < _distance.dy.abs() * horizontalDominanceRatio) {
      return null;
    }
    return _distance.dx < 0 ? 1 : -1;
  }
}

/// The two finger pinch that zooms the preview.
///
/// The preview reports one scale for the whole gesture, measured from the
/// moment the current set of fingers went down. The gesture remembers the zoom
/// it started from and starts again whenever a finger is added or lifted, so
/// the picture never jumps.
class PinchZoomGesture {
  int _pointers = 0;
  double _baseZoom = 1;

  /// Forgets any previous pinch.
  void start() {
    _pointers = 0;
    _baseZoom = 1;
  }

  /// The zoom that a pinch asks for, or null while fewer than two fingers
  /// are down.
  ///
  /// [scale] is the one reported by the gesture and [currentZoom] the zoom the
  /// camera has right now. The caller keeps the result inside the range of the
  /// camera.
  double? update({
    required int pointerCount,
    required double scale,
    required double currentZoom,
  }) {
    if (pointerCount != _pointers) {
      _pointers = pointerCount;
      _baseZoom = currentZoom;
    }
    if (pointerCount < 2) return null;
    return _baseZoom * scale;
  }
}

/// Counts the taps that open the diagnostics panel in a debug build.
///
/// The switch of the settings is the same thing, so the panel keeps its state
/// between sessions.
class DebugTapGesture {
  DebugTapGesture({
    required this.onTripleTap,
    this.enabled = AppConfig.debugBuild,
  });

  /// Called when three taps land inside [window].
  final VoidCallback onTripleTap;

  /// Whether the gesture is available at all.
  final bool enabled;

  /// How long the taps count together.
  static const Duration window = Duration(milliseconds: 400);

  int _taps = 0;
  Timer? _timer;

  /// Records one tap.
  void register() {
    if (!enabled) return;
    _taps++;
    _timer?.cancel();
    _timer = Timer(window, () {
      _taps = 0;
    });
    if (_taps >= 3) {
      _taps = 0;
      onTripleTap();
    }
  }

  /// Forgets the taps and stops the timer.
  void cancel() {
    _timer?.cancel();
    _taps = 0;
  }

  /// Releases the timer.
  void dispose() => cancel();
}
