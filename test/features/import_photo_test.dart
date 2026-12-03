import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/export/export_format.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/export/export_service.dart';
import 'package:sonoglitch/export/photo_export.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/features/import/photo_importer.dart';

import '../support/exif_jpeg.dart';
import '../support/import_fakes.dart';

void main() {
  group('the brightness of a photo', () {
    test('the mean luma of flat pixels follows the three channels', () {
      expect(meanLumaOfRgba(Uint8List.fromList([0, 0, 0, 255])), 0);
      expect(
        meanLumaOfRgba(Uint8List.fromList([255, 255, 255, 255])),
        closeTo(255, 0.001),
      );
      expect(
        meanLumaOfRgba(Uint8List.fromList([128, 128, 128, 255])),
        closeTo(128, 0.001),
      );
      // Green weighs the most and blue the least.
      final red = meanLumaOfRgba(Uint8List.fromList([255, 0, 0, 255]));
      final green = meanLumaOfRgba(Uint8List.fromList([0, 255, 0, 255]));
      final blue = meanLumaOfRgba(Uint8List.fromList([0, 0, 255, 255]));
      expect(green, greaterThan(red));
      expect(red, greaterThan(blue));
    });

    test('a half dark half bright picture reads the mean of both', () {
      final pixels = Uint8List.fromList([
        0, 0, 0, 255, //
        255, 255, 255, 255,
      ]);
      expect(meanLumaOfRgba(pixels), closeTo(127.5, 0.01));
    });

    test('a transparent pixel counts as black', () {
      expect(
        meanLumaOfRgba(Uint8List.fromList([255, 255, 255, 0])),
        closeTo(0, 0.001),
      );
      expect(meanLumaOfRgba(Uint8List(0)), 0);
    });

    test('the Light control starts at the brightness of the file', () async {
      final dark = await ImportedPhoto.load(
        await solidPng(16, 12, const ui.Color(0xFF000000)),
      );
      final bright = await ImportedPhoto.load(
        await solidPng(16, 12, const ui.Color(0xFFFFFFFF)),
      );
      final grey = await ImportedPhoto.load(
        await solidPng(16, 12, const ui.Color(0xFF808080)),
      );
      addTearDown(() {
        dark.dispose();
        bright.dispose();
        grey.dispose();
      });
      expect(dark.initialLight, 0);
      expect(bright.initialLight, closeTo(1, 0.001));
      // The same curve as the light of the camera frames.
      expect(grey.initialLight, closeTo(LightService.mapLuma(128), 0.002));
      expect(grey.initialLight, inExclusiveRange(0.4, 0.6));
      expect(dark.initialLight, lessThan(grey.initialLight));
      expect(grey.initialLight, lessThan(bright.initialLight));
    });

    test('the brightness is measured on the pixels of the photo', () async {
      // Dark left half, bright right half: the mean sits in the middle.
      final photo = await ImportedPhoto.load(
        await solidPng(
          32,
          16,
          const ui.Color(0xFF000000),
          rightHalf: const ui.Color(0xFFFFFFFF),
        ),
      );
      addTearDown(photo.dispose);
      expect(photo.initialLight, closeTo(LightService.mapLuma(127.5), 0.01));
    });
  });

  group('the size of the decode', () {
    test('a photo is never decoded above the cap of pixels', () {
      final (width, height) = fitWithin(12000, 8000);
      expect(width * height, lessThanOrEqualTo(ExportPlan.maxPixels));
      // The aspect ratio is kept.
      expect(width / height, closeTo(12000 / 8000, 0.01));
      // A thin panorama stays under the cap too.
      final (panoramaWidth, panoramaHeight) = fitWithin(60000, 2000);
      expect(
        panoramaWidth * panoramaHeight,
        lessThanOrEqualTo(ExportPlan.maxPixels),
      );
      expect(panoramaHeight, greaterThanOrEqualTo(1));
    });

    test('a small photo is never upscaled', () {
      expect(fitWithin(640, 480), (640, 480));
      expect(fitWithin(640, 480, maxSide: 1024), (640, 480));
    });

    test('the preview and the brightness use bounded sizes', () {
      final (width, height) = fitWithin(4000, 3000, maxSide: 1024);
      expect(math.max(width, height), 1024);
      final (smallWidth, smallHeight) = fitWithin(
        4000,
        3000,
        maxSide: importLuminanceSide,
      );
      expect(math.max(smallWidth, smallHeight), importLuminanceSide);
      expect(() => fitWithin(0, 10), throwsArgumentError);
    });

    test('a 96 MP import is planned within the 24 MP cap at every quality', () {
      for (final quality in ExportQuality.values) {
        final plan = ExportPlan.build(
          sourceWidth: 12000,
          sourceHeight: 8000,
          quality: quality,
          format: ExportFormat.original,
          textureLimit: 12000,
        );
        expect(
          plan.decodeWidth * plan.decodeHeight,
          lessThanOrEqualTo(ExportPlan.maxPixels),
          reason: '$quality',
        );
        expect(
          plan.width * plan.height,
          lessThanOrEqualTo(ExportPlan.maxPixels),
        );
      }
    });

    test('Maximum square export plans the capped full import decode', () async {
      final requests = <(int, int)>[];
      final previewBytes = await solidPng(2, 1, const ui.Color(0xFF808080));
      final photo = await ImportedPhoto.load(
        jpegWithDimensions(8000, 4000),
        decode: (_, width, height) {
          requests.add((width, height));
          if (width > importPreviewSide) throw const ExportCancelled();
          return decodeImportedBytes(previewBytes, 2, 1);
        },
      );
      addTearDown(photo.dispose);
      final log = DebugLog();
      final progress = <int>[];
      final probes = <int>[];
      final exporter = PhotoExporter(
        export: ExportService(log: log),
        log: log,
        textureProbe: (requested) async {
          probes.add(requested);
          return requested;
        },
      );
      await expectLater(
        exporter.process(
          source: photo.source,
          render: (image, _) async => image.clone(),
          quality: ExportQuality.maximum,
          format: ExportFormat.square,
          watermark: false,
          onProgress: progress.add,
        ),
        throwsA(isA<ExportCancelled>()),
      );
      expect(probes, [6928]);
      expect(requests, [(1024, 512), (6928, 3464)]);
      expect(progress, [3464 * 3464]);
    });

    test(
      'a JPEG source over 210 MP is rejected before pixel decoding',
      () async {
        await expectLater(
          ImportedPhoto.load(
            jpegWithDimensions(16000, 14000),
            decode: (_, _, _) async => fail('The decoder must not run'),
          ),
          throwsA(
            isA<ImportException>().having(
              (error) => error.cause.toString(),
              'cause',
              contains('exceeds the pixel limit'),
            ),
          ),
        );
      },
    );

    test(
      'EXIF rotation and mirror survive preview and export decode',
      () async {
        Future<List<int>> pixels(ui.Image image) async {
          final rgba = (await image.toByteData())!.buffer.asUint8List();
          return [
            for (var index = 0; index < rgba.length; index += 4) rgba[index],
          ];
        }

        final original = await ImportedPhoto.load(jpegWithOrientation(1));
        final rotated = await ImportedPhoto.load(jpegWithOrientation(6));
        final mirrored = await ImportedPhoto.load(jpegWithOrientation(5));
        for (final photo in [original, rotated, mirrored]) {
          addTearDown(photo.dispose);
        }
        expect((rotated.source.width, rotated.source.height), (2, 4));
        expect((mirrored.source.width, mirrored.source.height), (2, 4));
        final sourcePixels = await pixels(original.preview);
        expect(await pixels(rotated.preview), [
          for (var x = 0; x < 4; x++) ...[sourcePixels[4 + x], sourcePixels[x]],
        ]);
        expect(await pixels(mirrored.preview), [
          for (var x = 0; x < 4; x++) ...[sourcePixels[x], sourcePixels[4 + x]],
        ]);
        final rotatedExport = await rotated.source.decode(2, 2);
        final mirroredExport = await mirrored.source.decode(2, 2);
        addTearDown(rotatedExport.dispose);
        addTearDown(mirroredExport.dispose);
        expect((rotatedExport.width, rotatedExport.height), (2, 2));
        expect((mirroredExport.width, mirroredExport.height), (2, 2));
        final exportPixels = await pixels(rotatedExport);
        expect(exportPixels[0], isNot(exportPixels[1]));
        expect(await pixels(mirroredExport), [
          exportPixels[1],
          exportPixels[0],
          exportPixels[3],
          exportPixels[2],
        ]);
      },
    );

    test(
      'the decoder gives an image owned by the caller, never upscaled',
      () async {
        final bytes = await solidPng(32, 24, const ui.Color(0xFF336699));
        final image = await decodeImportedBytes(bytes, 4000, 3000);
        addTearDown(image.dispose);
        expect(image.width, lessThanOrEqualTo(32));
        expect(image.height, lessThanOrEqualTo(24));
        final smaller = await decodeImportedBytes(bytes, 16, 12);
        addTearDown(smaller.dispose);
        expect((smaller.width, smaller.height), (16, 12));
      },
    );

    test('the preview of a photo is bounded and owned by the photo', () async {
      final photo = await ImportedPhoto.load(
        await solidPng(2000, 1000, const ui.Color(0xFF223344)),
      );
      expect(photo.source.width, 2000);
      expect(photo.source.height, 1000);
      expect(photo.preview.width, lessThanOrEqualTo(importPreviewSide));
      expect(photo.preview.height, lessThanOrEqualTo(importPreviewSide));
      photo.dispose();
      expect(photo.preview.debugDisposed, isTrue);
    });
  });

  group('the picker and the errors', () {
    late DebugLog log;

    setUp(() => log = DebugLog());

    test('cancelling the picker gives nothing and no error', () async {
      final picker = FakePhotoPicker();
      final photo = await PhotoImporter(picker: picker, log: log).pick();
      expect(photo, isNull);
      expect(picker.calls, 1);
    });

    test('a photo that can be read becomes an imported photo', () async {
      final picker = FakePhotoPicker(
        bytes: await solidPng(20, 10, const ui.Color(0xFF808080)),
      );
      final photo = await PhotoImporter(picker: picker, log: log).pick();
      addTearDown(() => photo?.dispose());
      expect(photo, isNotNull);
      expect(photo!.source.width, 20);
      expect(photo.source.height, 10);
    });

    test('a file that is not a picture is an import error', () async {
      final picker = FakePhotoPicker(
        bytes: Uint8List.fromList(List<int>.filled(64, 7)),
      );
      await expectLater(
        PhotoImporter(picker: picker, log: log).pick(),
        throwsA(isA<ImportException>()),
      );
    });

    test('an empty file is an import error', () async {
      final picker = FakePhotoPicker(bytes: Uint8List(0));
      await expectLater(
        PhotoImporter(picker: picker, log: log).pick(),
        throwsA(isA<ImportException>()),
      );
    });

    test('a picker that fails is an import error, not a crash', () async {
      final picker = FakePhotoPicker(
        error: PlatformException(code: 'photo_access_denied'),
      );
      await expectLater(
        PhotoImporter(picker: picker, log: log).pick(),
        throwsA(isA<ImportException>()),
      );
    });

    test('preview and brightness share a single source decode', () async {
      final bytes = await solidPng(
        200,
        100,
        const ui.Color(0xFF000000),
        rightHalf: const ui.Color(0xFFFFFFFF),
      );
      final requests = <(int, int)>[];
      final photo = await ImportedPhoto.load(
        bytes,
        decode: (data, width, height) {
          requests.add((width, height));
          return decodeImportedBytes(data, width, height);
        },
      );
      addTearDown(photo.dispose);
      expect(requests, [(200, 100)]);
      expect(photo.initialLight, closeTo(LightService.mapLuma(127.5), 0.01));
    });
  });

  test('JPEG sources get a higher pixel limit than other formats', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
    expect(maxSourcePixelsFor(jpeg), greaterThanOrEqualTo(200000000));
    expect(maxSourcePixelsFor(png), lessThanOrEqualTo(50000000));
    expect(maxSourcePixelsFor(Uint8List(0)), lessThanOrEqualTo(50000000));
  });
}
