import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/export/export_file_type.dart';
import 'package:sonoglitch/export/export_format.dart';
import 'package:sonoglitch/export/export_layout.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/export/export_readings.dart';
import 'package:sonoglitch/export/photo_export.dart';
import 'package:sonoglitch/features/import/import_editor.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/features/result/result_export_controller.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/camera/still_source.dart';

import '../support/fakes.dart';
import '../support/style_fakes.dart';

/// Remembers the layout values of every composition.
class _ValuesExporter extends RecordingExporter {
  _ValuesExporter({
    required super.export,
    required super.log,
    required super.directory,
  });

  final seen = <ExportLayoutValues?>[];

  @override
  Future<PhotoExport> process({
    required StillSource source,
    required StillRender render,
    required ExportQuality quality,
    required ExportFormat format,
    required bool watermark,
    ExportLayout layout = ExportLayout.full,
    ExportLayoutValues? values,
    ExportFileType fileType = ExportFileType.png,
    int retainedImageBytes = 0,
    FutureOr<void> Function(int pixels)? onProgress,
    bool Function()? cancelled,
  }) {
    seen.add(values);
    return super.process(
      source: source,
      render: render,
      quality: quality,
      format: format,
      watermark: watermark,
      layout: layout,
      values: values,
      fileType: fileType,
      retainedImageBytes: retainedImageBytes,
      onProgress: onProgress,
      cancelled: cancelled,
    );
  }
}

class _Host implements ResultExportHost {
  @override
  bool mounted = true;
  @override
  void notify() {}
  @override
  Rect? get shareOrigin => null;
  @override
  void showSnack(String message) {}
  @override
  String get savedMessage => 'saved';
  @override
  String get sharedMessage => 'shared';
  @override
  String get saveFailedMessage => 'save failed';
  @override
  String get shareFailedMessage => 'share failed';
}

Future<void> _settle() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late DebugLog log;
  late ui.Image picture;
  late RecordingStills stills;
  late ImportedPhoto photo;
  late ImportEditor editor;

  ImportedPhoto makePhoto({double light = 0.42}) => ImportedPhoto(
    source: CloningSource(picture, width: 12000, height: 8000),
    preview: picture.clone(),
    initialLight: light,
  );

  setUp(() async {
    log = DebugLog();
    picture = await buildTestImage(width: 24, height: 12);
    stills = RecordingStills(picture);
    photo = makePhoto();
    editor = ImportEditor(
      photo: photo,
      stills: stills,
      log: log,
      random: math.Random(7),
    );
    await _settle();
  });

  tearDown(() {
    editor.dispose();
    photo.dispose();
  });

  group('the starting values', () {
    test('light starts at the photo, noise and motion at zero', () {
      expect(editor.noise, 0);
      expect(editor.light, 0.42);
      expect(editor.motion, 0);
      expect(editor.style.id, kStyles.first.id);
    });

    test('the ambient holds only the three controls and a seed', () {
      final ambient = editor.ambient;
      expect(ambient.noise, 0);
      expect(ambient.light, 0.42);
      expect(ambient.motion, 0);
      expect(ambient.seed, editor.seed);
      expect(ambient.seed, inInclusiveRange(0, 1));
      // Nothing is measured: no readings, no spectrum, no capture identity.
      expect(ambient.rawDb, isNull);
      expect(ambient.rawLux, isNull);
      expect(ambient.rawAccel, isNull);
      expect(ambient.rawLuma, isNull);
      expect((ambient.bass, ambient.mid, ambient.treble), (0, 0, 0));
      expect(ambient.captureSignature, isNull);
      expect(ambient.identity, isNull);
    });

    test(
      'the seed and the time are chosen once for the whole import',
      () async {
        final seed = editor.seed;
        final time = editor.time;
        editor.setNoise(.8);
        editor.selectStyle(kStyles[1]);
        await _settle();
        expect(editor.seed, seed);
        expect(editor.time, time);
        expect(stills.calls.every((call) => call.time == time), isTrue);
        expect(stills.calls.every((call) => call.ambient.seed == seed), isTrue);
      },
    );

    test(
      'the controls clamp to 0..1 and ignore a value that is not a number',
      () {
        editor.setNoise(4);
        editor.setLight(-3);
        editor.setMotion(double.nan);
        expect(editor.noise, 1);
        expect(editor.light, 0);
        expect(editor.motion, 0);
      },
    );

    test('a style that is not in the app falls back to the first one', () {
      final other = ImportEditor(
        photo: photo,
        stills: stills,
        log: log,
        styleId: 'datamosh',
      );
      addTearDown(other.dispose);
      expect(other.style.id, kStyles.first.id);
      final prism = ImportEditor(
        photo: photo,
        stills: stills,
        log: log,
        styleId: 'prism',
      );
      addTearDown(prism.dispose);
      expect(prism.style.id, 'prism');
    });
  });

  group('the preview', () {
    test('it is drawn with the values and the style that are set', () async {
      editor.setNoise(.5);
      editor.selectStyle(kStyles[2]);
      await _settle();
      final last = stills.calls.last;
      expect(last.styleId, kStyles[2].id);
      expect(last.ambient.noise, .5);
      expect(last.maxSide, importEditorPreviewSide);
      expect(editor.drawn, isNotNull);
    });

    test('only one draw runs at a time and the newest values win', () async {
      final gate = Completer<void>();
      stills.gates[editor.style.id] = gate;
      editor.setNoise(.1);
      editor.setNoise(.2);
      editor.setNoise(.3);
      await _settle();
      // One draw is waiting on the gate; the others are not queued.
      expect(stills.maxActive, 1);
      gate.complete();
      await _settle();
      expect(stills.calls.last.ambient.noise, .3);
      expect(stills.maxActive, 1);
      // The values in between were skipped.
      expect(stills.calls.map((c) => c.ambient.noise), isNot(contains(.2)));
    });

    test(
      'a draw that fails is reported and the next one still works',
      () async {
        stills.failing.add(editor.style.id);
        editor.setNoise(.4);
        await _settle();
        expect(editor.renderFailed, isTrue);
        stills.failing.clear();
        editor.setNoise(.5);
        await _settle();
        expect(editor.renderFailed, isFalse);
        expect(editor.drawn, isNotNull);
      },
    );

    test(
      'the picture that is replaced is released, and the last on dispose',
      () async {
        editor.setNoise(.4);
        await _settle();
        final first = editor.drawn!;
        editor.setNoise(.6);
        await _settle();
        expect(first.debugDisposed, isTrue);
        final second = editor.drawn!;
        expect(second.debugDisposed, isFalse);
        editor.dispose();
        expect(second.debugDisposed, isTrue);
        // The tear down disposes it again: make a new editor to keep it legal.
        editor = ImportEditor(photo: photo, stills: stills, log: log);
      },
    );
  });

  group('the shutter', () {
    test('freezing copies the values and nothing reaches them later', () async {
      editor.setNoise(.4);
      editor.setLight(.7);
      editor.setMotion(.2);
      editor.selectStyle(kStyles[1]);
      final result = editor.freeze(quality: ExportQuality.high);

      editor.setNoise(.9);
      editor.setLight(.1);
      editor.setMotion(.9);
      editor.selectStyle(kStyles[2]);
      await _settle();

      expect(result.imported, isTrue);
      expect(result.styleId, kStyles[1].id);
      expect(result.quality, ExportQuality.high);
      expect(result.ambient.noise, .4);
      expect(result.ambient.light, .7);
      expect(result.ambient.motion, .2);
      expect(result.time, editor.time);
      expect(result.source, same(photo.source));
      expect(result.context, isNull);

      // The render of the result uses the frozen values, not the live ones.
      stills.calls.clear();
      final input = await picture.clone().toByteData();
      expect(input, isNotNull);
      final image = await result.render!(picture, 2048);
      addTearDown(image.dispose);
      final call = stills.calls.single;
      expect(call.styleId, kStyles[1].id);
      expect(identical(call.ambient, result.ambient), isTrue);
      expect(call.ambient.noise, .4);
      expect(call.time, editor.time);
      expect(call.maxSide, 2048);
    });

    test('each freeze is its own shutter', () {
      editor.setNoise(.3);
      final first = editor.freeze(quality: ExportQuality.standard);
      editor.setNoise(.6);
      final second = editor.freeze(quality: ExportQuality.maximum);
      expect(first.ambient.noise, .3);
      expect(second.ambient.noise, .6);
      expect(second.quality, ExportQuality.maximum);
      // Same import: same seed and time.
      expect(second.ambient.seed, first.ambient.seed);
      expect(second.time, first.time);
    });

    group('the export of the frozen photo', () {
      late Directory directory;
      late FakeExportService export;
      late _ValuesExporter exporter;
      late AppSettings settings;
      late ResultExportController controller;

      setUp(() async {
        directory = Directory.systemTemp.createTempSync('sonoglitch_import_');
        export = FakeExportService(log: log, directory: directory);
        exporter = _ValuesExporter(
          export: export,
          log: log,
          directory: directory,
        );
        settings = AppSettings(store: InMemoryPreferencesStore());
        await settings.load();
      });

      tearDown(() {
        controller.dispose();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

      late CaptureResult frozen;

      ResultExportController open(ImportEditor from) {
        final result = frozen = from.freeze(quality: ExportQuality.high);
        stills.calls.clear();
        return controller = ResultExportController(
          result: result,
          export: export,
          settings: settings,
          log: log,
          capture: CaptureMetrics(),
          host: _Host(),
          photoExporter: exporter,
          styleStills: stills,
        )..initialize();
      }

      test('the export draws the values that were fixed at Apply', () async {
        editor.setNoise(.35);
        editor.setLight(.6);
        editor.setMotion(.25);
        controller = open(editor);
        // The person keeps moving the sliders behind the result.
        editor.setNoise(1);
        editor.setLight(0);
        editor.setMotion(1);
        await _settle();

        expect(controller.ready, isTrue);
        // The draws of the export carry the frozen object itself; the ones of
        // the preview of the screen behind carry the live values.
        List<StillCall> exported() => stills.calls
            .where(
              (call) =>
                  identical(call.ambient, frozen.ambient) &&
                  call.maxSide == 1024,
            )
            .toList();
        final first = exported().single;
        expect(first.styleId, editor.style.id);
        expect(first.ambient.noise, .35);
        expect(first.ambient.light, .6);
        expect(first.ambient.motion, .25);
        expect(first.time, editor.time);
        expect(exporter.calls.single.styleName, editor.style.name);
        expect(editor.noise, 1);

        // Another style of the same photo reuses the same frozen values.
        controller.selectStyle(kStyles[1].id);
        await _settle();
        final other = exported().last;
        expect(other.styleId, kStyles[1].id);
        expect(other.ambient.noise, .35);
        expect(other.ambient.light, .6);
        expect(other.ambient.motion, .25);
        expect(other.ambient.seed, editor.seed);
      });

      test('no sound, spectrum or context is ever put in the export', () async {
        controller = open(editor);
        await _settle();
        // Even a remembered "full" readings mode and context line.
        await settings.setExportReadingsMode(ExportReadingsMode.full);
        await settings.setContextLineEnabled(true);
        await _settle();
        controller.selectLayout(ExportLayout.poster);
        await _settle();

        expect(exporter.seen, isNotEmpty);
        for (final values in exporter.seen) {
          expect(values!.noiseDb, isNull);
          expect(values.baselineDb, isNull);
          expect(values.lux, isNull);
          expect(values.accel, isNull);
          expect(values.spectrumAvailable, isFalse);
          expect(values.context, isNull);
          expect(values.photoId, isNull);
          expect(values.readingsMode, ExportReadingsMode.hidden);
          expect(readingsOf(values), isEmpty);
        }
      });

      test(
        'the sound strip is not offered and a remembered one becomes full',
        () async {
          await settings.setExportLayout(ExportLayout.soundStrip);
          controller = open(editor);
          await _settle();
          expect(controller.imported, isTrue);
          expect(controller.layouts, [ExportLayout.full, ExportLayout.poster]);
          expect(controller.layout, ExportLayout.full);
          controller.selectLayout(ExportLayout.soundStrip);
          await _settle();
          expect(controller.layout, ExportLayout.full);
          controller.selectLayout(ExportLayout.poster);
          await _settle();
          expect(controller.layout, ExportLayout.poster);
          // The readings selector has nothing to select.
          controller.selectReadingsMode(ExportReadingsMode.full);
          expect(controller.readingsMode, ExportReadingsMode.hidden);
        },
      );
    });
  });
}
