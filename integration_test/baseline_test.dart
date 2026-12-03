import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sonoglitch/ambient/ambient_controller.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/ambient/motion_service.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/spectrum_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/debug/device_summary.dart';
import 'package:sonoglitch/debug/diagnostic_exporter.dart';
import 'package:sonoglitch/export/export_service.dart';
import 'package:sonoglitch/features/onboarding/permission_gateway.dart';
import 'package:sonoglitch/features/result/result_screen.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_screen.dart';
import 'package:sonoglitch/main.dart';

import '../test/support/fakes.dart';

class TestPermissions implements PermissionGateway {
  TestPermissions({
    this.hang = false,
    this.throwOnRequest = false,
    this.grant = true,
  });
  final bool hang;
  final bool throwOnRequest;
  final bool grant;
  int requests = 0;
  @override
  Future<bool> isGranted(AppPermission permission) async => false;
  @override
  Future<PermissionResult> request(AppPermission permission) {
    requests++;
    if (throwOnRequest) return Future.error(StateError('permission failure'));
    if (hang) return Completer<PermissionResult>().future;
    return Future.value(
      PermissionResult(
        permission: permission,
        granted: grant,
        permanentlyDenied: false,
      ),
    );
  }

  @override
  Future<bool> openSettings() async => true;
}

class RecordingExport extends ExportService {
  RecordingExport({required super.log, required super.temporaryDirectory});
  final List<List<int>> saved = [];
  final saveStarted = Completer<void>();
  final finishSave = Completer<void>();
  @override
  Future<void> saveToGallery(File file) async {
    saved.add(await file.readAsBytes());
    if (!saveStarted.isCompleted) saveStarted.complete();
    await finishSave.future;
  }
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 120 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}

Future<
  ({CameraService camera, RecordingExport export, FakeStyleController styles})
>
startApp(
  WidgetTester tester,
  TestPermissions permissions, {
  CameraService Function(LightService, DebugLog)? cameraFactory,
}) async {
  final log = DebugLog();
  final light = LightService(ambientLight: FakeAmbientLightSource());
  final noise = NoiseService(decibelStream: const Stream<double>.empty());
  final motion = MotionService(
    samples: const Stream<AccelSample>.empty(),
    gyroSamples: const Stream<AccelSample>.empty(),
    gravitySamples: const Stream<AccelSample>.empty(),
  );
  final ambient = AmbientController(
    noise: noise,
    motion: motion,
    light: light,
    spectrum: SpectrumService(source: const NoopSpectrumSource()),
    signals: buildTestSignals(motion: motion),
  );
  final camera =
      cameraFactory?.call(light, log) ??
      FakeCameraService(light: light, log: log);
  final styles = FakeStyleController(log: log);
  final settings = AppSettings(store: InMemoryPreferencesStore());
  await settings.load();
  final directory = Directory.systemTemp.createTempSync(
    'sonoglitch_integration',
  );
  final export = RecordingExport(log: log, temporaryDirectory: directory);
  addTearDown(() async {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  await tester.pumpWidget(
    SonoglitchApp(
      log: log,
      settings: settings,
      permissions: permissions,
      ambient: ambient,
      camera: camera,
      styles: styles,
      export: export,
      exporter: DiagnosticExporter(log: log),
      device: const DeviceSummary(
        model: 'test',
        systemVersion: 'test',
        platform: 'test',
      ),
      capture: CaptureMetrics(),
      noise: noise,
    ),
  );
  await waitFor(tester, find.text('Allow camera and microphone'));
  return (camera: camera, export: export, styles: styles);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('onboarding, capture and save a PNG', (tester) async {
    final permissions = TestPermissions();
    final app = await startApp(tester, permissions);
    await tester.tap(find.text('Allow camera and microphone'));
    await waitFor(tester, find.byType(ViewfinderScreen));
    expect(permissions.requests, 2);
    final preview = await tester.runAsync(buildTestImage);
    final still = await tester.runAsync(buildTestImage);
    final rendered = await tester.runAsync(buildTestImage);
    final camera = app.camera as FakeCameraService;
    camera.publishFrame(preview!);
    camera.still = still!;
    app.styles.still = rendered!;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Take a photo'));
    await waitFor(tester, find.byType(ResultScreen));
    final save = find.text('Save');
    await waitFor(tester, save);
    final saveButton = find
        .ancestor(of: save, matching: find.byType(FilledButton))
        .first;
    for (var i = 0; i < 120; i++) {
      if (tester.widget<FilledButton>(saveButton).onPressed != null) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.tap(save);
    await app.export.saveStarted.future;
    expect(app.export.saved, hasLength(1));
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.tap(save);
    expect(app.export.saved, hasLength(1));
    app.export.finishSave.complete();
    await tester.pumpAndSettle();
    final png = app.export.saved.single;
    expect(png.take(8).toList(), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    final pngData = ByteData.sublistView(Uint8List.fromList(png));
    expect(
      (pngData.getUint32(16, Endian.big), pngData.getUint32(20, Endian.big)),
      (rendered.width, rendered.height),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final hangs in [false, true]) {
    testWidgets(
      'permission ${hangs ? 'timeout' : 'error'} restores the button',
      (tester) async {
        final permissions = TestPermissions(
          hang: hangs,
          throwOnRequest: !hangs,
        );
        await startApp(tester, permissions);
        final button = find.text('Allow camera and microphone');
        await tester.tap(button);
        for (var i = 0; i < 600; i++) {
          final buttonWidget = tester.widget<FilledButton>(
            find
                .ancestor(of: button, matching: find.byType(FilledButton))
                .first,
          );
          if (buttonWidget.onPressed != null) break;
          await tester.pump(const Duration(milliseconds: 100));
        }
        final buttonWidget = tester.widget<FilledButton>(
          find.ancestor(of: button, matching: find.byType(FilledButton)).first,
        );
        expect(buttonWidget.onPressed, isNotNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
