import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/camera/camera_controls.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/debug/debug_log.dart';

import '../support/fakes.dart';

class _ClosingDevice extends FakeCameraDevice {
  final closing = Completer<void>();
  final closeGate = Completer<void>();

  @override
  Future<void> dispose() async {
    closing.complete();
    await closeGate.future;
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  late Directory directory;
  late File still;
  late List<(CameraDescription, ResolutionPreset, FakeCameraDevice)> opened;
  late CameraService camera;

  /// The devices that were built for [preset], in the order they were built.
  List<FakeCameraDevice> devicesOf(ResolutionPreset preset) => [
    for (final (_, p, device) in opened)
      if (p == preset) device,
  ];

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('sonoglitch_controls');
    final image = await buildTestImage(width: 8, height: 8);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    still = File('${directory.path}${Platform.pathSeparator}still.png');
    await still.writeAsBytes(data!.buffer.asUint8List(), flush: true);
    opened = [];
    camera = CameraService(
      light: LightService(),
      log: DebugLog(),
      lister: () async => const [back, front],
      deviceFactory: (description, preset) {
        final device = FakeCameraDevice(picturePath: still.path)
          // Like the plugin: only the back camera is assumed to have a torch.
          ..supportsTorch =
              description.lensDirection != CameraLensDirection.front;
        opened.add((description, preset, device));
        return device;
      },
    );
  });

  tearDown(() async {
    await camera.dispose();
    try {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } catch (_) {
      // The temporary directory is left behind in the cache of the system.
    }
  });

  group('the controls of the camera that is open', () {
    test(
      'keeps torch and zoom for the preview while a device closes',
      () async {
        final outgoing = _ClosingDevice();
        final reopened = FakeCameraDevice();
        final devices = [outgoing, reopened].iterator;
        camera = CameraService(
          light: LightService(),
          log: DebugLog(),
          lister: () async => const [back],
          deviceFactory: (_, _) {
            expect(devices.moveNext(), isTrue);
            return devices.current;
          },
        );
        await camera.initialize();
        await camera.setTorch(true);
        outgoing.failTorchOff = true;
        final pause = camera.setPaused(true);
        await outgoing.closing.future;
        final resume = camera.setPaused(false);
        final torch = camera.setTorch(true);
        final zoom = camera.setZoom(2);
        try {
          expect(camera.controls.value.torchOn, isTrue);
          expect(camera.controls.value.zoom, 2);
        } finally {
          outgoing.closeGate.complete();
        }
        await Future.wait([pause, resume, torch, zoom]);

        expect(outgoing.closings, 1);
        expect(outgoing.zoomLevels, isEmpty);
        expect(outgoing.torchCommands, [true]);
        expect(reopened.torchCommands, [true]);
        expect(reopened.zoomLevels, [2]);
        expect(camera.controls.value.zoom, 2);
        expect(camera.controls.value.torchOn, isTrue);
        expect(camera.isStreaming, isTrue);
      },
    );

    test('applies requests made while the first device is opening', () async {
      final openingStarted = Completer<void>();
      final openGate = Completer<void>();
      final device = FakeCameraDevice(openGate: openGate);
      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => const [back],
        deviceFactory: (_, _) {
          openingStarted.complete();
          return device;
        },
      );

      final opening = camera.initialize();
      await openingStarted.future;
      try {
        await camera.setZoom(10);
        await camera.setTorch(true);
        expect(camera.controls.value.zoom, 10);
        expect(camera.controls.value.torchOn, isTrue);
        expect(device.zoomLevels, isEmpty);
        expect(device.torchCommands, isEmpty);
      } finally {
        openGate.complete();
      }
      await opening;

      expect(device.zoomLevels, [8]);
      expect(device.torchCommands, [true]);
      expect(camera.controls.value.zoom, 8);
      expect(camera.controls.value.torchOn, isTrue);
    });

    test('report the zoom range and the torch of the back camera', () async {
      await camera.initialize();

      expect(camera.controls.value.torchAvailable, isTrue);
      expect(camera.controls.value.torchOn, isFalse);
      expect(camera.controls.value.range, const ZoomRange(1, 8));
      expect(camera.controls.value.zoom, 1);
    });

    test('offer no torch on the front camera', () async {
      await camera.initialize(direction: CameraLensDirection.front);

      expect(camera.controls.value.torchAvailable, isFalse);
      expect(camera.controls.value.zoomAvailable, isTrue);
    });

    test('hide the zoom of a camera that cannot zoom', () async {
      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => const [back],
        deviceFactory: (description, preset) =>
            FakeCameraDevice()..range = ZoomRange.none,
      );
      await camera.initialize();

      expect(camera.controls.value.zoomAvailable, isFalse);
    });
  });

  group('zoom', () {
    test('is kept inside the range of the camera', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;

      await camera.setZoom(100);
      expect(camera.controls.value.zoom, 8);
      expect(live.zoomLevels.last, 8);

      await camera.setZoom(0.1);
      expect(camera.controls.value.zoom, 1);
      expect(live.zoomLevels.last, 1);

      await camera.setZoom(double.nan);
      expect(camera.controls.value.zoom, 1);
    });

    test('sends only the latest value when a pinch is faster', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;

      final first = camera.setZoom(2);
      camera.setZoom(3);
      camera.setZoom(4);
      await first;
      await camera.setZoom(4);

      expect(camera.controls.value.zoom, 4);
      expect(live.zoomLevels, [4]);
    });

    test('goes back to 1x when the camera is flipped', () async {
      await camera.initialize();
      await camera.setZoom(3);

      await camera.flip();

      expect(camera.controls.value.zoom, 1);
      expect(devicesOf(ResolutionPreset.medium).last.zoomLevels, isEmpty);
    });

    test('is restored on the camera that is reopened after a shot', () async {
      await camera.initialize();
      await camera.setZoom(3);

      final capture = await camera.captureStill();
      addTearDown(capture!.image.dispose);

      expect(camera.controls.value.zoom, 3);
      expect(devicesOf(ResolutionPreset.medium).last.zoomLevels, [3]);
    });
  });

  group('torch', () {
    test('lights and turns off the torch of the camera', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;

      await camera.setTorch(true);
      expect(camera.controls.value.torchOn, isTrue);
      await camera.setTorch(false);

      expect(live.torchCommands, [true, false]);
      expect(camera.controls.value.torchOn, isFalse);
    });

    test('goes out when the camera is paused', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setTorch(true);

      await camera.setPaused(true);

      expect(camera.controls.value.torchOn, isFalse);
      expect(live.torchCommands, [true, false]);
      // It goes out before the preview is paused.
      expect(
        live.operations.indexOf('torch false'),
        lessThan(live.operations.indexOf('pausePreview')),
      );
    });

    test('cannot be lit while the camera is paused', () async {
      await camera.initialize();
      await camera.setPaused(true);

      await camera.setTorch(true);

      expect(camera.controls.value.torchOn, isFalse);
      expect(devicesOf(ResolutionPreset.medium).single.torchCommands, isEmpty);
    });

    test('goes out when the camera is flipped', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setTorch(true);

      await camera.flip();

      expect(live.torchCommands, [true, false]);
      expect(camera.controls.value.torchOn, isFalse);
      // The front camera has no torch to offer.
      expect(camera.controls.value.torchAvailable, isFalse);
    });

    test('goes out when the camera is closed', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setTorch(true);

      await camera.dispose();

      expect(live.torchCommands, [true, false]);
      expect(camera.controls.value.torchOn, isFalse);
    });

    test('disappears when the camera refuses it', () async {
      await camera.initialize();
      devicesOf(ResolutionPreset.medium).single.failTorch = true;

      await camera.setTorch(true);

      expect(camera.controls.value.torchAvailable, isFalse);
      expect(camera.controls.value.torchOn, isFalse);
    });
  });

  group('the still capture', () {
    test('is framed and lit like the viewfinder at the shutter', () async {
      await camera.initialize();
      await camera.setZoom(2.5);
      await camera.setTorch(true);

      final capture = await camera.captureStill();
      addTearDown(capture!.image.dispose);

      final photo = devicesOf(ResolutionPreset.max).single;
      // The zoom and the torch are set before the picture is taken, and the
      // torch goes out right after it.
      expect(photo.operations, [
        'zoom 2.5',
        'torch true',
        'takePicture',
        'torch false',
      ]);
      expect(photo.closings, 1);
      expect(camera.controls.value.torchOn, isFalse);
      // The viewfinder that comes back is zoomed like before, without torch.
      final live = devicesOf(ResolutionPreset.medium).last;
      expect(live.torchCommands, isEmpty);
      expect(camera.controls.value.zoom, 2.5);
      expect(camera.isStreaming, isTrue);
    });

    test('takes the zoom of the shutter, not the one set afterwards', () async {
      await camera.initialize();
      await camera.setZoom(2);

      final shot = camera.captureStill();
      camera.setZoom(6);
      final capture = await shot;
      addTearDown(capture!.image.dispose);

      expect(devicesOf(ResolutionPreset.max).single.zoomLevels, [2]);
      // The next viewfinder follows the latest zoom.
      expect(camera.controls.value.zoom, 6);
    });

    test(
      'falls back at shutter zoom when the still range is narrower',
      () async {
        camera = CameraService(
          light: LightService(),
          log: DebugLog(),
          lister: () async => const [back],
          deviceFactory: (description, preset) {
            final device = FakeCameraDevice(picturePath: still.path)
              ..range = preset == ResolutionPreset.max
                  ? const ZoomRange(1, 4)
                  : const ZoomRange(1, 8);
            opened.add((description, preset, device));
            return device;
          },
        );
        await camera.initialize();
        await camera.setZoom(6);

        final capture = await camera.captureStill();
        addTearDown(capture!.image.dispose);

        expect(devicesOf(ResolutionPreset.max).single.shotZooms, isEmpty);
        expect(devicesOf(ResolutionPreset.medium).last.shotZooms, [6]);
      },
    );

    test('leaves the torch off when the picture fails', () async {
      await camera.initialize();
      await camera.setTorch(true);
      await still.delete();

      await expectLater(camera.captureStill(), throwsA(anything));

      expect(camera.controls.value.torchOn, isFalse);
      for (final device in devicesOf(ResolutionPreset.max)) {
        expect(device.torchCommands.last, isFalse);
      }
    });

    test('an unframed picture does not touch the zoom or the torch', () async {
      await camera.initialize();

      final capture = await camera.captureStill();
      addTearDown(capture!.image.dispose);

      expect(devicesOf(ResolutionPreset.max).single.operations, [
        'takePicture',
      ]);
    });
  });

  group('review fixes', () {
    /// A camera whose full resolution device is built by [maxDevice].
    CameraService buildWith(
      FakeCameraDevice Function() maxDevice, {
      List<CameraDescription> cameras = const [back, front],
      FakeCameraDevice Function()? liveDevice,
    }) {
      return CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => cameras,
        deviceFactory: (description, preset) {
          final device = preset == ResolutionPreset.max
              ? maxDevice()
              : liveDevice?.call() ?? FakeCameraDevice(picturePath: still.path);
          device.supportsTorch =
              description.lensDirection != CameraLensDirection.front;
          opened.add((description, preset, device));
          return device;
        },
      );
    }

    test('a pause invalidates a shutter queued behind zoom', () async {
      await camera.initialize();
      await camera.setTorch(true);
      final live = devicesOf(ResolutionPreset.medium).single;
      final zoomStarted = Completer<void>();
      final zoomGate = Completer<void>();
      live.beforeZoom = () {
        zoomStarted.complete();
        return zoomGate.future;
      };
      final zoom = camera.setZoom(2);
      await zoomStarted.future;

      final interrupted = throwsA(
        isA<CameraException>().having(
          (e) => e.code,
          'code',
          'capture-interrupted',
        ),
      );
      final queuedShot = expectLater(camera.captureStill(), interrupted);
      final pause = camera.setPaused(true);
      final hiddenShot = expectLater(camera.captureStill(), interrupted);
      final resume = camera.setPaused(false);
      zoomGate.complete();
      await Future.wait([zoom, queuedShot, hiddenShot, pause, resume]);

      expect(devicesOf(ResolutionPreset.max), isEmpty);
      expect(live.shotZooms, isEmpty);
      expect(live.torchLit, isFalse);
      expect(camera.isStreaming, isTrue);
    });

    test(
      'a pinch during zoom restoration reaches the reopened preview',
      () async {
        final zoomStarted = Completer<void>();
        final zoomGate = Completer<void>();
        camera = buildWith(
          () => FakeCameraDevice(picturePath: still.path),
          liveDevice: () {
            final device = FakeCameraDevice(picturePath: still.path);
            if (devicesOf(ResolutionPreset.medium).isNotEmpty) {
              device.beforeZoom = () {
                device.beforeZoom = null;
                zoomStarted.complete();
                return zoomGate.future;
              };
            }
            return device;
          },
        );
        await camera.initialize();
        await camera.setZoom(2);

        final shot = camera.captureStill();
        await zoomStarted.future;
        final pinch = camera.setZoom(6);
        zoomGate.complete();
        final capture = await shot;
        addTearDown(capture!.image.dispose);
        await pinch;

        expect(devicesOf(ResolutionPreset.max).single.shotZooms, [2]);
        final live = devicesOf(ResolutionPreset.medium).last;
        expect(live.zoomLevels, [2, 6]);
        expect(camera.controls.value.zoom, 6);
      },
    );

    test('keeps requests while the replacement preview opens', () async {
      final openingStarted = Completer<void>();
      final openGate = Completer<void>();
      final replacement = FakeCameraDevice(openGate: openGate);
      camera = buildWith(
        () => FakeCameraDevice(picturePath: still.path),
        liveDevice: () {
          if (devicesOf(ResolutionPreset.medium).isEmpty) {
            return FakeCameraDevice();
          }
          openingStarted.complete();
          return replacement;
        },
      );
      await camera.initialize();
      await camera.setZoom(2);

      final shot = camera.captureStill();
      await openingStarted.future;
      try {
        await camera.setZoom(6);
        await camera.setTorch(true);
        expect(camera.controls.value.zoom, 6);
        expect(camera.controls.value.torchOn, isTrue);
        expect(replacement.zoomLevels, isEmpty);
        expect(replacement.torchCommands, isEmpty);
      } finally {
        openGate.complete();
      }
      final capture = await shot;
      addTearDown(capture!.image.dispose);

      final photo = devicesOf(ResolutionPreset.max).single;
      expect(photo.shotZooms, [2]);
      expect(photo.shotTorch, [false]);
      expect(replacement.zoomLevels, [6]);
      expect(replacement.torchCommands, [true]);
      expect(camera.controls.value.zoom, 6);
      expect(camera.controls.value.torchOn, isTrue);
    });

    test(
      'the fallback shot uses the zoom of the shutter, not a later one',
      () async {
        camera = buildWith(
          () =>
              FakeCameraDevice(picturePath: still.path)
                ..failInitializeAfterOpen = true,
        );
        await camera.initialize();
        await camera.setZoom(2);

        final shot = camera.captureStill();
        // The user keeps pinching while the full resolution camera opens.
        camera.setZoom(6);
        final capture = await shot;
        addTearDown(capture!.image.dispose);

        final live = devicesOf(ResolutionPreset.medium).last;
        expect(live.shotZooms, [2]);
        // The viewfinder gets the zoom the user has now.
        expect(live.zoom, 6);
        expect(camera.controls.value.zoom, 6);
      },
    );

    test(
      'the fallback shot is lit when the shutter had the torch on',
      () async {
        camera = buildWith(
          () =>
              FakeCameraDevice(picturePath: still.path)
                ..failInitializeAfterOpen = true,
        );
        await camera.initialize();
        await camera.setTorch(true);

        final capture = await camera.captureStill();
        addTearDown(capture!.image.dispose);

        final live = devicesOf(ResolutionPreset.medium).last;
        expect(live.shotTorch, [true]);
        expect(live.torchLit, isFalse);
      },
    );

    test(
      'a pause while the still camera opens takes no picture and no light',
      () async {
        final gate = Completer<void>();
        camera = buildWith(
          () => FakeCameraDevice(picturePath: still.path, openGate: gate),
        );
        await camera.initialize();
        await camera.setZoom(2);
        await camera.setTorch(true);

        final shot = camera.captureStill();
        final result = expectLater(
          shot,
          throwsA(
            isA<CameraException>().having(
              (e) => e.code,
              'code',
              'capture-interrupted',
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        unawaited(camera.setPaused(true));
        gate.complete();
        await result;

        final photo = devicesOf(ResolutionPreset.max).single;
        expect(photo.operations, isNot(contains('torch true')));
        expect(photo.operations, isNot(contains('takePicture')));
        expect(camera.controls.value.torchOn, isFalse);
        // No fallback shot behind the back of the hidden viewfinder.
        for (final device in devicesOf(ResolutionPreset.medium)) {
          expect(device.shotZooms, isEmpty);
        }
      },
    );

    test('closing while the exposure settles takes no picture and puts the '
        'torch out', () async {
      camera = buildWith(() => FakeCameraDevice(picturePath: still.path));
      await camera.initialize();
      await camera.setZoom(2);
      await camera.setTorch(true);

      final shot = camera.captureStill();
      final result = expectLater(shot, throwsA(isA<CameraException>()));
      List<FakeCameraDevice> photo() => devicesOf(ResolutionPreset.max);
      while (photo().isEmpty ||
          !photo().single.operations.contains('torch true')) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      unawaited(camera.dispose());
      await result;

      expect(photo().single.operations, isNot(contains('takePicture')));
      expect(photo().single.torchLit, isFalse);
      expect(photo().single.closings, 1);
    });

    test(
      'a zoom that the still camera refuses is not a silent 1x photo',
      () async {
        camera = buildWith(
          () => FakeCameraDevice(picturePath: still.path)..failZoom = true,
        );
        await camera.initialize();
        await camera.setZoom(3);

        final capture = await camera.captureStill();
        addTearDown(capture!.image.dispose);

        // The retry on the camera of the viewfinder was framed at 3x.
        expect(devicesOf(ResolutionPreset.medium).last.shotZooms, [3]);
      },
    );

    test('no photo at all when no camera takes the zoom', () async {
      var built = 0;
      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => const [back],
        deviceFactory: (description, preset) {
          // Every camera after the first one refuses to zoom.
          final device = FakeCameraDevice(picturePath: still.path)
            ..failZoom = built++ > 0;
          opened.add((description, preset, device));
          return device;
        },
      );
      await camera.initialize();
      await camera.setZoom(3);

      await expectLater(camera.captureStill(), throwsA(anything));

      for (final device in devicesOf(ResolutionPreset.medium)) {
        expect(device.shotZooms, isEmpty);
      }
    });

    test('a refused torch for the still is not a dark photo', () async {
      camera = buildWith(
        () => FakeCameraDevice(picturePath: still.path)..failTorch = true,
      );
      await camera.initialize();
      await camera.setTorch(true);

      final capture = await camera.captureStill();
      addTearDown(capture!.image.dispose);

      expect(devicesOf(ResolutionPreset.max).single.shotTorch, isEmpty);
      expect(devicesOf(ResolutionPreset.medium).last.shotTorch, [true]);
    });

    test('the viewfinder keeps the last zoom the camera accepted', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setZoom(2);
      live.failZoom = true;

      await camera.setZoom(5);

      expect(camera.controls.value.zoom, 2);
    });

    test('a torch that will not go out is retried and, failing that, the '
        'camera is closed', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setTorch(true);
      live.failTorchOff = true;

      await camera.setPaused(true);

      // The attempts failed, so the camera was closed to be sure.
      expect(live.closings, 1);
      expect(live.torchCommands, [true]);
      expect(camera.controls.value.torchOn, isFalse);

      live.failTorchOff = false;
      await camera.setPaused(false);
      // The viewfinder comes back on a new camera.
      expect(devicesOf(ResolutionPreset.medium), hasLength(2));
      expect(camera.isStreaming, isTrue);
      expect(camera.controls.value.torchOn, isFalse);
    });

    test('a failed switch off stays on screen as lit', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      await camera.setTorch(true);
      live.failTorchOff = true;

      await camera.setTorch(false);

      expect(camera.controls.value.torchOn, isTrue);
      expect(camera.controls.value.torchAvailable, isTrue);
    });

    test('pausing retries a failed off queued during torch enable', () async {
      await camera.initialize();
      final live = devicesOf(ResolutionPreset.medium).single;
      final torchStarted = Completer<void>();
      final torchGate = Completer<void>();
      var offAttempts = 0;
      live.beforeTorch = (on) async {
        if (on) {
          torchStarted.complete();
          await torchGate.future;
        } else if (++offAttempts == 1) {
          throw StateError('first off failed');
        }
      };

      final on = camera.setTorch(true);
      await torchStarted.future;
      final off = camera.setTorch(false);
      final pause = camera.setPaused(true);
      torchGate.complete();
      await Future.wait([on, off, pause]);

      expect(offAttempts, 2);
      expect(live.torchLit, isFalse);
      expect(live.previewPaused, isTrue);
      expect(camera.controls.value.torchOn, isFalse);
    });

    test('fallback releases a live camera whose torch stays lit', () async {
      camera = buildWith(
        () => FakeCameraDevice()..failInitializeAfterOpen = true,
        liveDevice: () =>
            FakeCameraDevice(picturePath: still.path)
              ..failTorchOff = devicesOf(ResolutionPreset.medium).length == 1,
      );
      await camera.initialize();
      await camera.setTorch(true);

      final capture = await camera.captureStill();
      addTearDown(capture!.image.dispose);

      final liveDevices = devicesOf(ResolutionPreset.medium);
      expect(liveDevices, hasLength(3));
      final fallback = liveDevices[1];
      expect(fallback.shotTorch, [true]);
      expect(
        fallback.operations.where((op) => op == 'torch false'),
        hasLength(2),
      );
      expect(fallback.closings, 1);
      expect(camera.controls.value.torchOn, isFalse);
      expect(camera.isStreaming, isTrue);
    });

    test(
      'a later resume retries a failed reopen after torch shutdown',
      () async {
        camera = buildWith(
          FakeCameraDevice.new,
          liveDevice: () => FakeCameraDevice()
            ..failInitializeAfterOpen =
                devicesOf(ResolutionPreset.medium).length == 1,
        );
        await camera.initialize();
        await camera.setTorch(true);
        final live = devicesOf(ResolutionPreset.medium).single;
        live.failTorchOff = true;
        await camera.setPaused(true);
        expect(live.closings, 1);

        await camera.setPaused(false);
        final failed = devicesOf(ResolutionPreset.medium).last;
        expect(failed.closings, 1);
        expect(camera.isStreaming, isFalse);

        await camera.setPaused(true);
        await camera.setPaused(false);
        expect(devicesOf(ResolutionPreset.medium), hasLength(3));
        expect(camera.isStreaming, isTrue);
        expect(camera.controls.value.torchOn, isFalse);
      },
    );

    test(
      'a camera that refused the torch stays without it after a shot',
      () async {
        await camera.initialize();
        devicesOf(ResolutionPreset.medium).single.failTorch = true;
        await camera.setTorch(true);
        expect(camera.controls.value.torchAvailable, isFalse);

        final capture = await camera.captureStill();
        addTearDown(capture!.image.dispose);

        expect(camera.controls.value.torchAvailable, isFalse);
      },
    );

    test('the torch follows what the camera says, not the lens', () async {
      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => const [front],
        deviceFactory: (description, preset) =>
            FakeCameraDevice(picturePath: still.path)..supportsTorch = true,
      );
      await camera.initialize(direction: CameraLensDirection.front);
      expect(camera.controls.value.torchAvailable, isTrue);

      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async => const [back],
        deviceFactory: (description, preset) =>
            FakeCameraDevice(picturePath: still.path)..supportsTorch = false,
      );
      await camera.initialize();
      expect(camera.controls.value.torchAvailable, isFalse);
    });

    test(
      'nothing is accepted for the old lens while a flip is pending',
      () async {
        await camera.initialize();
        await camera.setZoom(3);
        await camera.setTorch(true);
        final rear = devicesOf(ResolutionPreset.medium).single;

        final flip = camera.flip();
        await expectLater(
          camera.captureStill(),
          throwsA(
            isA<CameraException>().having(
              (e) => e.code,
              'code',
              'camera-switching',
            ),
          ),
        );
        await camera.setTorch(true);
        await camera.setZoom(7);
        await flip;

        expect(rear.torchCommands, [true, false]);
        final frontCamera = devicesOf(ResolutionPreset.medium).last;
        expect(frontCamera.zoomLevels, isEmpty);
        expect(frontCamera.torchCommands, isEmpty);
        expect(camera.controls.value.zoom, 1);
        expect(camera.controls.value.torchOn, isFalse);
        expect(opened.where((o) => o.$2 == ResolutionPreset.max), isEmpty);
      },
    );

    test('failed lens enumeration preserves the open lens controls', () async {
      final listingStarted = Completer<void>();
      final listing = Completer<List<CameraDescription>>();
      var listings = 0;
      final rear = FakeCameraDevice();
      camera = CameraService(
        light: LightService(),
        log: DebugLog(),
        lister: () async {
          if (listings++ == 0) return const [back, front];
          listingStarted.complete();
          return listing.future;
        },
        deviceFactory: (_, _) => rear,
      );
      await camera.initialize();
      await camera.setZoom(3);
      await camera.setTorch(true);
      final controls = camera.controls.value;

      final flip = expectLater(camera.flip(), throwsStateError);
      await listingStarted.future;
      expect(camera.controls.value, controls);
      listing.completeError(StateError('camera enumeration failed'));
      await flip;

      expect(camera.controls.value, controls);
      expect(camera.description, back);
      expect(rear.closings, 0);
      await camera.setTorch(false);
      expect(rear.torchLit, isFalse);
      expect(rear.zoom, 3);
    });
  });
}
