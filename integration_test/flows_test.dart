import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
// The picker platform interface is already used by the app's picker.
// ignore: depend_on_referenced_packages
import 'package:image_picker_android/image_picker_android.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:sonoglitch/features/import/import_screen.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/features/result/result_screen.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_screen.dart';

import '../test/support/fakes.dart';
import '../test/support/import_fakes.dart';
import 'baseline_test.dart' as harness;

class TestPickerPlatform extends ImagePickerAndroid {
  TestPickerPlatform(this.picker);
  final FakePhotoPicker picker;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    final bytes = await picker.pick();
    return bytes == null ? null : XFile.fromData(bytes, name: 'photo.jpg');
  }

  @override
  Future<LostDataResponse> getLostData() async => LostDataResponse.empty();
}

// A 4x4 mid-grey JPEG generated with Pillow, quality 75.
const greyJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAEAAQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwAooooA/9k=';

Future<void> openCamera(WidgetTester tester) async {
  await tester.tap(find.text('Allow camera and microphone'));
  await harness.waitFor(tester, find.byType(ViewfinderScreen));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('self-timer cancels or captures once at zero', (tester) async {
    final app = await harness.startApp(tester, harness.TestPermissions());
    final camera = app.camera as FakeCameraService;
    await openCamera(tester);
    camera.publishFrame((await tester.runAsync(buildTestImage))!);
    camera.still = (await tester.runAsync(buildTestImage))!;
    app.styles.still = (await tester.runAsync(buildTestImage))!;
    await tester.pump(const Duration(milliseconds: 500));
    final timer = find.byKey(const ValueKey('vf-timer')).hitTestable();
    final shutter = find.byKey(const ValueKey('vf-shutter')).hitTestable();
    final countdown = find.byKey(const ValueKey('vf-countdown'));
    await harness.waitFor(tester, timer);
    await tester.tap(timer);
    await harness.waitFor(tester, find.text('3s'));
    await tester.tap(shutter);
    await harness.waitFor(tester, countdown);
    expect(camera.captures, 0);
    await tester.tap(shutter);
    await tester.pump(const Duration(seconds: 4));
    expect(countdown, findsNothing);
    expect(camera.captures, 0);

    await tester.tap(shutter);
    await harness.waitFor(tester, countdown);
    // Integration tests use wall time, so allow the app's timer to reach zero.
    await harness.waitFor(tester, find.byType(ResultScreen));
    expect(camera.captures, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(camera.captures, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('torch and zoom reach the camera taking the still', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'sonoglitch_controls',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final image = (await tester.runAsync(buildTestImage))!;
    final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    ))!;
    image.dispose();
    final file = File('${directory.path}/still.png');
    await file.writeAsBytes(data.buffer.asUint8List());
    final devices = <FakeCameraDevice>[];
    const back = CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 0,
    );
    final app = await harness.startApp(
      tester,
      harness.TestPermissions(),
      cameraFactory: (light, log) => CameraService(
        light: light,
        log: log,
        preserveSourceOrientation: true,
        lister: () async => [back],
        deviceFactory: (_, _) {
          final device = FakeCameraDevice(picturePath: file.path);
          devices.add(device);
          return device;
        },
      ),
    );
    await openCamera(tester);
    final torch = find.byKey(const ValueKey('vf-torch'));
    final zoom = find.byKey(const ValueKey('vf-zoom'));
    await harness.waitFor(tester, torch);
    expect(zoom, findsOneWidget);
    await tester.tap(torch);
    await tester.pump(const Duration(milliseconds: 300));
    expect(devices.first.torchCommands, contains(true));
    await tester.tap(zoom);
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.camera.controls.value.zoom, 2);
    await tester.tap(zoom);
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.camera.controls.value.zoom, 1);
    await tester.tap(zoom);
    await tester.pump(const Duration(milliseconds: 300));
    app.styles.still = (await tester.runAsync(buildTestImage))!;
    await tester.tap(find.byTooltip('Take a photo'));
    await harness.waitFor(tester, find.byType(ResultScreen));
    expect(devices.expand((device) => device.shotZooms), [2]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('demo requests permission only after Use the camera', (
    tester,
  ) async {
    final permissions = harness.TestPermissions(grant: false);
    await harness.startApp(tester, permissions);
    await tester.tap(find.text('Try a demo'));
    await harness.waitFor(
      tester,
      find.text('Demo: simulated sound, light and movement'),
    );
    expect(permissions.requests, 0);
    await tester.tap(find.text('Use the camera'));
    await harness.waitFor(tester, find.text('Allow camera and microphone'));
    expect(permissions.requests, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('import a photo, apply and save once', (tester) async {
    final picker = FakePhotoPicker(bytes: base64Decode(greyJpeg));
    final previous = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = TestPickerPlatform(picker);
    addTearDown(() => ImagePickerPlatform.instance = previous);
    final app = await harness.startApp(tester, harness.TestPermissions());
    await openCamera(tester);
    await tester.tap(find.byKey(const ValueKey('vf-import')));
    await harness.waitFor(tester, find.byType(ImportScreen));
    expect(picker.calls, 1);
    final light = tester.widget<ImportLevelSlider>(
      find.byWidgetPredicate(
        (widget) => widget is ImportLevelSlider && widget.label == 'Light',
      ),
    );
    expect(light.value, closeTo(0.5, 0.02));
    final apply = find.text('Apply');
    await harness.waitFor(tester, apply);
    final button = find
        .ancestor(of: apply, matching: find.byType(FilledButton))
        .first;
    for (
      var i = 0;
      i < 120 && tester.widget<FilledButton>(button).onPressed == null;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.tap(apply);
    await harness.waitFor(tester, find.byType(ResultScreen));
    expect(
      tester.widget<ResultScreen>(find.byType(ResultScreen)).result.imported,
      isTrue,
    );
    expect(find.byKey(const ValueKey('res-readings')), findsNothing);
    final save = find.text('Save');
    await harness.waitFor(tester, save);
    final saveButton = find
        .ancestor(of: save, matching: find.byType(FilledButton))
        .first;
    for (
      var i = 0;
      i < 120 && tester.widget<FilledButton>(saveButton).onPressed == null;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.tap(save);
    await app.export.saveStarted.future;
    expect(app.export.saved, hasLength(1));
    app.export.finishSave.complete();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
