import 'package:flutter/foundation.dart';

/// The zoom factors that a camera accepts.
@immutable
class ZoomRange {
  /// Creates the range, with [min] and [max] as zoom factors (1 is no zoom).
  const ZoomRange(this.min, this.max);

  /// A camera that cannot zoom.
  static const ZoomRange none = ZoomRange(1, 1);

  /// The widest view.
  final double min;

  /// The tightest view.
  final double max;

  /// Keeps [zoom] inside the range.
  double clamp(double zoom) {
    if (zoom.isNaN) return min;
    return zoom.clamp(min, max);
  }

  @override
  bool operator ==(Object other) =>
      other is ZoomRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);
}

/// What the user can change on the camera that is open: torch and zoom.
@immutable
class CameraControls {
  /// Creates the controls.
  const CameraControls({
    this.torchAvailable = false,
    this.torchOn = false,
    this.range = ZoomRange.none,
    this.zoom = 1,
  });

  /// No torch and no zoom, which is what a closed camera offers.
  static const CameraControls none = CameraControls();

  /// The smallest span of the zoom range that is worth a control.
  static const double minUsefulSpan = 0.25;

  /// The zoom the quick switch jumps to from the widest view.
  static const double quickZoom = 2;

  /// Whether the open camera has a torch the app can drive.
  final bool torchAvailable;

  /// Whether the torch is lit.
  final bool torchOn;

  /// The zoom factors of the open camera.
  final ZoomRange range;

  /// The zoom the picture is taken with.
  final double zoom;

  /// Whether zooming does anything on the open camera.
  bool get zoomAvailable => range.max - range.min >= minUsefulSpan;

  /// The zoom that a tap on the zoom control asks for.
  ///
  /// It is the alternative to the pinch, which not everybody can do: from
  /// the widest view it goes to [quickZoom] (or to the tightest view when the
  /// camera cannot reach it) and from any zoomed view it goes back to 1×.
  double get nextQuickZoom {
    final target = range.clamp(quickZoom);
    return target - zoom > 0.1 ? target : range.clamp(1);
  }

  /// Copies the controls with some values changed.
  CameraControls copyWith({
    bool? torchAvailable,
    bool? torchOn,
    ZoomRange? range,
    double? zoom,
  }) => CameraControls(
    torchAvailable: torchAvailable ?? this.torchAvailable,
    torchOn: torchOn ?? this.torchOn,
    range: range ?? this.range,
    zoom: zoom ?? this.zoom,
  );

  @override
  bool operator ==(Object other) =>
      other is CameraControls &&
      other.torchAvailable == torchAvailable &&
      other.torchOn == torchOn &&
      other.range == range &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(torchAvailable, torchOn, range, zoom);
}
