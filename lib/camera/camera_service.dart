import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ambient/clock.dart';
import '../ambient/light_service.dart';
import '../ambient/motion_service.dart';
import '../ambient/signature/signature_signals.dart';
import '../debug/capture_timings.dart';
import '../debug/debug_log.dart';
import 'burst_cache.dart';
import 'burst_camera_device.dart';
import 'camera_controls.dart';
import 'camera_device.dart';
import 'camera_metrics.dart';
import 'exif.dart';
import 'frame_converter.dart';
import 'frame_worker.dart';
import 'raw_frame.dart';
import 'oriented_still.dart';
import 'still_source.dart';

/// The picture of a capture and how long each step took.
class StillCapture {
  const StillCapture({
    required ui.Image image,
    required this.timings,
    this.decodedMirrored = false,
    this.transform,
  }) : _image = image, // ignore: prefer_initializing_formals
       source = null;

  const StillCapture.encoded({
    required this.source,
    required this.timings,
    this.decodedMirrored = false,
    this.transform,
  }) : _image = null;

  final ui.Image? _image;
  final StillSource? source;
  final bool decodedMirrored;
  final StillTransform? transform;

  /// The picture, already upright.
  ui.Image get image => _image!;

  /// How long the capture and the decoding took.
  final CaptureTimings timings;
}

/// Owns the camera: the live stream, the measurements and the still capture.
///
/// The live path converts every frame into a small upright RGBA image and
/// publishes it through [frame]. The effect renderer reads that image, so the
/// preview always shows the real picture and never a screenshot of the
/// widget.
///
/// The operations that change the camera run one after the other, and every
/// one of them looks at the state of the service again after it waits: a
/// camera that was opened while the service was closed is released instead
/// of being left open for nothing.
class CameraService {
  /// Creates the service.
  CameraService({
    required this.light,
    required this.log,
    this.converter = const FrameConverter(),
    this.clock = stopwatchClock,
    this.preserveSourceOrientation = false,
    CameraDeviceFactory? deviceFactory,
    CameraLister? lister,
    Future<ui.Image> Function(FrameConversion)? imageFactory,
    FrameWorkerFactory? workerFactory,
  }) : _deviceFactory = deviceFactory ?? pluginCameraDevice,
       _burstDeviceFactory = deviceFactory == null
           ? BurstCameraDevice.new
           : ((description) =>
                 deviceFactory(description, ResolutionPreset.max)),
       _lister = lister ?? availableCameras,
       _imageFactory = imageFactory ?? _toUiImage,
       _workerFactory = workerFactory ?? inlineFrameWorker;

  /// Where the brightness of the scene is measured.
  final LightService light;

  /// Connected by the viewfinder to the same motion service as the HUD.
  MotionService? motion;

  /// Connected by the viewfinder to the contextual lanes of the ambient.
  ///
  /// The colourfulness of every converted frame is forwarded here. The pixels
  /// are not retained: only the numbers of the frame are read.
  SignatureSignals? signals;

  /// Where the problems are reported.
  final DebugLog log;

  /// The converter of the raw frames.
  final FrameConverter converter;

  /// The clock used to measure the conversion time.
  final Clock clock;

  /// The screenshot photo already has its final orientation, in both paths.
  /// Hardware cameras keep their existing sensor and gravity transforms.
  final bool preserveSourceOrientation;

  /// Builds the camera that the service drives.
  final CameraDeviceFactory _deviceFactory;
  final StillCameraDevice Function(CameraDescription) _burstDeviceFactory;

  /// The cameras of the device.
  final CameraLister _lister;

  /// Creates the live image; injectable to control asynchronous completion.
  final Future<ui.Image> Function(FrameConversion) _imageFactory;

  /// Builds the worker that converts the frames of the running stream.
  final FrameWorkerFactory _workerFactory;

  /// Longest side of the still picture, in pixels.
  static const int stillMaxSide = 4096;

  /// The latest converted frame. The previous one is disposed when a new one
  /// arrives.
  final ValueNotifier<ui.Image?> frame = ValueNotifier<ui.Image?>(null);

  /// Live measurements: frames per second, conversion time and resolution.
  final CameraMetrics metrics = CameraMetrics();

  /// The requested torch and zoom, with the last known camera capabilities.
  ///
  /// The requested zoom is what the saved photo is framed with: it is frozen at
  /// the shutter and applied to the camera that takes the still. The torch
  /// goes out whenever the camera is paused, flipped, closed or has taken
  /// the picture.
  final ValueNotifier<CameraControls> controls = ValueNotifier<CameraControls>(
    CameraControls.none,
  );

  /// How long the exposure gets to settle after the torch is lit or the zoom
  /// is changed on a camera that was just opened, before the picture.
  static const Duration framingSettle = Duration(milliseconds: 250);

  /// How long the shutter waits for the device to supply a picture.
  static const takePictureTimeout = Duration(seconds: 20);
  static const burstTimeout = Duration(seconds: 30);
  static const burstLength = 4;
  static const _captureTimeoutCode = 'capture-timeout';

  /// The failures that the open camera reports by itself.
  ///
  /// Only the camera that is in use is listened to, so a lens that is going
  /// away cannot report in the name of the new one.
  Stream<String> get failures => _failures.stream;
  final _failures = StreamController<String>.broadcast(sync: true);
  StreamSubscription<String>? _deviceErrors;

  /// Each successful opening, including those done internally during recovery.
  Stream<void> get liveOpened => _liveOpened.stream;
  final _liveOpened = StreamController<void>.broadcast(sync: true);

  /// Whether the current live camera reported a failure since it was opened.
  bool get hasLiveFailure => _hasLiveFailure;
  bool _hasLiveFailure = false;

  /// Whether a timed-out shutter is still waiting for a usable preview.
  bool get isRecoveringCapture => _recoveringCapture;
  bool _recoveringCapture = false;

  /// Reports a failure of the open camera, as if the device had raised it.
  @visibleForTesting
  void reportFailure(String message) {
    _hasLiveFailure = true;
    if (!_failures.isClosed) _failures.add(message);
  }

  CameraDevice? _device;
  CameraDescription? _description;
  bool _converting = false;
  bool _paused = false;
  bool? _previewPaused = false;
  bool _previewUnsupported = false;
  bool _disposed = false;
  bool _controlsConfigured = false;
  int _generation = 0;
  int _streamGeneration = 0;
  int _pauseRequestGeneration = 0;
  int _pausesPending = 0;
  int _lastLogMicros = 0;
  Future<void>? _zoomFlush;

  /// How many lens switches are waiting or running.
  ///
  /// While one is pending the shutter and the controls on the outgoing lens
  /// are disabled.
  int _flipsPending = 0;

  bool get _acceptsControls => !_disposed && !_paused && _flipsPending == 0;

  bool get _canDriveControls =>
      _acceptsControls &&
      _pausesPending == 0 &&
      !_hasLiveFailure &&
      !_recoveringCapture;

  /// Counts the pauses and closings, so a picture that is being prepared
  /// notices that it must not be taken any more.
  int _stillEpoch = 0;
  Completer<void>? _burstStop;

  /// The zoom the open camera really has, after its last successful command.
  double _appliedZoom = 1;

  /// Whether the torch of the open camera may be lit, as far as is known.
  ///
  /// A command that turns it off can fail; the lamp is then still lit and the
  /// next pause or closing has to try again, even if the screen says off.
  bool _torchLit = false;

  /// Whether the camera has to be opened again when the pause ends, because
  /// it was closed to put a torch out that would not go out.
  bool _reopenOnResume = false;

  /// The cameras that refused the torch, by name.
  ///
  /// The plugin cannot tell whether a lens has a torch, so a refusal is the
  /// only proof, and it is kept across the reopenings of the camera.
  final Set<String> _torchRefused = <String>{};

  /// The worker that converts the frames of the running stream.
  ///
  /// It is created when the stream starts and closed when the stream stops,
  /// so a frame that is in flight when the camera is closed is dropped
  /// instead of arriving late.
  FrameConversionWorker? _worker;

  /// The operations that change the camera, one after the other.
  ///
  /// Two of them at the same time would fight over the camera: one would
  /// close the camera that the other is opening, and the camera that lost
  /// would never be released.
  Future<void> _queue = Future<void>.value();

  /// The camera that is being used, or null before [initialize].
  CameraDescription? get description => _description;

  /// Whether the live stream is running.
  bool get isStreaming => _device?.isStreamingImages ?? false;

  /// Whether the camera is paused.
  ///
  /// A paused camera stays open, so coming back to the viewfinder does not
  /// wait for a new initialisation.
  bool get isPaused => _paused;

  /// Opens the camera and starts the live stream.
  Future<void> initialize({
    CameraLensDirection direction = CameraLensDirection.back,
  }) {
    return _serial(() async {
      if (_disposed) return;
      final cameras = await _lister();
      if (_disposed) return;
      if (cameras.isEmpty) {
        throw CameraException('no-camera', 'No camera found on this device');
      }
      if (_device != null) {
        _resetTorchRequest();
        await _teardownLive();
      }
      _description = _pick(cameras, direction);
      await _openLive();
      log.info(
        'camera',
        'initialised lens=${_description!.lensDirection.name} '
            'name=${_description!.name} '
            'sensorOrientation=${_description!.sensorOrientation}',
      );
    });
  }

  /// Switches between the back and the front camera.
  Future<void> flip() {
    _flipsPending++;
    return _serial(() async {
      try {
        await _flip();
      } finally {
        _flipsPending--;
      }
    });
  }

  Future<void> _flip() async {
    if (_disposed) return;
    final cameras = await _lister();
    if (_disposed) return;
    final current = _description;
    CameraDescription? next;
    for (final camera in cameras) {
      if (camera.lensDirection != current?.lensDirection) {
        next = camera;
        break;
      }
    }
    next ??= current;
    if (next == null) return;

    controls.value = CameraControls.none;
    await _teardownLive();
    _description = next;
    await _openLive();
    log.info('camera', 'flipped to lens=${next.lensDirection.name}');
  }

  /// Stops or restarts the live stream, without closing the camera.
  ///
  /// The camera is kept open while it is paused, so the viewfinder can come
  /// back without waiting for a new initialisation. No frame is converted
  /// while it is paused.
  ///
  /// Queued pauses always stop analysis. A superseded resume skips startup,
  /// and failed preview reconciliation is retried even for the same request.
  Future<void> setPaused(bool paused) {
    if (_disposed ||
        (_paused == paused &&
            (paused || (!_reopenOnResume && !_hasLiveFailure)) &&
            (_previewUnsupported || _previewPaused == paused))) {
      return Future<void>.value();
    }
    // The flag is changed right away, so no frame is converted while the
    // camera is hidden, even if the stream takes a moment to stop.
    _paused = paused;
    final request = ++_pauseRequestGeneration;
    if (paused) {
      _pausesPending++;
      _streamGeneration++;
      // The stream stops, so the worker of the frames goes with it.
      _closeWorker();
      // A picture that is being prepared must not be taken behind the back
      // of a viewfinder that is hidden.
      _stillEpoch++;
      _interruptBurst();
    }
    motion?.resetScene();
    // The colourfulness of the previous camera is forgotten: a paused camera
    // must never lend its colours to the next one.
    signals?.clearScene();
    // A hidden camera never keeps the torch lit.
    if (paused) _resetTorchRequest();
    return _serial(() async {
      final device = _device;
      if (paused) {
        try {
          if (device != null) await _pauseLive(device);
        } finally {
          _pausesPending--;
        }
        return;
      }
      if (_paused || _disposed || request != _pauseRequestGeneration) return;
      if (_hasLiveFailure || (device == null && _reopenOnResume)) {
        await _recoverLive();
        return;
      }
      if (device == null) return;
      try {
        var resumed = await _setPreviewPaused(device, false);
        if (_paused || _disposed || request != _pauseRequestGeneration) return;
        if (!resumed) resumed = await _setPreviewPaused(device, false);
        if (_paused || _disposed || request != _pauseRequestGeneration) return;
        if (!resumed) {
          await _recoverLive();
          return;
        }
        await _startStream(resumeRequest: request);
        if (_canDriveControls && request == _pauseRequestGeneration) {
          await _restoreLiveZoom(device);
          if (_canDriveControls && request == _pauseRequestGeneration) {
            await _applyLiveTorch(device, controls.value.torchOn);
          }
        }
      } catch (error, stackTrace) {
        log.error('camera', 'cannot restart the stream', error, stackTrace);
        if (_isAnalyzerUnavailable(error)) {
          await _recoverLive();
        } else if (!_disposed) {
          reportFailure(error.toString());
        }
      }
    });
  }

  Future<void> _pauseLive(CameraDevice device) async {
    if (_torchLit && !await _torchOff(device)) {
      log.warning('camera', 'closing the camera to put the torch out');
      _reopenOnResume = true;
      await _teardownLive();
      return;
    }
    try {
      if (device.isStreamingImages) await device.stopImageStream();
    } catch (error, stackTrace) {
      log.error('camera', 'cannot stop the stream', error, stackTrace);
      if (_isAnalyzerUnavailable(error)) {
        _reopenOnResume = true;
        await _teardownLive();
        return;
      }
    }
    await _setPreviewPaused(device, true);
  }

  static bool _isAnalyzerUnavailable(Object error) =>
      error is CameraException &&
      error.code == PluginCameraDevice.analyzerUnavailableCode;

  Future<void> _recoverLive() async {
    if (_disposed) return;
    _reopenOnResume = true;
    if (_device != null) await _teardownLive();
    try {
      await _openLive();
    } catch (error, stackTrace) {
      _reportLiveRecoveryFailure(error, stackTrace);
    }
  }

  void _reportLiveRecoveryFailure(Object error, StackTrace stackTrace) {
    log.error('camera', 'the live stream did not recover', error, stackTrace);
    if (!_disposed) reportFailure(error.toString());
  }

  /// Takes the picture and returns it as an upright image.
  ///
  /// The picture is taken with the highest resolution the camera offers: the
  /// live controller is closed, a second one is opened with
  /// [ResolutionPreset.max] and the live stream is restored afterwards. If
  /// that fails, the picture of the live controller is used as a fallback.
  Future<StillCapture?> captureStill({bool deferDecode = false}) async {
    if (_flipsPending > 0) {
      // The zoom and the torch of the shutter belong to the lens that is
      // being replaced.
      throw CameraException('camera-switching', 'The camera is being switched');
    }
    // Freeze at the shutter, before any queued camera initialisation or I/O.
    final epoch = _stillEpoch;
    _checkStill(epoch);
    final turns = preserveSourceOrientation
        ? 0
        : motion?.orientation.value.quarterTurns ?? 0;
    // The zoom and the torch are frozen with the orientation: the still is
    // framed and lit like the preview that was on the screen at the shutter.
    final framing = controls.value;
    final lens = _description;
    final timeout = Completer<StillCapture?>();
    void onTimeout(CameraException error) {
      _recoveringCapture = true;
      timeout.completeError(error, StackTrace.current);
    }

    final shot = _serial<StillCapture?>(() async {
      _checkStill(epoch);
      final description = _description;
      final device = _device;
      if (description == null || device == null) return null;
      if (!identical(description, lens)) {
        throw CameraException('camera-switched', 'The lens changed');
      }
      // The shutter has its own framing. Any later request is for the preview.
      _resetTorchRequest();
      try {
        final capture = await _captureAtHighestResolution(
          description,
          deferDecode: deferDecode,
          framing: framing,
          epoch: epoch,
          onTimeout: onTimeout,
        );
        return await _orientCapture(capture, turns, description);
      } on CameraException catch (error) {
        if (error.code == captureInterruptedCode ||
            error.code == _captureTimeoutCode) {
          rethrow;
        }
        return await _fallbackCapture(
          error,
          description,
          turns,
          deferDecode,
          framing,
          epoch,
          onTimeout,
        );
      } catch (error) {
        return await _fallbackCapture(
          error,
          description,
          turns,
          deferDecode,
          framing,
          epoch,
          onTimeout,
        );
      }
    });
    // The viewfinder can leave its busy state while the shutter's cleanup
    // still owns the queue. Later hardware operations wait for that cleanup.
    return Future.any([shot, timeout.future]);
  }

  /// Takes up to four pictures on one high-resolution camera. [freeze] runs
  /// immediately before each shutter call, paired with that frame's still.
  Future<({List<({StillCapture still, T frozen})> frames, bool timedOut})>
  captureBurst<T>({
    required BurstCache cache,
    required T Function() freeze,
  }) async {
    final epoch = _stillEpoch;
    _checkStill(epoch);
    if (_burstStop != null) {
      throw StateError('A burst is already in progress');
    }
    final lens = _description;
    final framing = controls.value;
    final frames = <({StillCapture still, T frozen})>[];
    final stop = _burstStop = Completer<void>();
    var timedOut = false;
    var swapping = false;
    final timer = Timer(burstTimeout, () {
      timedOut = true;
      if (swapping) _recoveringCapture = true;
      _interruptBurst();
    });
    final timeout = CameraException(
      _captureTimeoutCode,
      'The burst did not finish in time',
    );

    void check() {
      _checkStill(epoch);
      if (timedOut) throw timeout;
    }

    Future<void> waitForCamera(Future<void> work) async {
      try {
        await Future.any([work, stop.future]);
      } finally {
        check();
      }
    }

    Future<void> reopenLive(Future<void> stop, {required bool retrying}) async {
      try {
        await _openLive(stop: stop);
      } catch (error, stackTrace) {
        if (epoch == _stillEpoch && (retrying || !timedOut)) {
          _reportLiveRecoveryFailure(error, stackTrace);
        }
      }
    }

    try {
      return await _serial(() async {
        check();
        if (lens == null ||
            !identical(lens, _description) ||
            _device == null ||
            _flipsPending > 0) {
          throw CameraException(
            'camera-unavailable',
            'The camera is unavailable',
          );
        }
        _resetTorchRequest();
        swapping = true;
        StillCameraDevice? device;
        var initialized = false;
        try {
          await _teardownLive(
            keepTorch: true,
            preserveScene: true,
            stop: stop.future,
          );
          check();
          device = _burstDeviceFactory(lens);
          await waitForCamera(device.initialize());
          initialized = true;
          await waitForCamera(_frameStill(device, framing, check));
          for (var index = 0; index < burstLength; index++) {
            check();
            final turns = preserveSourceOrientation
                ? 0
                : motion?.orientation.value.quarterTurns ?? 0;
            String? path;
            File? file;
            try {
              final frozen = freeze();
              final started = clock();
              final picture = device.takePicture();
              path = await Future.any<String?>([
                picture,
                stop.future.then((_) => null),
              ]);
              if (path == null) {
                // A shutter already sent to the device can still write a file.
                unawaited(
                  picture.then<void>(_deleteStill, onError: (Object _) {}),
                );
              }
              check();
              final takeMs = (clock() - started) / 1000;
              file = await cache.keep(path!);
              check();
              final still = await _orientCapture(
                await _encodedCapture(
                  await file.readAsBytes(),
                  lens,
                  takeMs,
                  file: file,
                ),
                turns,
                lens,
              );
              check();
              frames.add((still: still, frozen: frozen));
              file = null; // The result now owns this cached original.
            } catch (error, stackTrace) {
              check();
              log.error('camera', 'a burst frame failed', error, stackTrace);
            } finally {
              if (file != null) await cache.discard(file);
              if (path != null) await _deleteStill(path);
            }
          }
        } on CameraException catch (error) {
          if (!identical(error, timeout) || frames.isEmpty) rethrow;
        } finally {
          try {
            if (device != null) {
              if (initialized && framing.torchOn) {
                await _waitForCleanup(
                  _torchOff(device)
                      .timeout(framingSettle, onTimeout: () => false),
                  stop.future,
                );
              }
              await _waitForCleanup(device.dispose(), stop.future);
            }
          } catch (error, stackTrace) {
            log.error(
              'camera',
              'the burst camera was not closed cleanly',
              error,
              stackTrace,
            );
          }
          motion?.resetScene();
          _reopenOnResume = true;
          if (epoch == _stillEpoch && !timedOut) {
            await reopenLive(stop.future, retrying: false);
          }
          if (epoch == _stillEpoch && timedOut) {
            // Give a fresh live device a bounded opening even when the burst
            // used its whole deadline or had to abandon a stalled live open.
            final retry = _burstStop = Completer<void>();
            final recoveryTimer = Timer(burstTimeout, _interruptBurst);
            try {
              await reopenLive(retry.future, retrying: true);
            } finally {
              recoveryTimer.cancel();
            }
          }
          _recoveringCapture = false;
        }
        _checkStill(epoch);
        if (frames.isEmpty) {
          throw StateError('The burst did not return a picture');
        }
        return (
          frames: List<({StillCapture still, T frozen})>.unmodifiable(frames),
          timedOut: timedOut && frames.length < burstLength,
        );
      });
    } finally {
      timer.cancel();
      _burstStop = null;
    }
  }

  void _interruptBurst() {
    final stop = _burstStop;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  /// The code of the error of a picture that must not be taken any more.
  static const String captureInterruptedCode = 'capture-interrupted';

  /// Takes the picture with the camera of the viewfinder when the one of the
  /// full resolution failed, framed and lit exactly like the shutter asked.
  Future<StillCapture> _fallbackCapture(
    Object error,
    CameraDescription description,
    int turns,
    bool deferDecode,
    CameraControls framing,
    int epoch,
    void Function(CameraException) onTimeout,
  ) async {
    _checkStill(epoch);
    log.error(
      'camera',
      'the high resolution capture failed, falling back',
      error,
      StackTrace.current,
    );
    final fallback = _device;
    if (fallback == null) throw error;
    final capture = await _captureWith(
      fallback,
      description,
      deferDecode: deferDecode,
      framing: framing,
      epoch: epoch,
      onTimeout: onTimeout,
    );
    return await _orientCapture(capture, turns, description);
  }

  /// Lights or turns off the torch of the camera that is open.
  ///
  /// The state is updated at once, so the control answers the finger. A camera
  /// that refuses the torch loses the control; a torch that will not go out
  /// stays on the screen as lit, so it can be tried again.
  Future<void> setTorch(bool on) {
    final current = controls.value;
    final device = _device;
    if (!_acceptsControls ||
        (_controlsConfigured && !current.torchAvailable) ||
        current.torchOn == on) {
      return Future<void>.value();
    }
    final epoch = _stillEpoch;
    controls.value = current.copyWith(torchOn: on);
    if (device == null) return Future<void>.value();
    return _serial(() async {
      if (!identical(device, _device) ||
          _disposed ||
          _flipsPending > 0 ||
          (on && (epoch != _stillEpoch || !_canDriveControls)) ||
          controls.value.torchOn != on) {
        return;
      }
      await _applyLiveTorch(device, on);
    });
  }

  /// Zooms to [zoom], kept inside the range of the camera.
  ///
  /// The new zoom is published at once and sent to the camera in the
  /// background: while a pinch moves faster than the camera answers, only the
  /// latest value is sent. A zoom the camera refuses goes back to the one it
  /// has. The still takes the zoom of the shutter.
  Future<void> setZoom(double zoom) {
    final current = controls.value;
    if (!_acceptsControls || (_controlsConfigured && !current.zoomAvailable)) {
      return Future<void>.value();
    }
    final next = current.range == ZoomRange.none && !zoom.isNaN
        ? zoom
        : current.range.clamp(zoom);
    if (next == current.zoom) return _zoomFlush ?? Future<void>.value();
    controls.value = current.copyWith(zoom: next);
    if (_device == null) return Future<void>.value();
    return _zoomFlush ??= _serial(() async {
      _zoomFlush = null;
      final device = _device;
      if (device == null || !_canDriveControls) return;
      await _restoreLiveZoom(device);
    });
  }

  Future<StillCapture> _orientCapture(
    StillCapture capture,
    int previewTurns,
    CameraDescription description,
  ) async {
    final transform = StillTransform(
      frontLens: description.lensDirection == CameraLensDirection.front,
      decodedMirrored: capture.decodedMirrored,
      previewQuarterTurns: previewTurns,
    );
    final turns = transform.quarterTurns;
    final source = capture.source;
    if (source != null) {
      return StillCapture.encoded(
        source: OrientedStill(source, turns),
        timings: capture.timings,
        decodedMirrored: capture.decodedMirrored,
        transform: transform,
      );
    }
    try {
      return StillCapture(
        image: await rotatePhoto(capture.image, turns),
        timings: capture.timings,
        decodedMirrored: capture.decodedMirrored,
        transform: transform,
      );
    } finally {
      capture.image.dispose();
    }
  }

  /// Closes the camera and releases every resource.
  ///
  /// The notifiers are not disposed on purpose: the widgets that listen to
  /// them are removed after this call, and a notifier that is disposed too
  /// early makes them fail.
  Future<void> dispose() async {
    if (_disposed) return;
    // The flag is set right away: an operation that is running now sees it
    // and releases the camera it was opening.
    _disposed = true;
    _resetTorchRequest();
    _generation++;
    _stillEpoch++;
    _interruptBurst();
    // The worker of the frames is closed at once: a frame that is in flight
    // is dropped, not published after the camera is gone.
    _closeWorker();
    await _serial(() async {
      try {
        await _teardownLive();
        final image = frame.value;
        frame.value = null;
        image?.dispose();
      } catch (error, stackTrace) {
        log.error(
          'camera',
          'the camera was not closed cleanly',
          error,
          stackTrace,
        );
      }
    });
    await _liveOpened.close();
  }

  // Internals ----------------------------------------------------------------

  /// Runs [action] when the previous operation is finished.
  Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  static bool _isStreamConfigurationFailure(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('stream configuration') ||
        message.contains('unsupported set of inputs/outputs') ||
        message.contains('no supported surface combination') ||
        message.contains('configuring the camera has failed') ||
        message.contains('stream-configuration');
  }

  Future<void> _openLive({Future<void>? stop}) async {
    final description = _description;
    if (description == null || _disposed) return;
    _reopenOnResume = true;
    final front = description.lensDirection == CameraLensDirection.front;
    motion?.setCameraBasis(frontLens: front, mirrored: front);
    // The colourfulness of the previous lens is forgotten.
    signals?.clearScene();
    final generation = _generation;
    final device = _deviceFactory(description, ResolutionPreset.medium);
    _hasLiveFailure = false;
    var opening = true;
    String? configurationFailure;
    final errors = device.errors.listen((message) {
      if (_disposed || generation != _generation) return;
      log.error('camera', 'the camera failed: $message');
      if (opening && _isStreamConfigurationFailure(message)) {
        configurationFailure = message;
      }
      reportFailure(message);
    });
    final interrupted = stop?.then<void>((_) {
      throw CameraException(
        _captureTimeoutCode,
        'The live camera opening was interrupted',
      );
    });
    Future<void> wait(Future<void> work) =>
        interrupted == null ? work : Future.any([work, interrupted]);

    try {
      await wait(Future<void>.sync(device.initialize));
      if (_disposed || generation != _generation) {
        unawaited(errors.cancel());
        await _waitForCleanup(_release(device), stop);
        return;
      }
      if (configurationFailure case final message?) {
        throw CameraException('stream-configuration', message);
      }
      _device = device;
      _deviceErrors = errors;
      await wait(_configureControls(device));
      _previewPaused = false;
      _previewUnsupported = false;
      if (_paused) {
        await wait(_setPreviewPaused(device, true));
      } else {
        await wait(_startStream());
      }
      if (!_disposed && !_paused && _pausesPending == 0 && !_hasLiveFailure) {
        await wait(_applyLiveTorch(device, controls.value.torchOn));
      }
      if (configurationFailure case final message?) {
        throw CameraException('stream-configuration', message);
      }
    } catch (_) {
      if (identical(_device, device)) {
        await _teardownLive(stop: stop);
      } else {
        unawaited(errors.cancel());
        await _waitForCleanup(_release(device), stop);
      }
      if (configurationFailure case final message?) {
        throw CameraException('stream-configuration', message);
      }
      rethrow;
    }
    if (_disposed) return;
    opening = false;
    _reopenOnResume = false;
    log.info('camera', 'live stream opened preview=${device.previewSize}');
    if (!_hasLiveFailure) {
      _recoveringCapture = false;
      _liveOpened.add(null);
    }
  }

  /// Reads what the camera can do and gives it the zoom the user chose.
  Future<void> _configureControls(CameraDevice device) async {
    var range = ZoomRange.none;
    try {
      range = await device.zoomRange();
    } catch (error) {
      log.warning('camera', 'the zoom range is not known: $error');
    }
    if (!identical(_device, device)) return;
    // A camera that was just opened is at 1x with the torch out.
    var zoom = 1.0;
    final requested = controls.value.zoom;
    final wanted = range.clamp(requested);
    if ((wanted - 1).abs() > 0.001) {
      try {
        await device.setZoomLevel(wanted);
        zoom = wanted;
      } catch (error) {
        log.warning('camera', 'the zoom was not restored: $error');
      }
    }
    if (!identical(_device, device)) return;
    _appliedZoom = zoom;
    _torchLit = false;
    final name = _description?.name;
    final latest = controls.value;
    final torchAvailable =
        device.supportsTorch && !_torchRefused.contains(name);
    _controlsConfigured = true;
    controls.value = CameraControls(
      torchAvailable: torchAvailable,
      torchOn: torchAvailable && latest.torchOn,
      range: range,
      zoom: latest.zoom == requested ? _appliedZoom : range.clamp(latest.zoom),
    );
  }

  void _resetTorchRequest() {
    if (controls.value.torchOn) {
      controls.value = controls.value.copyWith(torchOn: false);
    }
  }

  Future<void> _applyLiveTorch(CameraDevice device, bool on) async {
    if (on == _torchLit || !controls.value.torchAvailable) return;
    final epoch = _stillEpoch;
    try {
      await device.setTorch(on);
      if (!identical(_device, device)) return;
      _torchLit = on;
    } catch (error) {
      if (!identical(_device, device)) return;
      log.warning('camera', 'the torch did not change: $error');
      if (on) {
        final name = _description?.name;
        if (name != null) _torchRefused.add(name);
        controls.value = controls.value.copyWith(
          torchAvailable: false,
          torchOn: false,
        );
      } else if (epoch == _stillEpoch && !_paused && _pausesPending == 0) {
        controls.value = controls.value.copyWith(torchOn: _torchLit);
      }
    }
  }

  /// Turns the torch of [device] off and says whether the camera obeyed.
  Future<bool> _torchOff(StillCameraDevice device) async {
    try {
      await device.setTorch(false);
      if (identical(device, _device)) _torchLit = false;
      return true;
    } catch (error) {
      log.warning('camera', 'the torch did not go out: $error');
      return false;
    }
  }

  Future<bool> _setPreviewPaused(CameraDevice device, bool paused) async {
    if (_previewUnsupported || _previewPaused == paused) return true;
    try {
      if (paused) {
        await device.pausePreview();
      } else {
        await device.resumePreview();
      }
      if (!identical(_device, device)) return false;
      _previewPaused = paused;
      log.info('camera', 'native preview ${paused ? 'paused' : 'resumed'}');
      return true;
    } on UnimplementedError {
      if (identical(_device, device)) _previewUnsupported = true;
      return true;
    } on UnsupportedError {
      if (identical(_device, device)) _previewUnsupported = true;
      return true;
    } on MissingPluginException {
      if (identical(_device, device)) _previewUnsupported = true;
      return true;
    } catch (error, stackTrace) {
      if (!identical(_device, device)) return false;
      if (error is CameraException &&
          (error.code == 'notImplemented' || error.code == 'notSupported')) {
        _previewUnsupported = true;
        return true;
      }
      // The requested state is not evidence of the applied native state.
      _previewPaused = null;
      if (!paused && _isStreamConfigurationFailure(error)) rethrow;
      log.error(
        'camera',
        'cannot change native preview state',
        error,
        stackTrace,
      );
      return false;
    }
  }

  Future<void> _startStream({int? resumeRequest}) async {
    final device = _device;
    if (device == null) return;
    // A failed stop may have left a callback from an invalidated epoch.
    if (device.isStreamingImages) await device.stopImageStream();
    if (!identical(_device, device) ||
        _disposed ||
        _paused ||
        (resumeRequest != null && resumeRequest != _pauseRequestGeneration)) {
      return;
    }
    final generation = ++_streamGeneration;
    await _openWorker();
    // The camera may have been hidden while the worker was starting: the
    // stream must not start behind the back of the viewfinder.
    if (!identical(_device, device)) return;
    if (_disposed ||
        _paused ||
        (resumeRequest != null && resumeRequest != _pauseRequestGeneration)) {
      _closeWorker();
      return;
    }
    await device.startImageStream((frame) => _onFrame(frame, generation));
  }

  /// Creates the worker that converts the frames, if there is none.
  ///
  /// The worker lives as long as the stream: it is closed when the stream
  /// stops, so a frame that was in flight is dropped with it.
  Future<void> _openWorker() async {
    if (_worker != null) return;
    final generation = _streamGeneration;
    FrameConversionWorker? worker;
    try {
      worker = _workerFactory(converter);
      await worker.start();
    } catch (error, stackTrace) {
      // A worker that cannot be built or cannot start would leave the
      // preview without frames, so the conversion goes back to the isolate
      // of the caller.
      log.error('camera', 'the frame worker did not start', error, stackTrace);
      worker?.dispose();
      worker = inlineFrameWorker(converter);
      await worker.start();
    }
    // The camera may have been hidden or closed while the worker was
    // starting: the worker that was just created is released instead of
    // staying alive behind a closed viewfinder.
    if (_disposed || _paused || generation != _streamGeneration) {
      worker.dispose();
      return;
    }
    _worker = worker;
    if (!worker.usesBackgroundIsolate) {
      log.info('camera', 'the frames are converted in the UI isolate');
    }
  }

  /// Closes the worker of the frames, if there is one.
  ///
  /// The frame that was in flight is dropped, not thrown, and the resources
  /// of the worker are released.
  void _closeWorker() {
    final worker = _worker;
    _worker = null;
    worker?.dispose();
  }

  Future<void> _teardownLive({
    bool keepTorch = false,
    bool preserveScene = false,
    Future<void>? stop,
  }) async {
    final device = _device;
    final torchLit = _torchLit;
    _device = null;
    _controlsConfigured = false;
    unawaited(_deviceErrors?.cancel());
    _deviceErrors = null;
    _torchLit = false;
    _generation++;
    _streamGeneration++;
    // The worker of the frames goes with the stream: a frame that is in
    // flight is dropped instead of arriving after the camera is closed.
    _closeWorker();
    if (!preserveScene) {
      motion?.resetScene();
      signals?.clearScene();
    }
    if (device == null) return;
    if (!keepTorch && torchLit) {
      await _waitForCleanup(_torchOff(device), stop);
    }
    try {
      if (device.isStreamingImages) {
        await _waitForCleanup(device.stopImageStream(), stop);
      }
    } catch (error) {
      log.warning('camera', 'the stream did not stop cleanly: $error');
    }
    await _waitForCleanup(_release(device), stop);
  }

  static Future<void> _waitForCleanup(Future<void> work, Future<void>? stop) =>
      stop == null ? work : Future.any([work, stop]);

  /// Closes [device] and forgets it when it is the one in use.
  Future<void> _release(CameraDevice device) async {
    if (identical(_device, device)) _device = null;
    try {
      await device.dispose();
    } catch (error) {
      log.warning('camera', 'the camera was not closed cleanly: $error');
    }
  }

  /// Takes a frame of the stream and hands it to the worker.
  ///
  /// Only one frame is converted at a time: the frames that arrive while
  /// the conversion is running are counted as dropped.
  void _onFrame(RawFrame frame, int generation) {
    if (_disposed || _paused || generation != _streamGeneration) {
      // The camera is hidden: the frame is not converted and the light of
      // the scene is not measured.
      return;
    }
    if (_converting) {
      metrics.recordDroppedFrame();
      return;
    }
    final worker = _worker;
    if (worker == null) {
      // The stream is not running, so there is nobody to convert the frame.
      return;
    }
    _converting = true;
    final started = clock();
    // The orientation is read once, with the frame: the picture must not
    // change its rotation while it is converted.
    final rotation = _rotationDegrees();
    final mirror = _shouldMirror();
    worker.convert(
      frame,
      rotationDegrees: rotation,
      mirror: mirror,
      onConverted: (conversion) =>
          _onConverted(conversion, frame, generation, started),
      onError: _onConversionFailed,
    );
  }

  /// Publishes the frame the worker converted.
  Future<void> _onConverted(
    FrameConversion? conversion,
    RawFrame frame,
    int generation,
    int started,
  ) async {
    try {
      if (conversion == null) {
        // The worker was closed while the frame was converted: the frame is
        // dropped, it is not published.
        return;
      }
      if (_disposed || _paused || generation != _streamGeneration) {
        // The frame belongs to a stream that is not the current one: it is
        // dropped whole. It is not measured and it is not published.
        return;
      }
      light.addLuma(conversion.meanLuma);
      // The colourfulness of the frame feeds the contextual lanes. Only the
      // numbers of the frame travel: the pixels stay in the conversion.
      final colorfulness = conversion.colorfulness;
      if (colorfulness != null) signals?.addScene(colorfulness);
      motion?.addSceneFrame(
        conversion.pixels,
        conversion.width,
        conversion.height,
        lumaGrid: conversion.sceneLuma,
      );

      final published = await _imageFactory(conversion);
      if (_disposed || _paused || generation != _streamGeneration) {
        published.dispose();
        return;
      }
      final previous = this.frame.value;
      this.frame.value = published;
      previous?.dispose();

      final elapsed = Duration(microseconds: clock() - started);
      metrics.recordFrame(
        conversionTime: elapsed,
        streamWidth: frame.width,
        streamHeight: frame.height,
        previewWidth: conversion.width,
        previewHeight: conversion.height,
      );
      _logMetrics(elapsed, frame, conversion);
    } catch (error, stackTrace) {
      log.error('camera', 'the frame conversion failed', error, stackTrace);
    } finally {
      _converting = false;
    }
  }

  /// Releases the conversion when the worker could not do it.
  void _onConversionFailed(Object error, StackTrace stackTrace) {
    log.error('camera', 'the frame conversion failed', error, stackTrace);
    _converting = false;
  }

  void _logMetrics(
    Duration elapsed,
    RawFrame frame,
    FrameConversion conversion,
  ) {
    final now = clock();
    if (_lastLogMicros != 0 && now - _lastLogMicros < 5000000) return;
    _lastLogMicros = now;
    log.info(
      'camera',
      'stream ${frame.width}x${frame.height} preview=${conversion.width}x'
          '${conversion.height} fps=${metrics.value.fps.toStringAsFixed(1)} '
          'conversion=${elapsed.inMicroseconds / 1000}ms luma='
          '${conversion.meanLuma.toStringAsFixed(1)}',
    );
  }

  static Future<ui.Image> _toUiImage(FrameConversion conversion) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      conversion.pixels,
      conversion.width,
      conversion.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
      rowBytes: conversion.width * 4,
    );
    return completer.future;
  }

  Future<StillCapture> _captureAtHighestResolution(
    CameraDescription description, {
    bool deferDecode = false,
    CameraControls framing = CameraControls.none,
    required int epoch,
    required void Function(CameraException) onTimeout,
  }) async {
    CameraDevice? still;
    String? path;
    var torchOut = false;
    var timedOut = false;
    try {
      // The torch stays lit across the swap of cameras: the picture needs it.
      await _teardownLive(keepTorch: true);
      final generation = _generation;
      _checkStill(epoch);
      still = _deviceFactory(description, ResolutionPreset.max);
      await still.initialize();
      if (_disposed || generation != _generation) {
        throw CameraException(
          'camera-closed',
          'The camera was closed while the picture was taken',
        );
      }
      _checkStill(epoch);
      await _frameStill(still, framing, () => _checkStill(epoch));
      _checkStill(epoch);
      final takeStart = clock();
      try {
        path = await _takePicture(still, onTimeout);
      } on CameraException catch (error) {
        timedOut = error.code == _captureTimeoutCode;
        rethrow;
      } finally {
        // The light is only needed for the exposure.
        if (framing.torchOn && !timedOut) {
          torchOut = await _torchOff(still);
        }
      }
      final bytes = await File(path).readAsBytes();
      final takeMs = (clock() - takeStart) / 1000;

      if (deferDecode) return await _encodedCapture(bytes, description, takeMs);
      final decodeStart = clock();
      final image = await decodeStill(bytes, description);
      final decodeMs = (clock() - decodeStart) / 1000;

      log.info(
        'camera',
        'still captured ${image.width}x${image.height} bytes=${bytes.length} '
            'take=${takeMs.toStringAsFixed(0)}ms decode=${decodeMs.toStringAsFixed(0)}ms',
      );
      return StillCapture(
        image: image,
        decodedMirrored: _decodedMirrored(bytes),
        timings: CaptureTimings(takeMs: takeMs, decodeMs: decodeMs),
      );
    } finally {
      // The picture of the camera is read into memory, so the file it wrote
      // is not needed any more. It is deleted even when the reading or the
      // decoding failed, so it never stays in the cache of the device.
      if (path != null) await _deleteStill(path);
      try {
        if (framing.torchOn && !torchOut && !timedOut && still != null) {
          await _torchOff(still);
        }
        await still?.dispose();
      } catch (error, stackTrace) {
        log.error(
          'camera',
          'the camera of the picture was not closed cleanly',
          error,
          stackTrace,
        );
      }
      await _recoverLive();
    }
  }

  Future<StillCapture> _captureWith(
    CameraDevice device,
    CameraDescription description, {
    bool deferDecode = false,
    CameraControls framing = CameraControls.none,
    required int epoch,
    required void Function(CameraException) onTimeout,
  }) async {
    String? path;
    var timedOut = false;
    try {
      // The camera of the viewfinder may have another zoom by now: the
      // picture is framed like the shutter asked, or it is not taken.
      await _frameStill(device, framing, () => _checkStill(epoch));
      _checkStill(epoch);
      final takeStart = clock();
      try {
        path = await _takePicture(device, onTimeout);
      } on CameraException catch (error) {
        timedOut = error.code == _captureTimeoutCode;
        rethrow;
      } finally {
        if (!timedOut && _torchLit) await _torchOff(device);
      }
      final bytes = await File(path).readAsBytes();
      final takeMs = (clock() - takeStart) / 1000;

      if (deferDecode) return await _encodedCapture(bytes, description, takeMs);
      final decodeStart = clock();
      final image = await decodeStill(bytes, description);
      final decodeMs = (clock() - decodeStart) / 1000;

      return StillCapture(
        image: image,
        decodedMirrored: _decodedMirrored(bytes),
        timings: CaptureTimings(takeMs: takeMs, decodeMs: decodeMs),
      );
    } finally {
      // The file of the camera is deleted even when the reading or the
      // decoding failed, so it never stays in the cache of the device.
      if (path != null) await _deleteStill(path);
      if (timedOut || (_torchLit && !await _torchOff(device))) {
        _reopenOnResume = true;
        await _teardownLive(keepTorch: true);
        if (!_paused && !_disposed) await _recoverLive();
      } else {
        await _restoreLiveZoom(device);
        if (_canDriveControls) {
          await _applyLiveTorch(device, controls.value.torchOn);
        }
      }
    }
  }

  Future<String> _takePicture(
    CameraDevice device,
    void Function(CameraException) onTimeout,
  ) {
    final picture = device.takePicture();
    return picture.timeout(
      takePictureTimeout,
      onTimeout: () {
        // The plugin cannot cancel a shutter already sent to the device.
        unawaited(picture.then<void>(_deleteStill, onError: (Object _) {}));
        final error = CameraException(
          _captureTimeoutCode,
          'The camera did not return a picture in time',
        );
        onTimeout(error);
        throw error;
      },
    );
  }

  /// Gives the viewfinder back the zoom the user has now, after a picture that
  /// was taken with the zoom of the shutter on the camera of the viewfinder.
  Future<void> _restoreLiveZoom(CameraDevice device) async {
    if (!identical(device, _device) || _disposed) return;
    final target = controls.value.zoom;
    if (target == _appliedZoom) return;
    try {
      await device.setZoomLevel(target);
      _appliedZoom = target;
    } catch (error) {
      log.warning('camera', 'the zoom was not restored: $error');
      if (controls.value.zoom == target) {
        controls.value = controls.value.copyWith(zoom: _appliedZoom);
      }
    }
  }

  /// Stops a picture that must not be taken any more.
  void _checkStill(int epoch) {
    if (_disposed || _paused || epoch != _stillEpoch) {
      throw CameraException(
        captureInterruptedCode,
        'The camera was hidden while the picture was prepared',
      );
    }
  }

  /// Gives the camera of the still the zoom and the torch of the shutter.
  ///
  /// The zoom is a property of the camera, not of the preview: the camera
  /// that takes the full resolution picture is a new one, so it has to be
  /// zoomed the same way or the photo would show more than the viewfinder.
  /// A failure is not swallowed: a photo taken at the wrong zoom or in the
  /// dark would be a silent lie, so the capture fails or falls back instead.
  Future<void> _frameStill(
    StillCameraDevice device,
    CameraControls framing,
    void Function() check,
  ) async {
    var settle = false;
    final live = identical(device, _device);
    final current = live ? _appliedZoom : 1.0;
    final zoom = framing.zoom;
    final needsZoom = (zoom - current).abs() > 0.001;
    if (!live || needsZoom) {
      final range = await device.zoomRange();
      check();
      if (zoom < range.min || zoom > range.max) {
        throw CameraException(
          'still-zoom-out-of-range',
          'The camera cannot frame the picture at ${zoom}x zoom',
        );
      }
    }
    if (needsZoom) {
      await device.setZoomLevel(zoom);
      if (live) _appliedZoom = zoom;
      settle = true;
    }
    if (framing.torchOn) {
      check();
      await device.setTorch(true);
      if (live) _torchLit = true;
      settle = true;
    } else if (live && _torchLit) {
      check();
      if (!await _torchOff(device)) {
        throw CameraException('still-torch-on', 'The torch did not go out');
      }
      settle = true;
    }
    // A camera that was just opened needs a moment to expose for the new
    // framing and light.
    if (settle) await Future<void>.delayed(framingSettle);
  }

  Future<StillCapture> _encodedCapture(
    Uint8List bytes,
    CameraDescription description,
    double takeMs, {
    File? file,
  }) async {
    final exif = readExifOrientation(bytes);
    final source = await EncodedStill.read(
      bytes,
      _stillDecoder(description),
      swapAxes: (width, height) {
        if (preserveSourceOrientation) return false;
        if (exif != null) return false;
        final rotation = _decideStillRotation(
          exif: null,
          sensorOrientation: description.sensorOrientation,
          decodedWidth: width,
          decodedHeight: height,
        ).rotation;
        return rotation == 90 || rotation == 270;
      },
    );
    log.info(
      'capture',
      'take=${takeMs.toStringAsFixed(0)}ms '
          'native=${source.width}x${source.height} bytes=${bytes.length}',
    );
    return StillCapture.encoded(
      source: file == null ? source : FileStill(file, source),
      decodedMirrored: ExifOrientation.fromValue(exif ?? 1)?.mirrored ?? false,
      timings: CaptureTimings(takeMs: takeMs),
    );
  }

  // FileStill keeps this decoder after the metadata read, so build it in a
  // scope that has no reference to the original bytes.
  Future<ui.Image> Function(Uint8List, int, int) _stillDecoder(
    CameraDescription description,
  ) =>
      (data, width, height) => decodeStill(
        data,
        description,
        targetWidth: width,
        targetHeight: height,
      );

  static bool _decodedMirrored(Uint8List bytes) =>
      ExifOrientation.fromValue(readExifOrientation(bytes) ?? 1)?.mirrored ??
      false;

  /// Decodes a JPEG into an upright image, capped at [stillMaxSide].
  ///
  /// EXIF AND ORIENTATION, what the code does and why:
  ///
  /// * Flutter's codec applies EXIF rotation and mirroring while decoding.
  ///   Applying the tag again would rotate or mirror the picture twice.
  /// * On iOS the plugin writes the picture with `fileDataRepresentation()`,
  ///   which keeps the pixels in the orientation of the sensor and records the
  ///   rotation in the EXIF tag. The tag has to be honoured.
  /// * On Android the plugin sets the target rotation of the `ImageCapture`
  ///   use case to the rotation of the display, so CameraX already turns the
  ///   picture. The EXIF tag is read, and is the authoritative description of
  ///   the picture: when it is present the rotation it says is honoured, and
  ///   the aspect of the decoded picture is not used to second-guess it.
  /// * The aspect heuristic is only used when the picture has no EXIF at all:
  ///   the sensor orientation is the only hint in that case, and a picture
  ///   that is still landscape after decoding has to be turned, while one
  ///   that is already portrait is left alone.
  ///
  /// The returned image belongs to the caller, who has to dispose it.
  Future<ui.Image> decodeStill(
    Uint8List bytes,
    CameraDescription description, {
    int? targetWidth,
    int? targetHeight,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    int width = 0;
    int height = 0;
    ui.ImageDescriptor? descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      width = descriptor.width;
      height = descriptor.height;
    } finally {
      descriptor?.dispose();
      buffer.dispose();
    }

    final longest = math.max(width, height);
    final scale = longest > stillMaxSide
        ? stillMaxSide / longest.toDouble()
        : 1.0;
    targetWidth ??= math.max(1, (width * scale).round());
    targetHeight ??= math.max(1, (height * scale).round());

    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final ui.Image decoded;
    try {
      final frame = await codec.getNextFrame();
      decoded = frame.image;
    } finally {
      // The codec holds the picture until it is released. The frame it gave
      // is owned by the caller of this method.
      codec.dispose();
    }

    final exifValue = readExifOrientation(bytes);
    final exif = exifValue == null
        ? null
        : ExifOrientation.fromValue(exifValue);

    if (preserveSourceOrientation) return decoded;

    if (exif != null) {
      log.info(
        'camera',
        'still decoded ${decoded.width}x${decoded.height} '
            'exif=$exifValue applied by codec',
      );
      return decoded;
    }

    final rotationMirror = _decideStillRotation(
      exif: exif,
      sensorOrientation: description.sensorOrientation,
      decodedWidth: decoded.width,
      decodedHeight: decoded.height,
    );

    log.info(
      'camera',
      'still decoded ${decoded.width}x${decoded.height} '
          'exif=${exif == null ? 'none' : exif.rotationDegrees} '
          'rotation=${rotationMirror.rotation}',
    );

    if (rotationMirror.rotation == 0 && !rotationMirror.mirrored) {
      return decoded;
    }
    try {
      return await _rotate(
        decoded,
        rotationMirror.rotation,
        rotationMirror.mirrored,
      );
    } finally {
      decoded.dispose();
    }
  }

  /// The clockwise rotation and horizontal flip a still needs to be upright.
  ///
  /// When the picture has EXIF, its tag is authoritative: it is the value
  /// the camera wrote to describe the picture, and second-guessing it with
  /// the decoded aspect can turn a correct landscape shot into a portrait
  /// one (see review R2-03).
  ///
  /// When the picture has no EXIF, the sensor orientation is the only
  /// hint available, and the aspect of the decoded picture is used as a
  /// fallback so that a sensor-mounted landscape shot still ends up
  /// portrait (or the other way round) on devices that do not write EXIF.
  @visibleForTesting
  ({int rotation, bool mirrored}) decideStillRotation({
    required ExifOrientation? exif,
    required int sensorOrientation,
    required int decodedWidth,
    required int decodedHeight,
  }) => _decideStillRotation(
    exif: exif,
    sensorOrientation: sensorOrientation,
    decodedWidth: decodedWidth,
    decodedHeight: decodedHeight,
  );

  static ({int rotation, bool mirrored}) _decideStillRotation({
    required ExifOrientation? exif,
    required int sensorOrientation,
    required int decodedWidth,
    required int decodedHeight,
  }) {
    var rotation = exif?.rotationDegrees ?? sensorOrientation;
    var mirrored = exif?.mirrored ?? false;

    if (exif == null) {
      // No EXIF: fall back to the aspect heuristic so a sensor-mounted
      // landscape shot without a tag still ends up portrait.
      if (decodedWidth > decodedHeight && (rotation == 0 || rotation == 180)) {
        rotation = 90;
      } else if (decodedWidth < decodedHeight &&
          (rotation == 90 || rotation == 270)) {
        rotation = 0;
      }
    }

    return (rotation: rotation, mirrored: mirrored);
  }

  /// Removes the temporary file that the camera wrote.
  ///
  /// The picture is read into memory, so the file of the camera is not
  /// needed any more and must not stay in the cache of the device.
  Future<void> _deleteStill(String path) async {
    try {
      if (path.isEmpty) return;
      final still = File(path);
      if (!still.existsSync()) return;
      await still.delete();
      log.info('camera', 'the picture of the camera was deleted');
    } catch (_) {
      // The system cleans its own cache when it needs to.
      log.warning('camera', 'the picture of the camera was not deleted');
    }
  }

  Future<ui.Image> _rotate(ui.Image image, int degrees, bool mirrored) async {
    final swap = degrees == 90 || degrees == 270;
    final width = (swap ? image.height : image.width).toDouble();
    final height = (swap ? image.width : image.height).toDouble();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.save();
    canvas.translate(width / 2, height / 2);
    canvas.rotate(degrees * math.pi / 180);
    if (mirrored) canvas.scale(-1, 1);
    canvas.translate(-image.width / 2, -image.height / 2);
    canvas.drawImage(image, ui.Offset.zero, ui.Paint());
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width.round(), height.round());
    } finally {
      picture.dispose();
    }
  }

  /// The clockwise rotation needed to show the frames upright.
  int _rotationDegrees() {
    final description = _description;
    if (description == null) return 0;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // The iOS implementation of the plugin already turns the video stream
      // to the orientation of the device, so the frames arrive upright.
      return 0;
    }
    // The preview stays portrait regardless of physical handset pose; only
    // the still receives the extra gravity-derived quarter turn.
    return description.sensorOrientation;
  }

  /// Whether the frames have to be flipped horizontally.
  bool _shouldMirror() {
    final description = _description;
    if (description == null) return false;
    if (description.lensDirection != CameraLensDirection.front) return false;
    // The iOS implementation of the plugin mirrors the front camera stream
    // itself; on Android the frames come raw and the mirror is done here.
    return defaultTargetPlatform != TargetPlatform.iOS;
  }

  static CameraDescription _pick(
    List<CameraDescription> cameras,
    CameraLensDirection direction,
  ) {
    for (final camera in cameras) {
      if (camera.lensDirection == direction) return camera;
    }
    return cameras.first;
  }
}
