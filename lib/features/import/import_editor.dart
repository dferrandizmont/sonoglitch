import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../ambient/ambient_state.dart';
import '../../debug/debug_log.dart';
import '../../effects/style_definition.dart';
import '../../export/export_quality.dart';
import '../result/capture_result.dart';
import '../result/result_style_stills.dart';
import 'imported_photo.dart';

/// The longest side of the picture the import screen draws, in pixels.
const int importEditorPreviewSide = 1024;

/// The three controls, the style and the preview of an imported photo.
///
/// The controls mean what they mean in the viewfinder: noise is the intensity
/// of the disturbance, light the tone and contrast, motion the movement and
/// the trails. They start where an imported photo has to start: the light at
/// the brightness of the photo, noise and motion at zero.
///
/// The seed and the time of the animation are chosen once, so the preview, the
/// thumbnails and the export all draw the same frame. [freeze] is the
/// shutter: it copies the values into an immutable [CaptureResult], and
/// nothing the person changes afterwards reaches that result.
class ImportEditor extends ChangeNotifier {
  ImportEditor({
    required this.photo,
    required this.stills,
    required this.log,
    String? styleId,
    math.Random? random,
  }) : _light = photo.initialLight,
       _style = kStyles.firstWhere(
         (style) => style.id == styleId,
         orElse: () => kStyles.first,
       ) {
    final source = random ?? math.Random();
    _seed = source.nextDouble();
    // An arbitrary instant of the animation, kept for the whole import.
    _time = source.nextDouble() * 30;
    _render();
  }

  /// The photo that gets the effect.
  final ImportedPhoto photo;

  /// Draws the shaders; the screen or the test owns it.
  final StyleStills stills;

  /// Where the problems are reported.
  final DebugLog log;

  double _noise = 0;
  double _light;
  double _motion = 0;
  StyleDefinition _style;
  late final double _seed;
  late final double _time;

  ({ui.Image image, AmbientState ambient})? _completedPreview;
  bool _rendering = false;
  bool _dirty = false;
  bool _disposed = false;
  bool _renderFailed = false;

  /// Noise, 0..1: how strong the disturbance is.
  double get noise => _noise;

  /// Light, 0..1: tone and contrast.
  double get light => _light;

  /// Motion, 0..1: movement and trails.
  double get motion => _motion;

  /// The style that is drawn.
  StyleDefinition get style => _style;

  /// The seed of this import, 0..1.
  double get seed => _seed;

  /// The time of the animation of this import, in seconds.
  double get time => _time;

  /// The preview with the effect, null until the first one is drawn.
  ui.Image? get drawn => _completedPreview?.image;

  /// The values used to draw the current preview.
  AmbientState? get drawnAmbient => _completedPreview?.ambient;

  /// Whether the last attempt to draw the preview failed.
  bool get renderFailed => _renderFailed;

  /// Whether a preview is being drawn.
  bool get rendering => _rendering;

  /// Apply is available once the current controls and style have rendered.
  bool get canApply => drawn != null && !_rendering && !_renderFailed;

  /// The values as they are now. Never a measurement: the sound bands, the
  /// raw readings and the capture signature stay empty.
  AmbientState get ambient =>
      AmbientState(noise: _noise, light: _light, motion: _motion, seed: _seed);

  void setNoise(double value) => _set(noise: value);

  void setLight(double value) => _set(light: value);

  void setMotion(double value) => _set(motion: value);

  /// Sets the controls together, so the preview is drawn once for all of them.
  void setLevels({double? noise, double? light, double? motion}) =>
      _set(noise: noise, light: light, motion: motion);

  void selectStyle(StyleDefinition style) {
    if (style.id == _style.id) return;
    _style = style;
    _render();
  }

  void _set({double? noise, double? light, double? motion}) {
    double clamp(double value) => value.isFinite ? value.clamp(0.0, 1.0) : 0;
    final nextNoise = noise == null ? _noise : clamp(noise);
    final nextLight = light == null ? _light : clamp(light);
    final nextMotion = motion == null ? _motion : clamp(motion);
    if (nextNoise == _noise && nextLight == _light && nextMotion == _motion) {
      return;
    }
    _noise = nextNoise;
    _light = nextLight;
    _motion = nextMotion;
    _render();
  }

  void retryPreview() {
    if (_renderFailed) _render();
  }

  /// Fixes the controls, the style, the seed and the time, like a shutter.
  ///
  /// The result renders the export with exactly these values, whatever the
  /// controls say later. It has no measured readings and no context, and it
  /// can be drawn in every other style with the same frozen values.
  CaptureResult freeze({required ExportQuality quality}) {
    final frozen = ambient;
    final style = _style;
    final time = _time;
    final stills = this.stills;
    return CaptureResult.source(
      source: photo.source,
      quality: quality,
      render: (image, maxSide) => stills.render(
        style,
        image,
        ambient: frozen,
        time: time,
        maxSide: maxSide,
      ),
      ambient: frozen,
      time: time,
      styleId: style.id,
      imported: true,
    );
  }

  /// Draws the preview with the latest values. Only one draw runs at a time
  /// and the newest values win, so dragging a slider never queues work.
  void _render() {
    if (_disposed) return;
    _dirty = true;
    _renderFailed = false;
    if (!_rendering) unawaited(_renderLoop());
    notifyListeners();
  }

  Future<void> _renderLoop() async {
    _rendering = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        final style = _style;
        final ambient = this.ambient;
        final preview = photo.preview.clone();
        ui.Image? image;
        try {
          image = await stills.render(
            style,
            preview,
            ambient: ambient,
            time: _time,
            maxSide: importEditorPreviewSide,
          );
        } catch (_) {
          log.warning('import', 'the preview could not be drawn');
        } finally {
          preview.dispose();
        }
        if (_disposed || _dirty) {
          image?.dispose();
          continue;
        }
        final previous = _completedPreview;
        _completedPreview = image == null
            ? null
            : (image: image, ambient: ambient);
        _renderFailed = image == null;
        previous?.image.dispose();
      }
    } finally {
      _rendering = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    drawn?.dispose();
    _completedPreview = null;
    super.dispose();
  }
}
