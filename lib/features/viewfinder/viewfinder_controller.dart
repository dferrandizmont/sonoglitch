import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../ambient/ambient_controller.dart';
import '../../ambient/ambient_state.dart';
import '../../ambient/context_sensors.dart';
import '../../app_config.dart';
import '../../camera/burst_cache.dart';
import '../../camera/camera_service.dart';
import '../../camera/volume_keys.dart';
import '../../debug/capture_metrics.dart';
import '../../debug/debug_log.dart';
import '../../effects/animation_clock.dart';
import '../../effects/style_definition.dart';
import '../../export/export_layout.dart';
import '../../export/export_quality.dart';
import '../../features/result/capture_result.dart';
import '../../features/settings/app_settings.dart';
import '../../features/styles/style_controller.dart';
import 'moment_detector.dart';

typedef _FrozenShot = ({
  double time,
  StyleDefinition style,
  AmbientState ambient,
  Future<ExportContext?> context,
});

/// What the viewfinder controller needs from the screen that shows it.
///
/// The controller owns the flow of the camera, but the flashing overlay, the
/// pulse of the ring and the route belong to the widgets, so the screen
/// supplies them through this interface.
abstract class ViewfinderHost {
  /// Whether the screen is still in the tree.
  bool get mounted;

  /// Whether the route of the viewfinder is the one on top.
  bool get routeIsCurrent;

  /// The message that says the camera did not start.
  String get cameraErrorMessage;

  /// Rebuilds the screen.
  void notify();

  /// Plays the flash that confirms the shot.
  void flashCapture();

  /// Starts or stops the pulse of the ring around the shutter.
  void syncMomentPulse(bool armed);

  /// Opens the result with [result] and waits until it is closed.
  Future<void> pushResult(CaptureResult result);

  /// Opens the burst frames and waits until the result is closed.
  Future<void> pushBurstResult(
    List<CaptureResult> results, {
    required bool incomplete,
  });
}

/// The logic of the camera screen: capture, self-timer, auto shot, volume
/// keys, clock, ambient sensors and lifecycle.
///
/// It holds no widgets, so every rule can be checked without building the
/// screen. The screen listens to it through [ViewfinderHost].
class ViewfinderController {
  ViewfinderController({
    required this.camera,
    required this.ambient,
    required this.styles,
    required this.settings,
    required this.capture,
    required this.log,
    required this.host,
    required this.clock,
    this.contextSensors = const ContextSensors(),
    this.volumeKeys,
    this.burstEnabled = kBurstEnabled,
    BurstCache Function()? burstCache,
  }) : _burstCache = burstCache ?? BurstCache.new;

  /// The camera and the live frames.
  final CameraService camera;

  /// The merged ambient state.
  final AmbientController ambient;

  /// The styles and the renderer.
  final StyleController styles;

  /// The switches.
  final AppSettings settings;

  /// The timings of the last capture.
  final CaptureMetrics capture;

  /// The logger.
  final DebugLog log;

  /// The screen that shows the controller.
  final ViewfinderHost host;

  /// The clock of the preview animation.
  final AnimationClock clock;

  /// The sensors of the place at the shutter.
  final ContextSensors contextSensors;

  /// Hardware shutter input, when the test brings its own.
  final VolumeKeys? volumeKeys;
  final bool burstEnabled;
  final BurstCache Function() _burstCache;

  late final VolumeKeys _volumeKeys;
  late final bool _ownsVolumeKeys;
  late final MomentDetector _detector;
  StreamSubscription<void>? _volumeSubscription;
  StreamSubscription<AmbientState>? _momentSubscription;
  StreamSubscription<String>? _failureSubscription;
  StreamSubscription<void>? _liveOpenedSubscription;

  final _previewActivity = ValueNotifier(false);

  bool _cameraErrorSet = false;
  String _cameraError = '';
  bool _captureFailed = false;
  bool _capturing = false;
  bool _keepBurstClock = false;
  int _burstShot = 0;

  /// Whether the camera is being switched: the lens that the shutter and the
  /// controls would talk to is going away.
  bool _flipping = false;
  bool _ambientRunning = false;
  bool _appActive = true;
  bool _routeVisible = true;
  bool _previewReady = false;
  bool _cameraReady = false;

  /// Whether the camera is waiting for the peak of the place.
  bool _momentArmed = false;

  /// Ticks once a second while the self-timer counts down.
  Timer? _countdownTimer;

  /// The seconds the self-timer still has to count, null when it is idle.
  int? _countdownRemaining;

  /// The seconds the running countdown started from.
  int _countdownTotal = 0;
  bool _countdownBurst = false;

  /// Whether the camera never takes a photo while nobody is looking at it.
  bool get viewfinderActive => _appActive && _routeVisible;

  /// Whether a photo is being taken.
  bool get capturing => _capturing;

  /// How many photos of the running burst have been started; 0 when no burst
  /// is running. It only mirrors the camera, for the screen to draw.
  int get burstShot => _burstShot;

  /// Whether the self-timer is counting down to a photo.
  bool get counting => _countdownRemaining != null;

  /// The seconds left on the self-timer, null when it is not counting.
  int? get countdownRemaining => _countdownRemaining;

  /// The seconds the running countdown started from.
  int get countdownTotal => _countdownTotal;

  /// Whether the camera is waiting for the peak of the place.
  bool get momentArmed => _momentArmed;

  /// The message of the last camera error, if any.
  String? get cameraError => _cameraErrorSet ? _cameraError : null;

  /// Whether the last shutter attempt failed.
  bool get captureFailed => _captureFailed;

  /// Whether the preview animation is being drawn.
  ValueListenable<bool> get previewActivity => _previewActivity;

  /// The time of the animation, in seconds.
  double get animationTime => clock.elapsedSeconds;

  /// Whether a photo can be taken right now.
  ///
  /// A photo is only taken while the viewfinder is on top of the navigator,
  /// the app is in the foreground and no other photo is being taken. The auto
  /// shot also waits while the self-timer counts down: the countdown is the
  /// photo the user asked for, and a peak must not take another one.
  bool get canFireMoment =>
      _cameraReady &&
      !_cameraErrorSet &&
      !camera.hasLiveFailure &&
      !camera.isRecoveringCapture &&
      !_capturing &&
      !_flipping &&
      !counting &&
      viewfinderActive;

  /// Starts the listeners and the camera.
  void initialize() {
    _ownsVolumeKeys = volumeKeys == null;
    _volumeKeys = volumeKeys ?? platformVolumeKeys();
    _volumeSubscription = _volumeKeys.presses.listen((_) {
      if (!host.mounted) return;
      // Recheck the route too: a press may already be in flight when a
      // sheet opens, before the dependency change updates the route.
      if (canUseVolumeKeys && host.routeIsCurrent) pressShutter();
    });
    _detector = MomentDetector(
      canFire: () => canFireMoment,
      // The detector measures the quiet period with the clock of the
      // ambient pipeline, so its times and the times of the samples are the
      // same ones.
      clock: ambient.clock,
    );
    _momentSubscription = ambient.states.listen(_onAmbientState);
    _failureSubscription = camera.failures.listen(_onCameraFailure);
    _liveOpenedSubscription = camera.liveOpened.listen(
      (_) => _onCameraOpened(),
    );
    styles.addListener(_syncSeedStyle);
    _syncSeedStyle();
    camera.motion = ambient.motion;
    // The colourfulness of the frames feeds the contextual lanes of the shot.
    camera.signals = ambient.signals;
    settings.addListener(_syncIntensity);
    settings.addListener(_syncMomentSettings);
    settings.addListener(syncVolumeKeys);
    camera.frame.addListener(syncVolumeKeys);
    _syncIntensity();
    _syncMomentSettings();
    unawaited(_start());
  }

  /// The open camera failed on its own: nothing can be shot with it.
  void _onCameraFailure(String message) {
    if (!host.mounted) return;
    log.error('camera', 'the camera failed while open: $message');
    _cameraReady = false;
    _showError(host.cameraErrorMessage);
  }

  void _onCameraOpened() {
    if (!host.mounted || camera.hasLiveFailure) return;
    _cameraReady = true;
    final hadError = _cameraErrorSet;
    _cameraErrorSet = false;
    if (hadError) host.notify();
    syncVolumeKeys();
  }

  void _syncSeedStyle() => ambient.setStyle(styles.style.id);

  void _syncIntensity() => ambient.setIntensity(settings.intensity);

  Future<void> _start() async {
    _syncAmbient();
    await styles.load();
    try {
      await camera.initialize();
      _onCameraOpened();
    } catch (error, stackTrace) {
      log.error('camera', 'the camera did not start', error, stackTrace);
      if (!host.mounted) return;
      _showError(host.cameraErrorMessage);
    }
  }

  /// Releases everything the controller owns.
  ///
  /// The screen keeps its own listeners and its animations.
  void dispose() {
    _volumeKeys.enabled = false;
    unawaited(_volumeSubscription?.cancel());
    if (_ownsVolumeKeys) _volumeKeys.dispose();
    settings.removeListener(syncVolumeKeys);
    camera.frame.removeListener(syncVolumeKeys);
    _momentSubscription?.cancel();
    unawaited(_failureSubscription?.cancel());
    unawaited(_liveOpenedSubscription?.cancel());
    styles.removeListener(_syncSeedStyle);
    settings.removeListener(_syncIntensity);
    settings.removeListener(_syncMomentSettings);
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _ambientRunning = false;
    clock.stop();
    _previewActivity.dispose();
    ambient.stop();
    unawaited(camera.dispose());
  }

  /// Tells the controller whether another route covers the viewfinder.
  void didChangeVisibility(bool visible) {
    // A capture opens the picture, which covers the viewfinder: the moment
    // mode stays armed so the next peak is caught too. Any other screen
    // means the user left the camera, so the mode stops.
    if (!visible && !_capturing) _disarmMoment(rebuild: false);
    // The countdown belongs to the person who is looking at the camera.
    if (!visible) cancelCountdown(rebuild: false);
    _routeVisible = visible;
    _syncAmbient();
    _syncClock();
    _syncCamera();
    syncVolumeKeys();
    _syncMomentArmed();
  }

  /// Tells the controller whether the app is in the foreground.
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _appActive = true;
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _appActive = false;
        break;
    }
    // The camera never takes a photo on its own while the app is in the
    // background.
    if (!_appActive) {
      _disarmMoment();
      cancelCountdown(rebuild: false);
    }
    _syncAmbient();
    _syncClock();
    _syncCamera();
    syncVolumeKeys();
    host.notify();
  }

  /// Tells the controller whether the preview can be drawn.
  ///
  /// The screen calls this while it builds, so the clock follows the
  /// availability of a renderer and a frame.
  void setPreviewReady(bool ready) {
    _previewReady = ready;
    _syncClock();
  }

  /// Whether the volume keys can take a photo right now.
  bool get canUseVolumeKeys =>
      host.mounted &&
      settings.volumeButtonsEnabled &&
      viewfinderActive &&
      !_capturing &&
      _cameraReady &&
      !_cameraErrorSet &&
      !camera.isRecoveringCapture &&
      camera.frame.value != null &&
      !camera.isPaused;

  /// Enables or disables the hardware shutter.
  void syncVolumeKeys() => _volumeKeys.enabled = canUseVolumeKeys;

  /// Starts or stops the camera.
  ///
  /// The stream of pictures only runs while the preview is on top of the
  /// navigator and the app is in the foreground: behind another route the
  /// frames would be converted and the light of the scene measured for
  /// nothing. The camera itself stays open, so coming back to the viewfinder
  /// does not wait for a new initialisation.
  void _syncCamera() {
    final shouldRun = viewfinderActive;
    unawaited(camera.setPaused(!shouldRun));
  }

  /// Starts or stops the ambient sensors.
  ///
  /// The microphone must never be open while the viewfinder is not visible, so
  /// the sensors only run when the screen is on top of the navigator and the
  /// app is in the foreground. Starting or stopping twice is harmless.
  void _syncAmbient() {
    final shouldRun = viewfinderActive;
    if (shouldRun == _ambientRunning) return;
    _ambientRunning = shouldRun;
    if (shouldRun) {
      ambient.start();
      return;
    }
    ambient.stop();
    _detector.reset();
    // The history of a moment that is already over would pollute the
    // snapshot of the next capture.
    ambient.clearHistory();
  }

  /// Starts or stops the clock of the animation.
  ///
  /// The clock only runs while the preview is drawn and the viewfinder is
  /// visible, so the still is drawn with the same time the preview was
  /// showing. Starting or stopping it twice is harmless.
  void _syncClock() {
    final shouldRun = _previewReady && viewfinderActive;
    _previewActivity.value = shouldRun;
    if (shouldRun || (_keepBurstClock && viewfinderActive)) {
      clock.start();
      return;
    }
    clock.stop();
  }

  /// Keeps the detector in sync with the settings.
  ///
  /// The switch of the settings can be changed while the viewfinder is
  /// behind another screen, so the value is read every time it changes.
  void _syncMomentSettings() {
    _detector.keepArmed = settings.momentKeepArmed;
  }

  /// Arms or disarms the moment mode.
  ///
  /// While it is armed the camera takes the photo by itself at the peak of
  /// the place, so the user does not have to press the shutter.
  void toggleMoment() {
    // The button is locked while the self-timer counts down.
    if (counting) return;
    final armed = !_momentArmed;
    if (armed) {
      _detector.arm();
    } else {
      _detector.disarm();
    }
    _syncMomentArmed();
    host.notify();
  }

  /// Keeps the indicator and its ticker in sync with the detector.
  void _syncMomentArmed() {
    _momentArmed = _detector.isArmed;
    host.syncMomentPulse(_momentArmed);
  }

  /// Stops waiting for a peak.
  ///
  /// The camera never takes a photo on its own while nobody is looking at
  /// it, so leaving the viewfinder or sending the app to the background
  /// disarms the moment mode.
  void _disarmMoment({bool rebuild = true}) {
    _detector.disarm();
    _syncMomentArmed();
    if (rebuild && host.mounted) host.notify();
  }

  /// Watches the place and takes the photo when there is a peak.
  ///
  /// The photo is taken exactly like the one of the shutter, so the flash,
  /// the haptic and the picture of the result are the same.
  void _onAmbientState(AmbientState state) {
    if (!_ambientRunning) return;
    if (!_detector.add(state)) return;
    if (!host.mounted) return;
    _syncMomentArmed();
    host.notify();
    unawaited(capturePhoto());
  }

  /// Flips the camera.
  Future<void> flip() async {
    if (_flipping) return;
    // The lens the countdown was going to shoot with is going away.
    cancelCountdown();
    _flipping = true;
    _cameraReady = false;
    syncVolumeKeys();
    try {
      await camera.flip();
      _onCameraOpened();
    } catch (error, stackTrace) {
      log.error('camera', 'the camera could not be flipped', error, stackTrace);
      if (!host.mounted) return;
      _showError(host.cameraErrorMessage);
    } finally {
      _flipping = false;
    }
  }

  /// Lights or turns off the torch.
  ///
  /// The torch is locked while a photo is being taken. It also goes out by
  /// itself whenever the camera is paused, flipped or closed.
  void toggleTorch() {
    if (_capturing || !viewfinderActive) return;
    unawaited(camera.setTorch(!camera.controls.value.torchOn));
  }

  /// Zooms to [zoom], inside the range of the camera.
  void setZoom(double zoom) => unawaited(camera.setZoom(zoom));

  /// The alternative to the pinch: jumps between 1× and 2×.
  void cycleZoom() => setZoom(camera.controls.value.nextQuickZoom);

  /// What the manual shutter does: the on-screen button and the volume keys.
  ///
  /// With the self-timer off it takes the photo at once. With the timer on it
  /// starts the countdown, and a second press during the countdown cancels it.
  /// The auto shot does not come through here, so the timer never delays it.
  void pressShutter() => _pressShutter(burst: false);

  void pressBurst() {
    if (burstEnabled) _pressShutter(burst: true);
  }

  void _pressShutter({required bool burst}) {
    if (counting) {
      cancelCountdown();
      return;
    }
    final seconds = settings.selfTimer.seconds;
    if (seconds <= 0) {
      unawaited(_capture(burst: burst));
      return;
    }
    _startCountdown(seconds, burst: burst);
  }

  void _startCountdown(int seconds, {required bool burst}) {
    if (_capturing ||
        _flipping ||
        camera.isRecoveringCapture ||
        !viewfinderActive) {
      return;
    }
    // Nothing about the photo is decided here: the animation time, the
    // ambient snapshot, the zoom and the torch are all read when the countdown
    // ends, in [capturePhoto], exactly as for a shutter without timer.
    _countdownTotal = seconds;
    _countdownRemaining = seconds;
    _countdownBurst = burst;
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), _onCountdown);
    unawaited(_tick());
    host.notify();
  }

  void _onCountdown(Timer timer) => advanceCountdown(timer.tick);

  /// Moves the countdown to [elapsed] whole seconds after it started.
  ///
  /// The seconds come from the ticks of the timer, which count the periods
  /// that went by even when the isolate was too busy to deliver some of the
  /// callbacks, so the photo is taken when it is due and exactly once.
  @visibleForTesting
  void advanceCountdown(int elapsed) {
    if (!counting) return;
    // The route changes before the controller hears about it, so it is asked
    // again here, as the volume keys do: a screen that opened just before the
    // end must not get a photo.
    if (!host.mounted || !viewfinderActive || !host.routeIsCurrent) {
      cancelCountdown(rebuild: false);
      return;
    }
    final remaining = _countdownTotal - elapsed;
    if (remaining > 0) {
      if (remaining == _countdownRemaining) return;
      _countdownRemaining = remaining;
      unawaited(_tick());
      host.notify();
      return;
    }
    final burst = _countdownBurst;
    cancelCountdown(rebuild: false);
    unawaited(_capture(burst: burst));
  }

  /// Stops the countdown without taking a photo.
  ///
  /// A countdown that is not running is left alone, so the callers do not have
  /// to check.
  void cancelCountdown({bool rebuild = true}) {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (_countdownRemaining == null) return;
    _countdownRemaining = null;
    _countdownTotal = 0;
    _countdownBurst = false;
    if (rebuild && host.mounted) host.notify();
  }

  /// The small tick of every second of the countdown.
  Future<void> _tick() async {
    try {
      await HapticFeedback.selectionClick();
    } catch (error) {
      log.warning('capture', 'the haptic feedback did not work: $error');
    }
  }

  /// Takes a picture and opens it in the result screen.
  Future<void> capturePhoto() => _capture(burst: false);

  Future<void> _capture({required bool burst}) async {
    if (_capturing ||
        _flipping ||
        counting ||
        camera.isRecoveringCapture ||
        !viewfinderActive) {
      return;
    }
    _capturing = true;
    try {
      _captureFailed = false;
      host.notify();
      syncVolumeKeys();
      capture.reset();
      // The shot is confirmed with a short flash and a tap in the hand.
      host.flashCapture();
      unawaited(_haptic());
      if (burst) {
        await _captureBurst();
        return;
      }
      final frozen = _freezeShot();
      final still = await camera.captureStill(deferDecode: true);
      if (still == null) {
        throw StateError('The camera did not return a picture');
      }
      final snapshot = _photoSnapshot(still, frozen);

      final source = still.source;
      if (source != null) {
        final exportContext = await frozen.context;
        if (!host.mounted) return;
        await host.pushResult(
          _sourceResult(still, frozen, snapshot, exportContext),
        );
        return;
      }

      final renderStart = DateTime.now().millisecondsSinceEpoch;
      final ui.Image rendered;
      try {
        rendered = await styles.renderStill(
          still.image,
          ambient: snapshot,
          time: frozen.time,
          maxSide: settings.exportQuality == ExportQuality.standard
              ? 2048
              : 4096,
          style: frozen.style,
        );
      } finally {
        // The picture of the camera belongs to the capture, not to the
        // renderer.
        still.image.dispose();
      }
      capture.update(
        renderMs: (DateTime.now().millisecondsSinceEpoch - renderStart)
            .toDouble(),
      );

      final exportContext = await frozen.context;
      if (!host.mounted) {
        rendered.dispose();
        return;
      }
      await host.pushResult(
        CaptureResult(
          rendered: rendered,
          ambient: snapshot,
          context: exportContext,
          styleId: frozen.style.id,
        ),
      );
    } catch (error, stackTrace) {
      if (error is CameraException &&
          error.code == CameraService.captureInterruptedCode) {
        return;
      }
      log.error('capture', 'the capture failed', error, stackTrace);
      _captureFailed = true;
    } finally {
      _capturing = false;
      if (host.mounted) {
        host.notify();
        syncVolumeKeys();
      }
    }
  }

  _FrozenShot _freezeShot() => (
    time: animationTime,
    // The preview keeps its renderer while another style loads.
    style: styles.renderer?.style ?? styles.style,
    context: settings.contextLineEnabled
        ? contextSensors.sample(dateTime: DateTime.now())
        : Future<ExportContext?>.value(),
    ambient: ambient.snapshot(const Duration(milliseconds: 1500)),
  );

  AmbientState _photoSnapshot(StillCapture still, _FrozenShot frozen) {
    final transform = still.transform;
    final snapshot = frozen.ambient.forPhotoTurns(
      transform?.quarterTurns ?? 0,
      mirrorX: transform?.mirrorPreview ?? false,
    );
    capture.update(
      ambient: snapshot,
      takeMs: still.timings.takeMs,
      decodeMs: still.timings.decodeMs,
      animationTime: frozen.time,
    );
    return snapshot;
  }

  CaptureResult _sourceResult(
    StillCapture still,
    _FrozenShot frozen,
    AmbientState snapshot,
    ExportContext? context,
  ) => CaptureResult.source(
    source: still.source!,
    quality: settings.exportQuality,
    render: (image, maxSide) => styles.renderStill(
      image,
      ambient: snapshot,
      time: frozen.time,
      maxSide: maxSide,
      style: frozen.style,
    ),
    ambient: snapshot,
    time: frozen.time,
    context: context,
    styleId: frozen.style.id,
  );

  Future<void> _captureBurst() async {
    final cache = _burstCache();
    // Keep advancing the preview time between exposures while the live
    // stream is temporarily stopped.
    _keepBurstClock = _previewReady;
    try {
      final burst = await camera.captureBurst(
        cache: cache,
        freeze: _freezeBurstShot,
      );
      if (!host.mounted || !viewfinderActive || !host.routeIsCurrent) return;
      _captureFailed = burst.timedOut;
      final results = <CaptureResult>[];
      for (final frame in burst.frames) {
        results.add(
          _sourceResult(
            frame.still,
            frame.frozen,
            _photoSnapshot(frame.still, frame.frozen),
            await frame.frozen.context,
          ),
        );
      }
      if (host.mounted && viewfinderActive && host.routeIsCurrent) {
        await host.pushBurstResult(results, incomplete: burst.timedOut);
      }
    } finally {
      _keepBurstClock = false;
      _burstShot = 0;
      if (host.mounted) _syncClock();
      await cache.dispose();
    }
  }

  /// [_freezeShot] for one frame of a burst, which also tells the screen which
  /// shot is being taken. The first shot was already confirmed by [_capture].
  _FrozenShot _freezeBurstShot() {
    final shot = ++_burstShot;
    if (host.mounted) {
      if (shot > 1) host.flashCapture();
      host.notify();
    }
    return _freezeShot();
  }

  /// The tap in the hand that confirms the shot.
  ///
  /// The tap is a nicety: a phone without a motor must not break the
  /// capture, so a failure is only written in the log.
  Future<void> _haptic() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (error) {
      log.warning('capture', 'the haptic feedback did not work: $error');
    }
  }

  void _showError(String message) {
    cancelCountdown(rebuild: false);
    _cameraErrorSet = true;
    _cameraError = message;
    host.notify();
    syncVolumeKeys();
  }
}
