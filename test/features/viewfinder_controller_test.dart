import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_controller.dart';
import 'package:sonoglitch/ambient/clock.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/ambient/motion_service.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/signature/scene_signature.dart';
import 'package:sonoglitch/ambient/signature/signature_signals.dart';
import 'package:sonoglitch/ambient/spectrum_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';
import 'package:sonoglitch/camera/burst_cache.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/camera/oriented_still.dart';
import 'package:sonoglitch/camera/still_source.dart';
import 'package:sonoglitch/camera/volume_keys.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/animation_clock.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/settings/self_timer.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_controller.dart';

import '../support/fakes.dart';

/// A screen that only records what the controller asks of it.
class _Host implements ViewfinderHost {
  bool isMounted = true;
  bool isCurrent = true;
  int notifications = 0;
  int flashes = 0;
  bool? pulseArmed;
  final results = <CaptureResult>[];
  final burst = Completer<List<CaptureResult>>();
  final closeBurst = Completer<void>();
  bool? incompleteBurst;
  VoidCallback? onNotify;

  @override
  bool get mounted => isMounted;

  @override
  bool get routeIsCurrent => isCurrent;

  @override
  String get cameraErrorMessage => 'The camera could not be started.';

  @override
  void notify() {
    notifications++;
    onNotify?.call();
  }

  @override
  void flashCapture() => flashes++;

  @override
  void syncMomentPulse(bool armed) => pulseArmed = armed;

  @override
  Future<void> pushResult(CaptureResult result) async => results.add(result);

  @override
  Future<void> pushBurstResult(
    List<CaptureResult> results, {
    required bool incomplete,
  }) {
    incompleteBurst = incomplete;
    burst.complete(results);
    return closeBurst.future;
  }
}

class _BurstDevice extends FakeCameraDevice {
  _BurstDevice(this.take, {super.openGate, this.closeGate});

  final Future<String> Function(int) take;
  final Completer<void>? closeGate;
  int shots = 0;

  @override
  Future<String> takePicture() => take(shots++);

  @override
  Future<void> dispose() async {
    await super.dispose();
    await closeGate?.future;
  }
}

enum _BurstStall { liveTeardown, burstDisposal, liveReopen }

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DebugLog log;
  late FakeCameraService camera;
  late CameraService service;
  late FakeStyleController styles;
  late AmbientController ambient;
  late AppSettings settings;
  late CaptureMetrics metrics;
  late FakeAnimationClock clock;
  late _Host host;
  late ViewfinderController controller;
  var disposed = false;

  /// Releases the controller inside the test body: the ambient pipeline keeps
  /// a periodic timer and the widget tester refuses to end with one pending.
  void releaseAll() {
    if (disposed) return;
    disposed = true;
    controller.dispose();
    settings.dispose();
    ambient.dispose();
    styles.dispose();
  }

  Future<void> build(
    WidgetTester? tester, {
    CameraService Function(LightService, DebugLog)? cameraFactory,
    BurstCache Function()? burstCache,
    bool burstEnabled = true,
    int Function()? ambientClock,
  }) async {
    disposed = false;
    log = DebugLog();
    final light = LightService(ambientLight: FakeAmbientLightSource());
    service =
        cameraFactory?.call(light, log) ??
        (camera = FakeCameraService(light: light, log: log));
    styles = FakeStyleController(log: log);
    ambient = AmbientController(
      spectrum: SpectrumService(source: const NoopSpectrumSource()),
      noise: NoiseService(decibelStream: const Stream<double>.empty()),
      motion: MotionService(
        samples: const Stream<AccelSample>.empty(),
        gyroSamples: const Stream<AccelSample>.empty(),
        gravitySamples: const Stream<AccelSample>.empty(),
        clock: ambientClock ?? stopwatchClock,
      ),
      light: light,
      clock: ambientClock ?? stopwatchClock,
      signals: SignatureSignals(
        gravity: () => null,
        magnetometer: () => const Stream.empty(),
        clock: ambientClock ?? stopwatchClock,
      ),
    );
    settings = AppSettings(store: InMemoryPreferencesStore());
    await settings.load();
    metrics = CaptureMetrics();
    clock = FakeAnimationClock();
    host = _Host();
    controller = ViewfinderController(
      camera: service,
      ambient: ambient,
      styles: styles,
      settings: settings,
      capture: metrics,
      log: log,
      host: host,
      clock: clock,
      volumeKeys: const NoopVolumeKeys(),
      burstCache: burstCache,
      burstEnabled: burstEnabled,
    );
    final opened = tester == null ? service.liveOpened.first : null;
    controller.initialize();
    if (tester == null) {
      await opened!.timeout(const Duration(seconds: 5));
    } else {
      await tester.pump();
    }
  }

  tearDown(releaseAll);

  Future<List<ResolutionPreset>> buildBurst(
    WidgetTester? tester,
    _BurstDevice device, {
    Directory? directory,
    bool enabled = true,
    _BurstDevice? nextDevice,
    List<FakeCameraDevice> liveDevices = const [],
    int sensorOrientation = 0,
    int Function()? ambientClock,
  }) async {
    final presets = <ResolutionPreset>[];
    final live = liveDevices.iterator;
    await build(
      tester,
      burstEnabled: enabled,
      ambientClock: ambientClock,
      burstCache: directory == null
          ? null
          : () => BurstCache(directory: () async => directory),
      cameraFactory: (light, log) => CameraService(
        light: light,
        log: log,
        lister: () async => [
          CameraDescription(
            name: 'back',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: sensorOrientation,
          ),
        ],
        deviceFactory: (_, preset) {
          presets.add(preset);
          if (preset != ResolutionPreset.max) {
            return live.moveNext() ? live.current : FakeCameraDevice();
          }
          return device.closings == 0 ? device : nextDevice ?? device;
        },
      ),
    );
    return presets;
  }

  Future<void> pumpFileWork(WidgetTester tester, bool Function() done) async {
    for (var attempt = 0; attempt < 100 && !done(); attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  Future<Uint8List> pictureBytes() async {
    final image = await buildTestImage(width: 8, height: 6);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  }

  for (final partial in [false, true]) {
    test(partial ? 'keeps the successful frames when one shutter fails' : 'counts down, freezes four frames, and clears them after the result', () async {
      final directory = Directory.systemTemp.createTempSync(
        'sonoglitch_burst_test_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final image = await buildTestImage(width: 8, height: 6);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final bytes = data!.buffer.asUint8List();
      final device = _BurstDevice((index) async {
        clock.advance(const Duration(milliseconds: 100));
        if (partial && index == 1) throw StateError('shutter failed');
        return (File(
          '${directory.path}/camera_$index.png',
        )..writeAsBytesSync(bytes)).path;
      });
      final presets = await buildBurst(null, device, directory: directory);
      controller.setPreviewReady(true);
      if (!partial) await settings.setSelfTimer(SelfTimer.threeSeconds);

      try {
        controller.pressBurst();
        if (!partial) {
          expect(controller.countdownRemaining, 3);
          controller.advanceCountdown(2);
          expect(device.shots, 0);
          clock.advance(const Duration(seconds: 3));
          controller.advanceCountdown(3);
        }
        final frames = await host.burst.future.timeout(
          const Duration(seconds: 5),
        );
        expect(
          frames.map((frame) => frame.time),
          partial ? [0, .2, .3] : [3, 3.1, 3.2, 3.3],
        );
        expect(
          frames.map((frame) => frame.ambient.identity).toSet(),
          hasLength(frames.length),
        );
        expect(frames, hasLength(partial ? 3 : 4));
        expect(device.shots, 4);
        expect(device.closings, 1);
        expect(presets, [presets.first, ResolutionPreset.max, presets.first]);
        expect(controller.captureFailed, isFalse);
        for (final frame in frames) {
          final source = (frame.source! as OrientedStill).source as FileStill;
          expect(source.file.existsSync(), isTrue);
        }
        expect(directory.listSync(), hasLength(frames.length));

        final finished = Completer<void>();
        host.onNotify = () {
          if (!controller.capturing && !finished.isCompleted) {
            finished.complete();
          }
        };
        host.closeBurst.complete();
        await finished.future.timeout(const Duration(seconds: 5));
        expect(directory.listSync(), isEmpty);
      } finally {
        if (!host.closeBurst.isCompleted) host.closeBurst.complete();
        releaseAll();
      }
    });
  }

  test(
    'counts the shots of a burst and flashes for each one after the first',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'sonoglitch_burst_test_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = await pictureBytes();
      final seen = <int>[];
      final device = _BurstDevice((index) async {
        // The shot is counted before the camera is asked for the picture.
        seen.add(controller.burstShot);
        clock.advance(const Duration(milliseconds: 100));
        return (File(
          '${directory.path}/camera_$index.png',
        )..writeAsBytesSync(bytes)).path;
      });
      await buildBurst(null, device, directory: directory);
      controller.setPreviewReady(true);
      expect(controller.burstShot, 0);

      try {
        controller.pressBurst();
        await host.burst.future.timeout(const Duration(seconds: 5));
        expect(seen, [1, 2, 3, 4]);
        expect(controller.burstShot, 4);
        // One flash when the shutter is pressed, then one for each later shot.
        expect(host.flashes, 4);

        final finished = Completer<void>();
        host.onNotify = () {
          if (!controller.capturing && !finished.isCompleted) {
            finished.complete();
          }
        };
        host.closeBurst.complete();
        await finished.future.timeout(const Duration(seconds: 5));
        expect(controller.burstShot, 0);
      } finally {
        if (!host.closeBurst.isCompleted) host.closeBurst.complete();
        releaseAll();
      }
    },
  );

  testWidgets('a stalled burst fails at one overall deadline and recovers', (
    tester,
  ) async {
    final stalled = Completer<String>();
    final device = _BurstDevice((_) => stalled.future);
    final presets = await buildBurst(tester, device);
    controller.pressBurst();
    await tester.pump();
    expect(device.shots, 1);

    await tester.pump(const Duration(seconds: 29));
    expect(controller.capturing, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.capturing, isFalse);
    expect(controller.captureFailed, isTrue);
    expect(host.burst.isCompleted, isFalse);
    expect(device.closings, 1);
    expect(presets, [presets.first, ResolutionPreset.max, presets.first]);

    stalled.completeError(StateError('late native failure'));
    await tester.pump();
    releaseAll();
  });

  testWidgets('stalled max setup releases the queue before it completes', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('burst_recovery_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final bytes = (await tester.runAsync(pictureBytes))!;
    final open = Completer<void>();
    final stalled = _BurstDevice(
      (_) => throw StateError('stalled camera must never take a photo'),
      openGate: open,
    );
    final next = _BurstDevice(
      (index) async => (File(
        '${directory.path}/picture_$index.png',
      )..writeAsBytesSync(bytes)).path,
    );
    final presets = await buildBurst(
      tester,
      stalled,
      nextDevice: next,
      directory: directory,
    );
    controller.pressBurst();
    await tester.pump();
    expect(presets, hasLength(2));
    await tester.pump(CameraService.burstTimeout);
    expect(open.isCompleted, isFalse);
    expect(stalled.closings, 1);
    expect(controller.capturing, isFalse);
    expect(controller.captureFailed, isTrue);
    expect(service.isRecoveringCapture, isFalse);

    controller.pressBurst();
    await pumpFileWork(tester, () => host.burst.isCompleted);
    expect(await host.burst.future, hasLength(CameraService.burstLength));
    expect(controller.captureFailed, isFalse);
    expect(next.shots, CameraService.burstLength);
    expect(presets, [
      presets.first,
      ResolutionPreset.max,
      presets.first,
      ResolutionPreset.max,
      presets.first,
    ]);
    open.complete();
    await tester.pump();
    expect(stalled.shots, 0);
    host.closeBurst.complete();
    await pumpFileWork(tester, () => !controller.capturing);
    releaseAll();
  });

  for (final stall in _BurstStall.values) {
    testWidgets('burst recovers from stalled ${stall.name}', (tester) async {
      final directory = Directory.systemTemp.createTempSync('burst_cleanup_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = (await tester.runAsync(pictureBytes))!;
      final gate = Completer<void>();
      Future<String> take(int index) async => (File(
        '${directory.path}/picture_$index.png',
      )..writeAsBytesSync(bytes)).path;
      final initial = _BurstDevice(
        (_) => throw StateError('unexpected live shutter'),
        closeGate: stall == _BurstStall.liveTeardown ? gate : null,
      );
      final burst = _BurstDevice(
        take,
        closeGate: stall == _BurstStall.burstDisposal ? gate : null,
      );
      final stalledLive = FakeCameraDevice(openGate: gate);
      final recovered = FakeCameraDevice();
      await buildBurst(
        tester,
        burst,
        directory: directory,
        nextDevice: _BurstDevice(take),
        liveDevices: [
          initial,
          if (stall == _BurstStall.liveReopen) stalledLive,
          recovered,
        ],
      );

      controller.pressBurst();
      await pumpFileWork(
        tester,
        () => stall == _BurstStall.liveTeardown
            ? initial.closings == 1
            : burst.closings == 1,
      );
      expect(controller.capturing, isTrue);
      expect(host.burst.isCompleted, isFalse);
      await tester.pump(CameraService.burstTimeout);
      expect(gate.isCompleted, isFalse);
      expect(recovered.isStreamingImages, isTrue);
      expect(service.isRecoveringCapture, isFalse);

      if (stall == _BurstStall.liveTeardown) {
        expect(controller.captureFailed, isTrue);
        expect(burst.shots, 0);
      } else {
        expect(host.burst.isCompleted, isTrue);
        expect(await host.burst.future, hasLength(CameraService.burstLength));
        expect(host.incompleteBurst, isFalse);
        host.closeBurst.complete();
      }
      await pumpFileWork(tester, () => !controller.capturing);
      await service.setPaused(true);
      await service.setPaused(false);
      final capture = controller.capturePhoto();
      await pumpFileWork(tester, () => host.results.isNotEmpty);
      await capture;
      expect(controller.captureFailed, isFalse);
      expect(gate.isCompleted, isFalse);

      gate.complete();
      await tester.pump();
      if (stall == _BurstStall.liveReopen) {
        expect(stalledLive.closings, 1);
        expect(stalledLive.starts, 0);
      }
      expect(service.isStreaming, isTrue);
      releaseAll();
    });
  }

  for (final pause in [false, true]) {
    testWidgets(
      pause
          ? 'pause aborts the second shutter and releases the torch'
          : 'deadline delivers completed frames with an incomplete notice',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync('burst_stop_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final bytes = (await tester.runAsync(pictureBytes))!;
        final first = File('${directory.path}/first.png')
          ..writeAsBytesSync(bytes);
        final pending = Completer<String>();
        final device = _BurstDevice(
          (index) => index == 0 ? Future.value(first.path) : pending.future,
        );
        final presets = await buildBurst(tester, device, directory: directory);
        if (pause) await service.setTorch(true);
        controller.pressBurst();
        await tester.pump();
        if (pause) await tester.pump(CameraService.framingSettle);
        await pumpFileWork(tester, () => device.shots == 2);
        expect(directory.listSync(), hasLength(1));

        if (pause) {
          expect(device.torchLit, isTrue);
          controller.didChangeAppLifecycleState(AppLifecycleState.paused);
          await tester.pump();
          expect(device.torchLit, isFalse);
          expect(device.closings, 1);
          expect(presets, hasLength(2));
          controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
          await tester.pump();
          await pumpFileWork(tester, () => !controller.capturing);
          expect(host.burst.isCompleted, isFalse);
          expect(controller.captureFailed, isFalse);
          expect(directory.listSync(), isEmpty);
        } else {
          await tester.pump(CameraService.burstTimeout);
          expect(controller.captureFailed, isTrue);
          expect(host.incompleteBurst, isTrue);
          final frames = await host.burst.future;
          expect(frames, hasLength(1));
          expect(directory.listSync(), hasLength(1));
          host.closeBurst.complete();
          await pumpFileWork(tester, () => !controller.capturing);
        }
        expect(presets, [presets.first, ResolutionPreset.max, presets.first]);
        final late = File('${directory.path}/late.png')
          ..writeAsBytesSync(bytes);
        pending.complete(late.path);
        await pumpFileWork(tester, () => !late.existsSync());
        expect(directory.listSync(), isEmpty);
        releaseAll();
      },
    );
  }

  test(
    'burst freezes fresh scene values and lets them expire per shot',
    () async {
      final directory = Directory.systemTemp.createTempSync('burst_signals_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = await pictureBytes();
      var now = 0;
      var staleMotion = 0.0;
      await buildBurst(
        null,
        _BurstDevice((index) async {
          if (index == 1) {
            now += const Duration(seconds: 2).inMicroseconds;
            staleMotion = ambient.motion.sceneLevel;
            ambient.tick();
          }
          return (File(
            '${directory.path}/camera_$index.png',
          )..writeAsBytesSync(bytes)).path;
        }),
        directory: directory,
        sensorOrientation: 90,
        ambientClock: () => now,
      );
      const reading = SceneColorReading(allowance: .65);
      ambient.signals.addScene(reading);
      now += 500000;
      ambient.signals.addScene(reading);
      final fresh = ambient.signals.moodLanes().chromaAllowance;
      expect(fresh, lessThan(1));
      for (var frame = 0; frame < 2; frame++) {
        ambient.motion.addSceneFrame(
          Uint8List.fromList([
            for (var y = 0; y < 24; y++)
              for (var x = 0; x < 32; x++) ...[
                for (var channel = 0; channel < 3; channel++)
                  30 + (((x - frame * 2) * 17 + y * 31) % 180),
                255,
              ],
          ]),
          32,
          24,
        );
        if (frame == 0) now += 60000;
      }
      ambient.clearHistory();
      ambient.tick();
      final freshMotion = ambient.motion.sceneLevel;
      expect(freshMotion, greaterThan(0));
      try {
        controller.pressBurst();
        final frames = await host.burst.future.timeout(
          const Duration(seconds: 5),
        );
        expect(frames.map((frame) => frame.ambient.signature.chromaAllowance), [
          fresh,
          fresh,
          1,
          1,
        ]);
        expect(staleMotion, lessThan(freshMotion));
        expect(frames.map((frame) => frame.ambient.sceneMotion), [
          freshMotion,
          freshMotion,
          staleMotion,
          staleMotion,
        ]);
        final file =
            ((frames.first.source! as OrientedStill).source as FileStill).file;
        final source = frames.first.source!;
        expect((source.width, source.height), (6, 8));
        final width = source.width ~/ 2;
        final height = source.height ~/ 2;
        final decoded = await source.decode(width, height);
        expect((decoded.width, decoded.height), (width, height));
        decoded.dispose();
        file.writeAsBytesSync([1, 2, 3]);
        await expectLater(
          source.decode(width, height),
          throwsA(isA<Exception>()),
        );
      } finally {
        final finished = Completer<void>();
        host.onNotify = () {
          if (!controller.capturing && !finished.isCompleted) {
            finished.complete();
          }
        };
        host.closeBurst.complete();
        if (controller.capturing) {
          await finished.future.timeout(const Duration(seconds: 5));
        }
        releaseAll();
      }
    },
  );

  testWidgets('the disabled burst starts neither a countdown nor a capture', (
    tester,
  ) async {
    final device = _BurstDevice((_) => throw StateError('unexpected shutter'));
    final presets = await buildBurst(tester, device, enabled: false);
    await settings.setSelfTimer(SelfTimer.threeSeconds);
    controller.pressBurst();
    await tester.pump(const Duration(seconds: 31));
    expect(controller.counting, isFalse);
    expect(controller.capturing, isFalse);
    expect(device.shots, 0);
    expect(presets, hasLength(1));
    expect(host.burst.isCompleted, isFalse);
    releaseAll();
  });

  testWidgets('a shot freezes the time and opens the result', (tester) async {
    await build(tester);
    final preview = (await tester.runAsync(buildTestImage))!;
    final still = (await tester.runAsync(buildTestImage))!;
    final rendered = (await tester.runAsync(buildTestImage))!;
    addTearDown(rendered.dispose);
    styles.still = rendered;
    camera.publishFrame(preview);

    // The preview is drawn: the clock runs with the animation.
    controller.setPreviewReady(true);
    clock.advance(const Duration(milliseconds: 500));
    final shutterTime = clock.elapsedSeconds;
    camera.still = still;

    await controller.capturePhoto();

    expect(camera.captures, 1);
    expect(styles.times, hasLength(1));
    expect(
      styles.times.single,
      closeTo(shutterTime, 1e-9),
      reason: 'The still is drawn with the time of the preview',
    );
    expect(host.flashes, 1);
    expect(host.results, hasLength(1));
    expect(host.results.single.rendered, same(rendered));
    expect(host.results.single.styleId, styles.style.id);
    expect(metrics.value.animationTime, closeTo(shutterTime, 1e-9));
    expect(controller.capturing, isFalse);
    expect(controller.cameraError, isNull);
    releaseAll();
  });

  Future<void> armShot(WidgetTester tester) async {
    final still = (await tester.runAsync(buildTestImage))!;
    final rendered = (await tester.runAsync(buildTestImage))!;
    addTearDown(rendered.dispose);
    styles.still = rendered;
    camera.still = still;
  }

  testWidgets('a countdown whose ticks were skipped fires once, when due', (
    tester,
  ) async {
    await build(tester);
    await armShot(tester);
    await settings.setSelfTimer(SelfTimer.threeSeconds);

    controller.pressShutter();
    expect(controller.countdownRemaining, 3);
    controller.advanceCountdown(1);
    expect(controller.countdownRemaining, 2);
    // The isolate was busy: the ticks of 2 and 3 seconds were never
    // delivered, and the next one that arrives is already late.
    controller.advanceCountdown(5);
    await tester.pump();

    expect(controller.counting, isFalse);
    expect(camera.captures, 1);
    // A callback that arrives after the shot changes nothing.
    controller.advanceCountdown(6);
    await tester.pump();
    expect(camera.captures, 1);
    expect(host.results, hasLength(1));
    releaseAll();
  });

  testWidgets('a late first tick shows the seconds that are really left', (
    tester,
  ) async {
    await build(tester);
    await settings.setSelfTimer(SelfTimer.tenSeconds);
    controller.pressShutter();
    controller.advanceCountdown(4);
    expect(controller.countdownRemaining, 6);
    controller.advanceCountdown(4);
    expect(controller.countdownRemaining, 6);
    controller.cancelCountdown();
    expect(camera.captures, 0);
    releaseAll();
  });

  testWidgets('the shutter does not start a countdown while a photo is being '
      'taken', (tester) async {
    await build(tester);
    await armShot(tester);
    final gate = Completer<void>();
    camera.captureGate = gate;
    final shot = controller.capturePhoto();
    await tester.pump();
    expect(controller.capturing, isTrue);

    await settings.setSelfTimer(SelfTimer.threeSeconds);
    controller.pressShutter();
    expect(controller.counting, isFalse);
    controller.pressShutter();
    expect(camera.captures, 1);

    gate.complete();
    await shot;
    await tester.pump(const Duration(seconds: 5));
    expect(camera.captures, 1);
    releaseAll();
  });

  testWidgets('the countdown ends when the route is no longer the current '
      'one', (tester) async {
    await build(tester);
    await settings.setSelfTimer(SelfTimer.threeSeconds);
    controller.pressShutter();
    host.isCurrent = false;
    controller.advanceCountdown(3);
    expect(controller.counting, isFalse);
    expect(camera.captures, 0);
    releaseAll();
  });

  testWidgets('a capture without a picture leaves auto shot available', (
    tester,
  ) async {
    await build(tester);
    camera.still = null;

    await controller.capturePhoto();

    expect(camera.captures, 1);
    expect(host.results, isEmpty);
    expect(controller.captureFailed, isTrue);
    expect(controller.cameraError, isNull);
    expect(controller.canFireMoment, isTrue);
    expect(controller.capturing, isFalse);
    releaseAll();
  });

  testWidgets('the clock only runs while the preview is visible', (
    tester,
  ) async {
    await build(tester);
    expect(clock.isRunning, isFalse);

    controller.setPreviewReady(true);
    expect(clock.isRunning, isTrue);
    expect(controller.previewActivity.value, isTrue);

    controller.didChangeVisibility(false);
    expect(clock.isRunning, isFalse);
    expect(controller.previewActivity.value, isFalse);

    controller.didChangeVisibility(true);
    expect(clock.isRunning, isTrue);

    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(clock.isRunning, isFalse);
    expect(controller.viewfinderActive, isFalse);

    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(clock.isRunning, isTrue);
    releaseAll();
  });

  testWidgets('the moment mode arms and disarms with its toggle', (
    tester,
  ) async {
    await build(tester);
    expect(controller.momentArmed, isFalse);

    controller.toggleMoment();
    expect(controller.momentArmed, isTrue);
    expect(host.pulseArmed, isTrue);

    controller.toggleMoment();
    expect(controller.momentArmed, isFalse);
    expect(host.pulseArmed, isFalse);
    releaseAll();
  });
}
