import 'dart:ui' as ui;

import '../../ambient/ambient_state.dart';
import '../../camera/still_source.dart';
import '../../export/export_layout.dart';
import '../../export/export_quality.dart';
import '../../export/photo_export.dart';

/// What a capture leaves behind: the picture with the effect applied and the
/// ambient values of the moment.
///
/// The picture belongs to the screen that shows it, which has to dispose it.
class CaptureResult {
  const CaptureResult({
    required ui.Image rendered,
    required this.ambient,
    required this.styleId,
    this.context,
  }) : _rendered = rendered, // ignore: prefer_initializing_formals
       imported = false,
       source = null,
       render = null,
       time = 0,
       quality = ExportQuality.high;

  const CaptureResult.source({
    required this.source,
    required this.render,
    required this.quality,
    required this.ambient,
    required this.styleId,
    this.time = 0,
    this.context,
    this.imported = false,
  }) : _rendered = null;

  final ExportContext? context;

  /// Whether the picture comes from the gallery instead of the camera.
  ///
  /// An imported photo has no measured readings and no context: its three
  /// values were set by hand, so nothing of the place is printed or shown.
  final bool imported;
  final StillSource? source;
  final StillRender? render;
  final ExportQuality quality;

  /// The time of the animation at the shutter, in seconds.
  ///
  /// It is frozen with [ambient], so the same capture drawn with another
  /// style shows the same frame of the animation.
  final double time;

  /// Legacy pre-rendered input; camera originals are decoded on demand.
  final ui.Image? _rendered;
  ui.Image get rendered => _rendered!;

  /// The mean of the ambient state of the last seconds before the shot.
  final AmbientState ambient;

  /// The style that was used.
  final String styleId;
}
