import 'dart:async';

import 'package:camera/camera.dart';
// The camera package's bundled platform interface can release an allocated
// camera ID even while CameraController would still be awaiting initialization.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraInitializedEvent, CameraPlatform;
import 'package:flutter/services.dart';

import 'camera_controls.dart';
import 'camera_device.dart';

/// Opens a still-only camera whose native handle can be released during setup.
class BurstCameraDevice implements StillCameraDevice {
  BurstCameraDevice(this.description);

  final CameraDescription description;
  final _platform = CameraPlatform.instance;
  int? _id;
  bool _closed = false;
  StreamIterator<CameraInitializedEvent>? _initialization;

  @override
  Future<void> initialize() async {
    final id = await _platform.createCamera(
      description,
      ResolutionPreset.max,
      enableAudio: false,
    );
    if (_closed) {
      await _platform.dispose(id);
      return;
    }
    _id = id;
    final events = StreamIterator(_platform.onCameraInitialized(id));
    _initialization = events;
    try {
      final ready = events.moveNext();
      await Future.wait([
        _platform.initializeCamera(id),
        ready,
      ], eagerError: true);
      if (_closed) return;
      if (!await ready) {
        throw CameraException('camera-unavailable', 'Camera setup ended');
      }
      if (!_closed) {
        await _platform.lockCaptureOrientation(
          id,
          DeviceOrientation.portraitUp,
        );
      }
    } finally {
      if (identical(_initialization, events)) {
        _initialization = null;
        await events.cancel();
      }
    }
  }

  @override
  Future<String> takePicture() async =>
      (await _platform.takePicture(_id!)).path;

  @override
  Future<ZoomRange> zoomRange() async {
    final id = _id!;
    final min = await _platform.getMinZoomLevel(id);
    final max = await _platform.getMaxZoomLevel(id);
    return ZoomRange(min, max < min ? min : max);
  }

  @override
  Future<void> setZoomLevel(double zoom) => _platform.setZoomLevel(_id!, zoom);

  @override
  Future<void> setTorch(bool on) =>
      _platform.setFlashMode(_id!, on ? FlashMode.torch : FlashMode.off);

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    final id = _id;
    _id = null;
    final events = _initialization;
    _initialization = null;
    unawaited(events?.cancel());
    if (id != null) await _platform.dispose(id);
  }
}
