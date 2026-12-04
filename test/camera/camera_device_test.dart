import 'dart:async';

import 'package:camera/camera.dart';
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/camera/burst_camera_device.dart';
import 'package:sonoglitch/camera/camera_device.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/debug/debug_log.dart';

import '../support/fakes.dart';

const _description = CameraDescription(
  name: 'test',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);

// Models CameraX onListen: subscribing returns before setAnalyzer runs.
class _DelayedAnalyzerController extends CameraController {
  _DelayedAnalyzerController({this.openGate})
    : super(_description, ResolutionPreset.medium);

  final Completer<void>? openGate;
  void Function(CameraImage)? callback;
  bool analyzerActive = false;
  int stops = 0;
  int closings = 0;

  @override
  Future<void> initialize() async => await openGate?.future;

  @override
  Future<void> lockCaptureOrientation([DeviceOrientation? orientation]) async {}

  @override
  Future<void> startImageStream(onLatestImageAvailable onAvailable) async {
    callback = onAvailable;
    value = value.copyWith(isStreamingImages: true);
  }

  void installAnalyzer() {
    analyzerActive = true;
    callback!(_UnusedImage());
  }

  @override
  Future<void> stopImageStream() async {
    stops++;
    analyzerActive = false;
    value = value.copyWith(isStreamingImages: false);
  }

  @override
  Future<void> dispose() async {
    closings++;
    // Like clearAnalyzer, this cannot cancel an installation still pending.
    analyzerActive = false;
    await super.dispose();
  }
}

// Canceled generations must never inspect or convert the image.
class _UnusedImage extends Fake implements CameraImage {}

class _StalledInitialization extends CameraPlatform {
  final started = Completer<void>();
  final initialize = Completer<void>();
  final events = StreamController<CameraInitializedEvent>.broadcast();
  final disposed = <int>[];
  final locked = <int>[];

  @override
  Future<int> createCamera(
    CameraDescription cameraDescription,
    ResolutionPreset? resolutionPreset, {
    bool enableAudio = false,
  }) async {
    expect(resolutionPreset, ResolutionPreset.max);
    expect(enableAudio, isFalse);
    return 17;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      events.stream;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) {
    started.complete();
    return initialize.future;
  }

  @override
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {
    locked.add(cameraId);
  }

  @override
  Future<void> dispose(int cameraId) async => disposed.add(cameraId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'burst device releases its native handle during initialization',
    () async {
      final previous = CameraPlatform.instance;
      final platform = _StalledInitialization();
      CameraPlatform.instance = platform;
      addTearDown(() async {
        CameraPlatform.instance = previous;
        await platform.events.close();
      });
      final device = BurstCameraDevice(_description);
      final opening = device.initialize();
      await platform.started.future;
      expect(platform.events.hasListener, isTrue);
      await device.dispose();
      expect(platform.initialize.isCompleted, isFalse);
      expect(platform.disposed, [17]);
      platform.initialize.complete();
      await opening;
      expect(platform.events.hasListener, isFalse);
      expect(platform.locked, isEmpty);
      expect(platform.disposed, [17]);
    },
  );

  test(
    'stop waits for late analyzer installation and clears it afterwards',
    () async {
      final controller = _DelayedAnalyzerController();
      final device = PluginCameraDevice(controller);
      var deliveries = 0;
      await device.startImageStream((_) => deliveries++);
      expect(device.isStreamingImages, isTrue);
      expect(controller.analyzerActive, isFalse);
      final stopping = device.stopImageStream();
      expect(controller.stops, 0);
      // Installation completes only after cancellation was requested.
      controller.installAnalyzer();
      expect(controller.analyzerActive, isTrue);
      await stopping;
      expect(controller.analyzerActive, isFalse);
      expect(device.isStreamingImages, isFalse);
      expect(controller.stops, 1);
      expect(deliveries, 0);
      // Even callbacks already posted by native analysis cannot escape.
      controller.callback!(_UnusedImage());
      expect(deliveries, 0);
      await device.dispose();
      expect(controller.closings, 1);
    },
  );

  test('disposal also waits for pending analyzer installation', () async {
    final controller = _DelayedAnalyzerController();
    final device = PluginCameraDevice(controller);
    await device.startImageStream(
      (_) => fail('Disposed stream delivered a frame'),
    );
    final disposing = device.dispose();
    expect(controller.closings, 0);
    controller.installAnalyzer();
    await disposing;
    expect(controller.analyzerActive, isFalse);
    expect(controller.stops, 1);
    expect(controller.closings, 1);
  });

  testWidgets('a stream that never delivers its first frame can be closed', (
    tester,
  ) async {
    final controller = _DelayedAnalyzerController();
    final device = PluginCameraDevice(controller);
    await device.startImageStream(
      (_) => fail('Stopped stream delivered a frame'),
    );
    final stopping = expectLater(
      device.stopImageStream(),
      throwsA(
        isA<CameraException>().having(
          (error) => error.code,
          'code',
          PluginCameraDevice.analyzerUnavailableCode,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(PluginCameraDevice.analyzerTimeout);
    await stopping;
    await device.dispose();
    expect(controller.closings, 1);
    expect(controller.analyzerActive, isFalse);
  });

  testWidgets('a resume queued during opening replaces an abandoned analyzer', (
    tester,
  ) async {
    final openGate = Completer<void>();
    final controller = _DelayedAnalyzerController(openGate: openGate);
    final replacement = FakeCameraDevice();
    var opens = 0;
    final camera = CameraService(
      light: LightService(),
      log: DebugLog(),
      lister: () async => [_description],
      deviceFactory: (_, _) =>
          opens++ == 0 ? PluginCameraDevice(controller) : replacement,
    );
    await camera.setPaused(true);
    final initial = camera.initialize();
    await tester.pump();
    expect(opens, 1);
    final resume = camera.setPaused(false);
    openGate.complete();
    await tester.pump();
    await initial;
    expect(controller.callback, isNotNull);
    expect(controller.stops, 0);

    await tester.pump(PluginCameraDevice.analyzerTimeout);
    await resume;

    expect(controller.stops, 1);
    expect(controller.closings, 1);
    expect(replacement.starts, 1);
    expect(camera.isStreaming, isTrue);
    await camera.dispose();
  });

  test(
    'an old callback cannot satisfy readiness for a restarted stream',
    () async {
      final controller = _DelayedAnalyzerController();
      final device = PluginCameraDevice(controller);
      await device.startImageStream(
        (_) => fail('Canceled stream delivered a frame'),
      );
      final oldCallback = controller.callback!;
      final firstStop = device.stopImageStream();
      controller.installAnalyzer();
      await firstStop;
      await device.startImageStream(
        (_) => fail('Canceled stream delivered a frame'),
      );
      final secondStop = device.stopImageStream();
      oldCallback(_UnusedImage());
      await Future<void>.delayed(Duration.zero);
      expect(controller.stops, 1);
      controller.installAnalyzer();
      await secondStop;
      expect(controller.analyzerActive, isFalse);
      expect(controller.stops, 2);
      await device.dispose();
    },
  );
}
