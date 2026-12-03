import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/clock.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/camera/camera_controls.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/camera/volume_keys.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/animation_clock.dart';
import 'package:sonoglitch/effects/effect_renderer.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/settings/self_timer.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_diagnostics.dart';
import 'package:sonoglitch/theme/fringe.dart';

import '../support/browsing_fakes.dart';
import '../support/fakes.dart';
import '../support/harness.dart';

const _both = CameraControls(torchAvailable: true, range: ZoomRange(1, 8));
const _back = CameraDescription(
  name: 'back',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 0,
);

final _timer = find.byKey(const ValueKey('vf-timer'));
final _shutter = find.byKey(const ValueKey('vf-shutter'));
final _countdown = find.byKey(const ValueKey('vf-countdown'));
final _digits = find.byKey(const ValueKey('vf-countdown-digits'));
final _autoShot = find.byKey(const ValueKey('vf-auto-shot'));

const _momentTooltip =
    'Auto shot: takes the photo on a loud sound or sudden move';

class _VolumeKeys implements VolumeKeys {
  final controller = StreamController<void>.broadcast(sync: true);
  @override
  bool enabled = false;
  @override
  Stream<void> get presses => controller.stream;

  void press() => controller.add(null);
  @override
  void dispose() => unawaited(controller.close());
}

class _SlowClosingCamera extends FakeCameraDevice {
  _SlowClosingCamera({
    required this.closeGate,
    required super.pictureGate,
    super.picturePath,
  });

  final Completer<void> closeGate;

  @override
  Future<void> dispose() async {
    await super.dispose();
    await closeGate.future;
  }
}

/// A clock that follows the fake time of the widget tester.
Clock _fakeClock(WidgetTester tester) =>
    () => tester.binding.clock.now().microsecondsSinceEpoch;

Future<AppSettings> _settings(
  SelfTimer timer, {
  InMemoryPreferencesStore? store,
}) async {
  final settings = AppSettings(store: store ?? InMemoryPreferencesStore());
  await settings.load();
  await settings.setSelfTimer(timer);
  return settings;
}

/// Shows the viewfinder with a still to take and a frame to look at.
Future<ViewfinderHarness> _pump(
  WidgetTester tester, {
  SelfTimer timer = SelfTimer.threeSeconds,
  VolumeKeys volumeKeys = const NoopVolumeKeys(),
  AnimationClock? animationClock,
  Clock? ambientClock,
  MediaQueryData? mediaQuery,
  Locale? locale,
  CameraControls? controls,
  FakeStyleController? styles,
  bool arm = false,
}) async {
  final harness = await pumpViewfinder(
    tester,
    settings: await _settings(timer),
    styles: styles ?? FakeStyleController(log: DebugLog()),
    volumeKeys: volumeKeys,
    animationClock: animationClock,
    ambientClock: ambientClock,
    mediaQuery: mediaQuery,
    locale: locale,
  );
  final frame = (await tester.runAsync(buildTestImage))!;
  harness.fakeCamera.publishFrame(frame);
  if (arm) await _arm(tester, harness);
  if (controls != null) harness.fakeCamera.publishControls(controls);
  await tester.pump();
  return harness;
}

/// The digit of the countdown, whatever the fringe is doing around it.
String _shown(WidgetTester tester) => tester.widget<FringeText>(_digits).text;

/// Gives the camera the pictures of a shot that succeeds.
///
/// Only the tests that take a photo ask for them: the still belongs to the
/// capture, which disposes it, and the rendered picture belongs to the test.
Future<void> _arm(WidgetTester tester, ViewfinderHarness harness) async {
  final styles = harness.styles as FakeStyleController;
  final still = (await tester.runAsync(buildTestImage))!;
  final rendered = (await tester.runAsync(buildTestImage))!;
  addTearDown(rendered.dispose);
  styles.still = rendered;
  harness.fakeCamera.still = still;
}

Future<void> _second(WidgetTester tester, [int count = 1]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  group('the button', () {
    testWidgets('cycles off, 3 s, 10 s, off and remembers the choice', (
      tester,
    ) async {
      final store = InMemoryPreferencesStore();
      final settings = AppSettings(store: store);
      await settings.load();
      expect(settings.selfTimer, SelfTimer.off, reason: 'off by default');
      final harness = await pumpViewfinder(tester, settings: settings);
      expect(_timer, findsOneWidget);
      expect(find.text('0s'), findsOneWidget);
      expect(
        find.descendant(
          of: _timer,
          matching: find.byIcon(Icons.timer_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(_timer);
      await tester.pump();
      expect(harness.settings.selfTimer, SelfTimer.threeSeconds);
      expect(find.text('3s'), findsOneWidget);

      await tester.tap(_timer);
      await tester.pump();
      expect(harness.settings.selfTimer, SelfTimer.tenSeconds);
      expect(find.text('10s'), findsOneWidget);

      // Another run of the app reads what was left.
      final next = AppSettings(store: store);
      await next.load();
      expect(next.selfTimer, SelfTimer.tenSeconds);

      await tester.tap(_timer);
      await tester.pump();
      expect(harness.settings.selfTimer, SelfTimer.off);
      expect(find.text('0s'), findsOneWidget);
      final off = AppSettings(store: store);
      await off.load();
      expect(off.selfTimer, SelfTimer.off);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('an unknown stored value means off', (tester) async {
      final store = InMemoryPreferencesStore();
      await store.setString(AppSettings.selfTimerKey, 'forever');
      final settings = AppSettings(store: store);
      await settings.load();
      expect(settings.selfTimer, SelfTimer.off);
    });

    testWidgets('is a 48 dp button that says the setting and the next one', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpViewfinder(tester);
        expect(tester.getSize(_timer), const Size(48, 48));
        expect(
          find.bySemanticsLabel('Self-timer: off. Tap to change to 3 seconds'),
          findsOneWidget,
        );
        await tester.tap(_timer);
        await tester.pump();
        expect(
          find.bySemanticsLabel(
            'Self-timer: 3 seconds. Tap to change to 10 seconds',
          ),
          findsOneWidget,
        );
        await tester.tap(_timer);
        await tester.pump();
        expect(
          find.bySemanticsLabel('Self-timer: 10 seconds. Tap to change to off'),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(
            find.bySemanticsLabel(
              'Self-timer: 10 seconds. Tap to change to off',
            ),
          ),
          matchesSemantics(
            isButton: true,
            hasTapAction: true,
            label: 'Self-timer: 10 seconds. Tap to change to off',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('has Spanish labels', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpViewfinder(tester, locale: const Locale('es'));
        expect(
          find.bySemanticsLabel(
            'Temporizador: desactivado. Toca para cambiar a 3 segundos',
          ),
          findsOneWidget,
        );
        await tester.tap(_timer);
        await tester.pump();
        await tester.tap(_timer);
        await tester.pump();
        expect(
          find.bySemanticsLabel(
            'Temporizador: 10 segundos. Toca para cambiar a desactivado',
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('is there on a camera without torch or zoom', (tester) async {
      await pumpViewfinder(tester);
      expect(find.byKey(const ValueKey('vf-torch')), findsNothing);
      expect(find.byKey(const ValueKey('vf-zoom')), findsNothing);
      expect(_timer, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is locked while the countdown runs', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await tester.tap(_timer);
      await tester.pump();
      expect(harness.settings.selfTimer, SelfTimer.threeSeconds);
      await tester.tap(_shutter);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('the countdown', () {
    testWidgets(
      'takes a timed still through the camera service with the grid',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'sonoglitch_timer',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final picture = File('${directory.path}/still.png');
        await tester.runAsync(() async {
          final image = await buildTestImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await picture.writeAsBytes(data!.buffer.asUint8List());
        });
        final pictureGate = Completer<void>();
        final photo = FakeCameraDevice(
          picturePath: picture.path,
          pictureGate: pictureGate,
        );
        final live = <FakeCameraDevice>[];
        final camera = CameraService(
          light: LightService(),
          log: DebugLog(),
          lister: () async => [_back],
          deviceFactory: (_, preset) {
            if (preset == ResolutionPreset.max) return photo;
            final device = FakeCameraDevice();
            live.add(device);
            return device;
          },
        );
        final settings = await _settings(SelfTimer.threeSeconds);
        await settings.setGridEnabled(true);
        final harness = await pumpViewfinder(
          tester,
          camera: camera,
          settings: settings,
        );
        await camera.setZoom(2);
        await camera.setTorch(true);
        await tester.pump();
        expect(find.byKey(const ValueKey('vf-grid')), findsOneWidget);

        await tester.tap(_shutter);
        await _second(tester, 2);
        expect(_shown(tester), '1');
        expect(photo.pictureAsked.isCompleted, isFalse);
        await _second(tester);
        expect(_countdown, findsNothing);
        await tester.pump(CameraService.framingSettle);
        expect(photo.pictureAsked.isCompleted, isTrue);
        expect(live.single.closings, 1);
        await photo.pictureAsked.future;

        final preview = find.byKey(const ValueKey('style-preview'));
        final center = Offset(tester.getCenter(preview).dx, 150);
        final left = await tester.startGesture(center - const Offset(50, 0));
        final right = await tester.startGesture(center + const Offset(50, 0));
        for (var i = 0; i < 10; i++) {
          await left.moveBy(const Offset(-10, 0));
          await right.moveBy(const Offset(10, 0));
          await tester.pump();
        }
        await left.up();
        await right.up();
        final requestedZoom = camera.controls.value.zoom;
        expect(requestedZoom, greaterThan(2));
        pictureGate.complete();

        // Pump while file I/O and engine image metadata complete on real time.
        for (var i = 0; i < 100 && harness.result == null; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(harness.result?.source, isNotNull);
        expect(photo.shotZooms, [2]);
        expect(photo.shotTorch, [true]);
        expect(photo.closings, 1);
        expect(live.last.zoomLevels, [requestedZoom]);
        expect(camera.controls.value.zoom, requestedZoom);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    for (final fallback in [false, true]) {
      testWidgets(
        'leaves capture at the deadline with ${fallback ? 'reopen' : 'dispose'} pending',
        (tester) async {
          final pictureGate = Completer<void>();
          final cleanupGate = Completer<void>();
          final nextShotGate = Completer<void>();
          final nextShot = FakeCameraDevice(pictureGate: nextShotGate);
          final directory = Directory.systemTemp.createTempSync(
            'sonoglitch_timeout',
          );
          addTearDown(() => directory.deleteSync(recursive: true));
          final latePicture = File('${directory.path}/late.jpg');
          final photo = fallback
              ? FakeCameraDevice(pictureGate: pictureGate)
              : _SlowClosingCamera(
                  closeGate: cleanupGate,
                  pictureGate: pictureGate,
                  picturePath: latePicture.path,
                );
          final live = <FakeCameraDevice>[];
          final keys = _VolumeKeys();
          addTearDown(keys.dispose);
          final camera = CameraService(
            light: LightService(),
            log: DebugLog(),
            lister: () async => [_back],
            deviceFactory: (_, preset) {
              if (preset == ResolutionPreset.max) {
                if (live.length == (fallback ? 3 : 2)) return nextShot;
                return fallback
                    ? (FakeCameraDevice()..failInitializeAfterOpen = true)
                    : photo;
              }
              final device = fallback && live.length == 1
                  ? photo
                  : FakeCameraDevice(
                      openGate: fallback && live.length == 2
                          ? cleanupGate
                          : null,
                    );
              live.add(device);
              return device;
            },
          );
          final harness = await pumpViewfinder(
            tester,
            camera: camera,
            settings: await _settings(SelfTimer.threeSeconds),
            volumeKeys: keys,
          );
          camera.frame.value = (await tester.runAsync(buildTestImage))!;
          final busy = find.text('Capturing…');
          final cameraError = find.text('The camera could not be started.');
          final captureError = find.text('The photo could not be taken.');
          expect(keys.enabled, isTrue);

          await tester.tap(_shutter);
          await _second(tester, 3);
          expect(photo.pictureAsked.isCompleted, isTrue);
          expect(busy, findsOneWidget);
          expect(_countdown, findsNothing);
          await tester.pump(
            CameraService.takePictureTimeout - const Duration(milliseconds: 1),
          );
          expect(busy, findsOneWidget);
          await tester.pump(const Duration(milliseconds: 1));

          expect(busy, findsNothing);
          expect(captureError, findsOneWidget);
          expect(cameraError, findsNothing);
          expect(harness.pushed, isEmpty);
          expect(photo.closings, 1);
          expect(camera.isStreaming, isFalse);
          expect(live, hasLength(fallback ? 3 : 1));
          expect(keys.enabled, isFalse);
          await tester.tap(_shutter);
          await _second(tester);
          expect(_countdown, findsNothing);
          expect(busy, findsNothing);

          if (!fallback) {
            latePicture.writeAsBytesSync([1, 2, 3]);
            pictureGate.complete();
            await tester.pump();
            for (var i = 0; i < 100 && latePicture.existsSync(); i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 10)),
              );
              await tester.pump();
            }
            expect(latePicture.existsSync(), isFalse);
            expect(harness.pushed, isEmpty);
            expect(live, hasLength(1));
          }

          cleanupGate.complete();
          await tester.pump();
          expect(live, hasLength(fallback ? 3 : 2));
          expect(camera.isStreaming, isTrue);
          expect(cameraError, findsNothing);
          expect(keys.enabled, isTrue);

          if (!fallback) {
            await harness.settings.setSelfTimer(SelfTimer.off);
            keys.press();
            await tester.pump();
            expect(nextShot.pictureAsked.isCompleted, isTrue);
          }

          await tester.pumpWidget(const SizedBox.shrink());
          if (fallback) {
            pictureGate.completeError(StateError('late shutter error'));
          } else {
            nextShotGate.completeError(StateError('shutter closed'));
          }
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(harness.pushed, isEmpty);
        },
      );
    }

    testWidgets('with the timer off the shutter takes the photo at once', (
      tester,
    ) async {
      final harness = await _pump(tester, arm: true, timer: SelfTimer.off);
      await tester.tap(_shutter);
      await tester.pump();
      expect(harness.fakeCamera.captures, 1);
      expect(_countdown, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('counts 3, 2, 1 and takes exactly one photo at the end', (
      tester,
    ) async {
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final harness = await _pump(tester, arm: true);
      final camera = harness.fakeCamera;

      await tester.tap(_shutter);
      await tester.pump();
      expect(camera.captures, 0);
      expect(_countdown, findsOneWidget);
      expect(_shown(tester), '3');

      await _second(tester);
      expect(_shown(tester), '2');
      await _second(tester);
      expect(_shown(tester), '1');
      expect(camera.captures, 0);

      await _second(tester);
      expect(camera.captures, 1);
      expect(_countdown, findsNothing);
      expect(harness.result, isNotNull);

      // Nothing else happens afterwards.
      await _second(tester, 12);
      expect(camera.captures, 1);
      // One tick for each of 3, 2 and 1, and the tap of the shot.
      expect(haptics, [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('counts ten seconds with the long timer', (tester) async {
      final harness = await _pump(
        tester,
        arm: true,
        timer: SelfTimer.tenSeconds,
      );
      await tester.tap(_shutter);
      await tester.pump();
      expect(_shown(tester), '10');
      await _second(tester, 9);
      expect(harness.fakeCamera.captures, 0);
      expect(_shown(tester), '1');
      await _second(tester);
      expect(harness.fakeCamera.captures, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('freezes the effect when the countdown ends, not when it '
        'starts', (tester) async {
      final styles = FakeStyleController(log: DebugLog());
      final clock = FakeAnimationClock();
      final harness = await _pump(
        arm: true,
        tester,
        styles: styles,
        animationClock: clock,
      );
      await tester.pump();
      clock.advance(const Duration(milliseconds: 500));
      final atPress = clock.elapsedSeconds;

      await tester.tap(_shutter);
      await tester.pump();
      clock.advance(const Duration(seconds: 3));
      final atEnd = clock.elapsedSeconds;
      await _second(tester, 3);

      expect(harness.fakeCamera.captures, 1);
      expect(styles.times, hasLength(1));
      expect(styles.times.single, closeTo(atEnd, 1e-9));
      expect(styles.times.single, greaterThan(atPress));
      expect(harness.capture.value.animationTime, closeTo(atEnd, 1e-9));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a second press cancels it and no photo is taken', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final harness = await _pump(tester, arm: true);
        await tester.tap(_shutter);
        await tester.pump();
        await _second(tester);
        expect(_countdown, findsOneWidget);
        expect(
          find.bySemanticsLabel('Cancel the self-timer'),
          findsOneWidget,
          reason: 'the shutter says what a press does now',
        );

        await tester.tap(_shutter);
        await tester.pump();
        expect(_countdown, findsNothing);
        expect(find.bySemanticsLabel('Take a photo'), findsOneWidget);
        await _second(tester, 15);
        expect(harness.fakeCamera.captures, 0);

        // The shutter works again, and starts a fresh countdown.
        await tester.tap(_shutter);
        await tester.pump();
        expect(_shown(tester), '3');
        await _second(tester, 3);
        expect(harness.fakeCamera.captures, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('is cancelled when the app goes to the background', (
      tester,
    ) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      expect(_countdown, findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(_countdown, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await _second(tester, 15);

      expect(harness.fakeCamera.captures, 0);
      expect(_countdown, findsNothing, reason: 'it does not come back');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is cancelled when the camera is flipped', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vf-flip')));
      await tester.pump();

      expect(harness.fakeCamera.flips, 1);
      expect(_countdown, findsNothing);
      await _second(tester, 15);
      expect(harness.fakeCamera.captures, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('keeps a replacement lens error when the flip completes', (
      tester,
    ) async {
      const back = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );
      const front = CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );
      final oldLens = FakeCameraDevice();
      final streamGate = Completer<void>();
      final failedLens = FakeCameraDevice()
        ..beforeStartStream = () => streamGate.future;
      final recoveredLens = FakeCameraDevice();
      final devices = [oldLens, failedLens, recoveredLens].iterator;
      final camera = CameraService(
        light: LightService(ambientLight: FakeAmbientLightSource()),
        log: DebugLog(),
        lister: () async => [back, front],
        deviceFactory: (_, _) {
          devices.moveNext();
          return devices.current;
        },
      );
      final keys = _VolumeKeys();
      addTearDown(keys.dispose);
      await pumpViewfinder(tester, camera: camera, volumeKeys: keys);
      camera.frame.value = (await tester.runAsync(buildTestImage))!;
      final flip = find.byKey(const ValueKey('vf-flip'));
      final error = find.text('The camera could not be started.');
      expect(keys.enabled, isTrue);

      oldLens.fail('outgoing camera failed');
      await tester.pump();
      expect(error, findsOneWidget);

      await tester.tap(flip);
      await tester.pump();
      expect(failedLens.operations, contains('startStream'));
      expect(failedLens.isStreamingImages, isFalse);
      failedLens.fail('replacement camera failed during stream startup');
      streamGate.complete();
      await tester.pump();

      expect(failedLens.isStreamingImages, isTrue);
      expect(error, findsOneWidget);
      expect(keys.enabled, isFalse);

      await tester.tap(flip);
      await tester.pump();
      expect(recoveredLens.isStreamingImages, isTrue);
      expect(error, findsNothing);
      expect(keys.enabled, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is cancelled when the settings open', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester);
      await tester.tap(find.byKey(const ValueKey('vf-settings')));
      await tester.pumpAndSettle();

      expect(harness.fakeCamera.paused, isTrue);
      await _second(tester, 15);
      expect(harness.fakeCamera.captures, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final duringStreamStart in [false, true]) {
      testWidgets(
        'shows a configuration error while '
        '${duringStreamStart ? 'stream startup' : 'initialization'} is pending',
        (tester) async {
          final startupGate = Completer<void>();
          final devices = <FakeCameraDevice>[];
          final camera = CameraService(
            light: LightService(),
            log: DebugLog(),
            lister: () async => [_back],
            deviceFactory: (_, _) {
              final device = FakeCameraDevice(
                openGate: duringStreamStart ? null : startupGate,
              );
              if (duringStreamStart) {
                device.beforeStartStream = () => startupGate.future;
              }
              devices.add(device);
              return device;
            },
          );
          await pumpViewfinder(tester, camera: camera);
          final error = find.text('The camera could not be started.');
          final device = devices.single;
          try {
            expect(device.opened, duringStreamStart);
            expect(
              device.operations.contains('startStream'),
              duringStreamStart,
            );
            expect(device.isStreamingImages, isFalse);
            expect(error, findsNothing);

            device.fail('Stream configuration failed');
            await tester.pump();
            expect(error, findsOneWidget);
            expect(device.closings, 0);
            expect(devices, hasLength(1));
          } finally {
            startupGate.complete();
          }

          await tester.pump();
          await _second(tester);
          expect(error, findsOneWidget);
          expect(device.closings, 1);
          expect(devices, hasLength(1));
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets('clears a stream error when returning from settings reopens '
        'the camera', (tester) async {
      final devices = <FakeCameraDevice>[];
      final camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => [_back],
        deviceFactory: (_, _) {
          final device = FakeCameraDevice();
          devices.add(device);
          return device;
        },
      );
      await pumpViewfinder(tester, camera: camera);
      final error = find.text('The camera could not be started.');
      final original = devices.single;
      original.beforeZoom = () async {
        original.fail('Configuring the camera has failed.');
      };

      await tester.tap(find.byKey(const ValueKey('vf-torch')));
      await tester.tap(find.byKey(const ValueKey('vf-zoom')));
      await tester.tap(_timer);
      await tester.pump();
      expect(error, findsOneWidget);
      await _second(tester);
      expect(devices, hasLength(1));
      expect(original.closings, 0);
      expect(error, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vf-settings')));
      await tester.pumpAndSettle();
      expect(devices, hasLength(1));

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(devices, hasLength(2));
      expect(original.closings, 1);
      expect(camera.isStreaming, isTrue);
      expect(camera.hasLiveFailure, isFalse);
      expect(error, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is cancelled when the screen goes away', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await _second(tester, 5);
      expect(harness.fakeCamera.captures, 0);
    });

    testWidgets('does not start while a photo is being taken', (tester) async {
      final keys = _VolumeKeys();
      addTearDown(keys.dispose);
      final harness = await _pump(
        tester,
        arm: true,
        timer: SelfTimer.off,
        volumeKeys: keys,
      );
      final gate = Completer<void>();
      harness.fakeCamera.captureGate = gate;
      await tester.tap(_shutter);
      await tester.pump();
      expect(harness.fakeCamera.captures, 1);

      // The timer is turned on while the camera is busy, and the shutter is
      // pressed again, by touch and by the volume keys.
      await harness.settings.setSelfTimer(SelfTimer.threeSeconds);
      await tester.pump();
      await tester.tap(_shutter);
      await tester.pump();
      keys.press();
      await tester.pump();
      expect(_countdown, findsNothing);
      await _second(tester, 5);
      expect(harness.fakeCamera.captures, 1, reason: 'one photo, no countdown');
      expect(_countdown, findsNothing);

      gate.complete();
      await tester.pump();
      expect(harness.result, isNotNull);
      await _second(tester, 5);
      expect(harness.fakeCamera.captures, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('does not take the photo when a screen opens just before the '
        'end', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester, 2);
      expect(_countdown, findsOneWidget);

      // The route is pushed, and the last tick comes before the viewfinder
      // has heard about it.
      unawaited(
        Navigator.of(tester.element(find.byType(Scaffold).first))
            .pushNamed('/settings'),
      );
      await tester.pump(const Duration(seconds: 1));
      await _second(tester, 5);

      expect(harness.fakeCamera.captures, 0);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is cancelled when the open camera fails', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester, 2);
      expect(_shown(tester), '1');

      harness.fakeCamera.reportFailure('the camera was taken by another app');
      await tester.pump();
      expect(_countdown, findsNothing);
      expect(find.text('The camera could not be started.'), findsOneWidget);
      await _second(tester, 5);
      expect(harness.fakeCamera.captures, 0, reason: 'no still is requested');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('keeps the style of the shutter, not the one chosen during '
        'the capture', (tester) async {
      final styles = FakeStyleController(
        log: DebugLog(),
        loader: (style) async => FakeBrowsingRenderer(style),
      );
      final harness = await _pump(
        tester,
        arm: true,
        timer: SelfTimer.off,
        styles: styles,
      );
      await tester.pump();
      final gate = Completer<void>();
      harness.fakeCamera.captureGate = gate;
      final atShutter = styles.style;

      await tester.tap(_shutter);
      await tester.pump();
      unawaited(styles.selectRelative(1));
      await tester.pump();
      expect(styles.style.id, isNot(atShutter.id));

      gate.complete();
      await tester.pump();
      expect(styles.styleRequests.single!.id, atShutter.id);
      expect(harness.result!.styleId, atShutter.id);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('with the timer, the style is the one selected when the '
        'countdown ends', (tester) async {
      final styles = FakeStyleController(
        log: DebugLog(),
        loader: (style) async => FakeBrowsingRenderer(style),
      );
      final harness = await _pump(tester, arm: true, styles: styles);
      await tester.pump();
      final atPress = styles.style;
      await tester.tap(_shutter);
      await tester.pump();
      unawaited(styles.selectRelative(1));
      await tester.pump();
      final atEnd = styles.style;
      expect(atEnd.id, isNot(atPress.id));

      await _second(tester, 3);
      expect(styles.styleRequests.single!.id, atEnd.id);
      expect(harness.result!.styleId, atEnd.id);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('freezes the preview style while a new style loads at expiry', (
      tester,
    ) async {
      final pending = Completer<EffectRenderer>();
      late final FakeBrowsingRenderer preview;
      final styles = FakeStyleController(
        log: DebugLog(),
        loader: (style) async =>
            style.id == preview.style.id ? preview : pending.future,
      );
      final initial = styles.style;
      preview = FakeBrowsingRenderer(initial);
      final harness = await _pump(tester, arm: true, styles: styles);
      expect(preview.paints, greaterThan(0));

      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester, 2);
      final loading = styles.selectRelative(1);
      expect(styles.style.id, isNot(initial.id));
      expect(styles.renderer, same(preview));
      await _second(tester);

      expect(styles.styleRequests.single!.id, initial.id);
      expect(harness.result!.styleId, initial.id);
      pending.complete(FakeBrowsingRenderer(styles.style));
      await loading;
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('the volume buttons', () {
    late _VolumeKeys keys;
    setUp(() => keys = _VolumeKeys());
    tearDown(() => keys.dispose());

    testWidgets('start the countdown and a second press cancels it', (
      tester,
    ) async {
      final harness = await _pump(tester, arm: true, volumeKeys: keys);
      expect(keys.enabled, isTrue);

      keys.press();
      await tester.pump();
      expect(_countdown, findsOneWidget);
      expect(harness.fakeCamera.captures, 0);
      expect(keys.enabled, isTrue, reason: 'a press can still cancel');

      keys.press();
      await tester.pump();
      expect(_countdown, findsNothing);
      await _second(tester, 5);
      expect(harness.fakeCamera.captures, 0);

      keys.press();
      await tester.pump();
      await _second(tester, 3);
      expect(harness.fakeCamera.captures, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('the auto shot', () {
    testWidgets('ignores a peak after a live failure cancels the last second', (
      tester,
    ) async {
      final harness = await _pump(tester, ambientClock: _fakeClock(tester));
      await tester.tap(find.byTooltip(_momentTooltip));
      await tester.pump();
      harness.ambient.setManual(true);
      harness.ambient.setManualValues(noise: 0.2);

      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester, 2);
      expect(_shown(tester), '1');

      harness.fakeCamera.reportFailure('the camera was taken by another app');
      harness.ambient.setManualValues(noise: 0.95);
      await _second(tester);

      expect(_countdown, findsNothing);
      expect(harness.fakeCamera.captures, 0);
      expect(find.text('The camera could not be started.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('ignores the timer: a peak takes the photo at once', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        arm: true,
        ambientClock: _fakeClock(tester),
      );
      await tester.tap(find.byTooltip(_momentTooltip));
      await tester.pump();

      harness.ambient.setManual(true);
      harness.ambient.setManualValues(noise: 0.2);
      await tester.pump(const Duration(seconds: 2));
      harness.ambient.setManualValues(noise: 0.95);
      await tester.pump();

      expect(harness.fakeCamera.captures, 1);
      expect(_countdown, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('does not fire while the countdown runs, and the button is '
        'locked', (tester) async {
      final harness = await _pump(
        tester,
        arm: true,
        ambientClock: _fakeClock(tester),
      );
      await tester.tap(find.byTooltip(_momentTooltip));
      await tester.pump();
      expect(harness.fakeCamera.captures, 0);

      await tester.tap(_shutter);
      await tester.pump();
      harness.ambient.setManual(true);
      harness.ambient.setManualValues(noise: 0.2);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_countdown, findsOneWidget);
      // The place is quiet for a second, then a loud peak.
      harness.ambient.setManualValues(noise: 0.2);
      await tester.pump(const Duration(milliseconds: 1200));
      harness.ambient.setManualValues(noise: 0.95);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(harness.fakeCamera.captures, 0, reason: 'the peak is ignored');

      // The toggle cannot be changed under the countdown.
      await tester.tap(_autoShot);
      await tester.pump();
      expect(
        tester.getSemantics(_autoShot).flagsCollection.isToggled.name,
        'isTrue',
      );

      await tester.pump(const Duration(seconds: 2));
      expect(harness.fakeCamera.captures, 1, reason: 'only the timer shot');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('motion and speech', () {
    testWidgets('the digits change with a fringe unless motion is reduced', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_shutter);
      await tester.pump();
      await _second(tester);
      // The new digit comes with its cyan and magenta copies for a moment.
      expect(
        find.descendant(of: _digits, matching: find.byType(Text)),
        findsNWidgets(3),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.descendant(of: _digits, matching: find.byType(Text)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('reduced motion: plain digits, nothing scales or pulses', (
      tester,
    ) async {
      await _pump(
        arm: true,
        tester,
        mediaQuery: const MediaQueryData(
          size: Size(800, 600),
          disableAnimations: true,
        ),
      );
      await tester.tap(_shutter);
      await tester.pump();
      expect(_shown(tester), '3');
      await _second(tester);
      expect(_shown(tester), '2');
      // No fringe copies of the digit while it changes.
      expect(
        find.descendant(of: _digits, matching: find.byType(Text)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _countdown, matching: find.byType(ScaleTransition)),
        findsNothing,
      );
      await _second(tester, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is announced once, not on every tick', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await _pump(tester, arm: true);
        expect(find.bySemanticsLabel('Photo in 3 seconds'), findsNothing);
        await tester.tap(_shutter);
        await tester.pump();

        final node = tester.getSemantics(
          find.bySemanticsLabel('Photo in 3 seconds'),
        );
        expect(node.flagsCollection.isLiveRegion, isTrue);
        final id = node.id;
        await _second(tester);
        // The same node with the same words: a screen reader says nothing.
        final later = tester.getSemantics(
          find.bySemanticsLabel('Photo in 3 seconds'),
        );
        expect(later.id, id);
        expect(later.label, 'Photo in 3 seconds');
        // The digits are not read out one by one.
        expect(find.bySemanticsLabel('2'), findsNothing);
        await _second(tester, 2);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('takes no touch, so a swipe still goes through', (
      tester,
    ) async {
      final harness = await _pump(tester);
      final style = harness.styles.style.id;
      await tester.tap(_shutter);
      await tester.pump();
      await tester.dragFrom(const Offset(400, 150), const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(harness.styles.style.id, isNot(style));
      expect(_countdown, findsOneWidget);
      await tester.tap(_shutter);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('layout', () {
    testWidgets('hides diagnostics until the countdown ends', (tester) async {
      final harness = await _pump(tester, arm: true);
      await harness.settings.setDiagnosticsEnabled(true);
      await tester.pump();
      final diagnostics = find.byType(ViewfinderDiagnostics);
      expect(diagnostics, findsOneWidget);

      await tester.tap(_shutter);
      await tester.pump();
      expect(_countdown, findsOneWidget);
      expect(diagnostics, findsNothing);

      await tester.tap(_shutter);
      await tester.pump();
      expect(_countdown, findsNothing);
      expect(diagnostics, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final size in [const Size(320, 568), const Size(393, 852)]) {
      testWidgets('the rail and the countdown fit on $size', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final handle = tester.ensureSemantics();
        try {
          const padding = EdgeInsets.only(top: 48, bottom: 24);
          await _pump(
            tester,
            controls: _both,
            locale: const Locale('es'),
            mediaQuery: MediaQueryData(
              size: size,
              padding: padding,
              textScaler: const TextScaler.linear(1.3),
            ),
          );
          final safe = Rect.fromLTRB(
            0,
            padding.top,
            size.width,
            size.height - padding.bottom,
          );
          const others = [
            'vf-meters',
            'vf-settings',
            'vf-style-bar',
            'vf-auto-shot',
            'vf-shutter',
            'vf-flip',
            'vf-hint',
            'vf-status',
          ];
          for (final key in ['vf-torch', 'vf-zoom', 'vf-timer']) {
            final finder = find.byKey(ValueKey(key));
            expect(finder.hitTestable(), findsOneWidget, reason: key);
            final rect = tester.getRect(finder);
            expect(rect.width, greaterThanOrEqualTo(48), reason: key);
            expect(rect.height, greaterThanOrEqualTo(48), reason: key);
            expect(safe.contains(rect.topLeft), isTrue, reason: key);
            expect(safe.contains(rect.bottomRight), isTrue, reason: key);
            for (final other in others) {
              expect(
                rect.overlaps(tester.getRect(find.byKey(ValueKey(other)))),
                isFalse,
                reason: '$key overlaps $other',
              );
            }
          }
          // The timer is lit while a delay is set.
          expect(find.byKey(const ValueKey('vf-timer-value')), findsOneWidget);
          expect(find.byKey(const ValueKey('vf-hint')), findsOneWidget);

          await tester.tap(_shutter);
          await tester.pump();
          // The first-run hint steps aside, and comes back afterwards.
          expect(find.byKey(const ValueKey('vf-hint')), findsNothing);
          final countdown = tester.getRect(_countdown);
          for (final other in others.where((key) => key != 'vf-hint')) {
            expect(
              countdown.overlaps(tester.getRect(find.byKey(ValueKey(other)))),
              isFalse,
              reason: 'the countdown overlaps $other',
            );
          }
          for (final key in ['vf-torch', 'vf-zoom', 'vf-timer']) {
            expect(
              countdown.overlaps(tester.getRect(find.byKey(ValueKey(key)))),
              isFalse,
              reason: 'the countdown overlaps $key',
            );
          }
          expect(safe.contains(countdown.topLeft), isTrue);
          expect(safe.contains(countdown.bottomRight), isTrue);
          expect(countdown.width, lessThanOrEqualTo(size.width - 32));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          expect(tester.takeException(), isNull);
          await tester.tap(_shutter);
          await tester.pump();
          expect(find.byKey(const ValueKey('vf-hint')), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
        } finally {
          handle.dispose();
        }
      });
    }
  });
}
