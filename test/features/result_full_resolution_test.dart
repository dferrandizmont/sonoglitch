import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/camera/still_source.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/export/export_file_type.dart';
import 'package:sonoglitch/export/export_format.dart';
import 'package:sonoglitch/export/export_layout.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/export/photo_export.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/result/result_picture.dart';
import 'package:sonoglitch/features/result/result_screen.dart';
import 'package:sonoglitch/features/result/result_style_stills.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/theme/glitch_loader.dart';

import '../support/fakes.dart';
import '../support/style_fakes.dart';

class Original extends Fake implements StillSource {}

class BurstOriginal extends Fake implements StillSource {
  BurstOriginal(this.image, {this.file, this.thumbnailGate});
  final ui.Image image;
  final File? file;
  final Completer<void>? thumbnailGate;
  final sizes = <(int, int)>[];

  @override
  int get width => 4000;
  @override
  int get height => 3000;

  @override
  Future<ui.Image> decode(int width, int height) async {
    sizes.add((width, height));
    if (width == 144) await thumbnailGate?.future;
    expect(file?.existsSync(), isNot(false));
    return image.clone();
  }
}

class BurstGallery extends FakeExportService {
  BurstGallery({required super.log, required super.directory});

  final attempted = <File>[];
  Completer<void>? gate;
  int? failAttempt;

  @override
  Future<void> saveToGallery(File file) async {
    final attempt = attempted.length;
    attempted.add(file);
    await gate?.future;
    expect(file.existsSync(), isTrue);
    if (attempt == failAttempt) throw StateError('Gallery write failed');
    await super.saveToGallery(file);
  }
}

class ControlledExporter extends PhotoExporter {
  ControlledExporter({
    required super.export,
    required super.log,
    required this.photo,
  });
  final PhotoExport photo;
  final gate = Completer<void>();
  final formats = <ExportFormat>[];
  final retainedBytes = <int>[];
  PhotoExport? replacement;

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
    FutureOr<void> Function(int)? onProgress,
    bool Function()? cancelled,
  }) async {
    expect(quality, ExportQuality.high);
    formats.add(format);
    retainedBytes.add(retainedImageBytes);
    await onProgress?.call(12000000);
    await gate.future;
    return replacement ?? photo;
  }
}

class QueuedExporter extends PhotoExporter {
  QueuedExporter({required super.export, required super.log});
  final photos = <PhotoExport>[];
  final gates = <Completer<void>?>[];
  final inputs = <(ExportFormat, ExportQuality, bool, ExportFileType)>[];
  final sources = <StillSource>[];
  final cancellations = <bool Function()?>[];
  int active = 0;
  int maxActive = 0;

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
    FutureOr<void> Function(int)? onProgress,
    bool Function()? cancelled,
  }) async {
    final index = inputs.length;
    inputs.add((format, quality, watermark, fileType));
    sources.add(source);
    cancellations.add(cancelled);
    active++;
    if (active > maxActive) maxActive = active;
    try {
      if (index < gates.length) await gates[index]?.future;
      return photos[index];
    } finally {
      active--;
    }
  }
}

/// Taps a chip of the controls, which may be below the strip of styles.
Future<void> tapChip(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

void main() {
  late Directory burstDirectory;
  late BurstGallery gallery;
  late QueuedExporter burstPipeline;
  late List<BurstOriginal> burstSources;
  late List<CaptureResult> burstFrames;
  late ui.Image burstImage;

  Future<void> buildBurst(
    WidgetTester tester, {
    Completer<void>? thumbnailGate,
    String styleId = 'static',
    int exportCount = 4,
  }) async {
    burstDirectory = Directory.systemTemp.createTempSync('result_burst_test_');
    final directory = burstDirectory;
    addTearDown(() => directory.deleteSync(recursive: true));
    final log = DebugLog();
    gallery = BurstGallery(log: log, directory: directory);
    burstPipeline = QueuedExporter(export: gallery, log: log);
    burstImage = (await tester.runAsync(buildTestImage))!;
    addTearDown(burstImage.dispose);
    burstSources = [
      for (var index = 0; index < 3; index++)
        BurstOriginal(
          burstImage,
          file: File('${directory.path}/original_$index.jpg')
            ..writeAsStringSync('original $index'),
          thumbnailGate: index == 0 ? thumbnailGate : null,
        ),
    ];
    burstFrames = [
      for (final source in burstSources)
        CaptureResult.source(
          source: source,
          render: (image, _) async => image.clone(),
          quality: ExportQuality.high,
          ambient: AmbientState.calm,
          styleId: styleId,
        ),
    ];
    for (var index = 0; index < exportCount; index++) {
      final image = burstImage.clone();
      addTearDown(() {
        if (!image.debugDisposed) image.dispose();
      });
      final file = File('${directory.path}/export_$index.png')
        ..writeAsStringSync('export $index');
      burstPipeline.photos.add(
        PhotoExport(image, file, {
          'width': image.width,
          'height': image.height,
          'decodeMs': 1.0,
          'renderMs': 1.0,
          'encodeMs': 1.0,
        }),
      );
    }
  }

  Future<void> openBurst(
    WidgetTester tester, {
    StyleStills? stills,
    Locale locale = const Locale('en'),
    bool incomplete = false,
  }) async {
    final settings = AppSettings(store: InMemoryPreferencesStore());
    await settings.load();
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                Future<void>? cleanup;
                final route = MaterialPageRoute<void>(
                  builder: (_) => ResultScreen(
                    result: burstFrames.first,
                    burst: burstFrames,
                    burstIncomplete: incomplete,
                    onClosing: (work) => cleanup = work,
                    export: gallery,
                    photoExporter: burstPipeline,
                    styleStills: stills ?? NoStills(),
                    settings: settings,
                    log: gallery.log,
                    capture: CaptureMetrics(),
                  ),
                );
                await Navigator.of(context).push(route);
                await route.completed;
                await cleanup;
                for (final source in burstSources) {
                  source.file!.deleteSync();
                }
              },
              child: const Text('Open burst'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open burst'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Save all retries only failed frames and reports totals in Spanish',
    (tester) async {
      await buildBurst(tester);
      await openBurst(tester, locale: const Locale('es'), incomplete: true);
      expect(
        find.text('No se han podido hacer todas las fotos.'),
        findsOneWidget,
      );
      gallery.failAttempt = 1;
      await tester.tap(find.text('Guardar todas'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Se guardaron 2 de 3. Toca Guardar todas para reintentar las demás.',
        ),
        findsOneWidget,
      );
      expect(burstPipeline.sources, burstSources);
      expect(gallery.saved, 2);
      expect(burstPipeline.photos[2].file.existsSync(), isFalse);

      await tester.tap(find.text('Guardar todas'));
      await tester.pumpAndSettle();
      expect(find.text('3 fotos guardadas.'), findsOneWidget);
      expect(burstPipeline.sources, [...burstSources, burstSources[1]]);
      expect(gallery.saved, 3);
      expect(
        gallery.attempted,
        burstPipeline.photos.map((photo) => photo.file),
      );
      expect(burstPipeline.photos.last.file.existsSync(), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Save all exports every frame again after a crop change', (
    tester,
  ) async {
    await buildBurst(tester, exportCount: 6);
    await openBurst(tester);
    gallery.failAttempt = 1;
    await tester.tap(find.text('Save all'));
    await tester.pumpAndSettle();
    expect(
      find.text('2 of 3 saved. Tap Save all to retry the rest.'),
      findsOneWidget,
    );
    expect(burstPipeline.sources, burstSources);
    expect(gallery.saved, 2);

    await tapChip(tester, find.text('Square 1:1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save all'));
    await tester.pumpAndSettle();
    expect(find.text('3 photos saved.'), findsOneWidget);
    expect(burstPipeline.sources, [...burstSources, ...burstSources]);
    expect(burstPipeline.inputs.skip(3).map((input) => input.$1), [
      ExportFormat.square,
      ExportFormat.square,
      ExportFormat.square,
    ]);
    expect(gallery.attempted.skip(3), [
      for (final photo in burstPipeline.photos.skip(3)) photo.file,
    ]);
    expect(gallery.saved, 5);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Save all waits for active thumbnail decoding and rendering', (
    tester,
  ) async {
    final thumbnail = Completer<void>();
    final style = Completer<void>();
    final styleId = kStyles.first.id;
    await buildBurst(tester, thumbnailGate: thumbnail, styleId: styleId);
    final stills = RecordingStills(burstImage)..gates[styleId] = style;
    addTearDown(stills.dispose);
    await openBurst(tester, stills: stills);
    expect(stills.active, 1);
    expect(burstSources[1].sizes, isEmpty);

    gallery.gate = Completer<void>();
    await tester.tap(find.text('Save all'));
    await tester.pump();
    expect(find.byType(GlitchLoader), findsOneWidget);
    expect(gallery.attempted, isEmpty);
    style.complete();
    await tester.pump();
    expect(stills.active, 0);
    expect(gallery.attempted, isEmpty);
    thumbnail.complete();
    await tester.pump();
    expect(gallery.attempted, hasLength(1));
    expect(stills.calls, hasLength(1));

    gallery.gate!.complete();
    await tester.pumpAndSettle();
    expect(gallery.saved, 3);
    expect(stills.calls.length, greaterThan(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (label, exit) in [
    ('Save', 'system Back'),
    ('Save all', 'app-bar Back'),
    ('Save all', 'Retake'),
  ]) {
    testWidgets('$exit waits until $label releases the gallery file', (
      tester,
    ) async {
      await buildBurst(tester);
      await openBurst(tester);
      gallery.gate = Completer<void>();
      await tester.tap(find.text(label));
      await tester.pump();
      expect(gallery.attempted, hasLength(1));
      final file = gallery.attempted.single;
      final back = find.widgetWithIcon(IconButton, Icons.arrow_back);
      final retake = find.widgetWithText(TextButton, 'Retake');
      expect(tester.widget<IconButton>(back).onPressed, isNull);
      expect(tester.widget<TextButton>(retake).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(file.existsSync(), isTrue);
      expect(burstSources.every((source) => source.file!.existsSync()), isTrue);

      gallery.gate!.complete();
      await tester.pumpAndSettle();
      expect(gallery.saved, label == 'Save' ? 1 : 3);
      switch (exit) {
        case 'system Back':
          await tester.binding.handlePopRoute();
        case 'app-bar Back':
          await tester.tap(back);
        case 'Retake':
          await tester.tap(retake);
      }
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsNothing);
      expect(file.existsSync(), isFalse);
      expect(
        burstSources.every((source) => !source.file!.existsSync()),
        isTrue,
      );
    });
  }

  testWidgets(
    'a burst shows and saves its selection and exports all in order',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'sonoglitch_result_burst_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final log = DebugLog();
      final export = FakeExportService(log: log, directory: directory);
      final pipeline = QueuedExporter(export: export, log: log);
      final original = (await tester.runAsync(buildTestImage))!;
      addTearDown(original.dispose);
      final sources = [
        for (var index = 0; index < 3; index++) BurstOriginal(original),
      ];
      final frames = [
        for (final source in sources)
          CaptureResult.source(
            source: source,
            render: (_, _) async => throw StateError('Fake exporter'),
            quality: ExportQuality.high,
            ambient: AmbientState.calm,
            styleId: 'static',
          ),
      ];
      for (var index = 0; index < 4; index++) {
        final image = (await tester.runAsync(
          () => buildTestImage(width: 40 + index),
        ))!;
        addTearDown(() {
          if (!image.debugDisposed) image.dispose();
        });
        final file = File('${directory.path}/sonoglitch_$index.png')
          ..writeAsStringSync('export $index');
        pipeline.photos.add(
          PhotoExport(image, file, {
            'width': image.width,
            'height': image.height,
            'decodeMs': 1.0,
            'renderMs': 1.0,
            'encodeMs': 1.0,
          }),
        );
      }
      final settings = AppSettings(store: InMemoryPreferencesStore());
      await settings.load();
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ResultScreen(
            result: frames.first,
            burst: frames,
            export: export,
            photoExporter: pipeline,
            styleStills: NoStills(),
            settings: settings,
            log: log,
            capture: CaptureMetrics(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final source in sources) {
        expect(source.sizes, contains((144, 108)));
      }
      await tester.tap(find.byKey(const ValueKey('res-burst-2')));
      await tester.pumpAndSettle();
      expect(pipeline.sources, [sources[0], sources[2]]);
      expect(
        tester.widget<ResultPicture>(find.byType(ResultPicture)).composed,
        pipeline.photos[1].image,
      );

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(export.savedFiles, [pipeline.photos[1].file]);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save all'));
      await tester.pumpAndSettle();
      expect(pipeline.sources, [
        sources[0],
        sources[2],
        sources[0],
        sources[1],
      ]);
      expect(pipeline.maxActive, 1);
      expect(export.savedFiles, [
        pipeline.photos[1].file,
        pipeline.photos[2].file,
        pipeline.photos[3].file,
        pipeline.photos[1].file,
      ]);
      expect(
        pipeline.photos.skip(2).every((photo) => !photo.file.existsSync()),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  for (final change in ['cached return', 'rapid misses', 'settings']) {
    testWidgets(
      'full-resolution queue handles $change without overlapping allocations',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'sonoglitch_queue_',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final log = DebugLog();
        final export = FakeExportService(log: log, directory: directory);
        final pipeline = QueuedExporter(export: export, log: log);
        for (var i = 0; i < 2; i++) {
          final image = (await tester.runAsync(
            () => buildTestImage(width: 40 + i, height: 30),
          ))!;
          addTearDown(() {
            if (!image.debugDisposed) image.dispose();
          });
          final file = File('${directory.path}/sonoglitch_$i.png')
            ..writeAsStringSync('full-size output');
          pipeline.photos.add(
            PhotoExport(image, file, {
              'width': 4000 + i,
              'height': 3000,
              'decodeMs': 1.0,
              'renderMs': 1.0,
              'encodeMs': 1.0,
            }),
          );
        }
        final gate = Completer<void>();
        pipeline.gates.addAll(
          change == 'cached return' ? [null, gate] : [gate, null],
        );
        final settings = AppSettings(store: InMemoryPreferencesStore());
        await settings.load();
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ResultScreen(
              result: CaptureResult.source(
                source: Original(),
                render: (_, _) async => throw StateError('Fake exporter'),
                quality: ExportQuality.high,
                ambient: AmbientState.calm,
                styleId: 'static',
              ),
              export: export,
              photoExporter: pipeline,
              styleStills: NoStills(),
              settings: settings,
              log: log,
              capture: CaptureMetrics(),
            ),
          ),
        );
        await tester.pump();
        if (change == 'settings') {
          await settings.setWatermarkEnabled(false);
          await settings.setExportQuality(ExportQuality.standard);
          await settings.setFileType(ExportFileType.jpeg);
          await tester.pump();
        } else {
          await tapChip(tester, find.text('Square 1:1'));
          await tester.pump();
          await tapChip(
            tester,
            find.text(change == 'cached return' ? 'Original' : 'Portrait 4:5'),
          );
          await tester.pump();
        }
        expect(pipeline.maxActive, 1);
        if (change == 'cached return') {
          expect(pipeline.inputs, hasLength(2));
          expect(
            tester.widget<RawImage>(find.byType(RawImage)).image,
            pipeline.photos[0].image,
          );
          expect(pipeline.cancellations[1]!(), isTrue);
        } else {
          expect(pipeline.inputs, hasLength(1));
          expect(pipeline.cancellations[0]!(), isTrue);
        }
        gate.complete();
        await tester.pump();
        expect(pipeline.maxActive, 1);
        expect(pipeline.inputs, hasLength(2));
        final staleIndex = change == 'cached return' ? 1 : 0;
        final appliedIndex = 1 - staleIndex;
        expect(pipeline.photos[staleIndex].image.debugDisposed, isTrue);
        expect(pipeline.photos[staleIndex].file.existsSync(), isFalse);
        expect(
          tester.widget<RawImage>(find.byType(RawImage)).image,
          pipeline.photos[appliedIndex].image,
        );
        if (change == 'settings') {
          expect(pipeline.inputs, [
            (
              ExportFormat.original,
              ExportQuality.high,
              true,
              ExportFileType.png,
            ),
            (
              ExportFormat.original,
              ExportQuality.standard,
              false,
              ExportFileType.jpeg,
            ),
          ]);
        } else if (change == 'rapid misses') {
          expect(pipeline.inputs.map((input) => input.$1), [
            ExportFormat.original,
            ExportFormat.portrait,
          ]);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        expect(
          pipeline.photos.every((photo) => photo.image.debugDisposed),
          isTrue,
        );
        expect(
          pipeline.photos.every((photo) => !photo.file.existsSync()),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final action in ['Save', 'Share', 'Close', 'Change format']) {
    testWidgets(
      'original-source export: $action uses the full file and owns cleanup',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'sonoglitch_result_',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final preview = (await tester.runAsync(
          () => buildTestImage(width: 4, height: 3),
        ))!;
        final file = File('${directory.path}/full_4000x3000.png')
          ..writeAsStringSync('full 12 MP PNG');
        final log = DebugLog();
        final export = FakeExportService(log: log, directory: directory);
        final photo = PhotoExport(preview, file, {
          'width': 4000,
          'height': 3000,
          'decodeMs': 20.0,
          'renderMs': 30.0,
          'encodeMs': 40.0,
        });
        final pipeline = ControlledExporter(
          export: export,
          log: log,
          photo: photo,
        );
        final capture = CaptureMetrics();
        var released = false;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ResultScreen(
              result: CaptureResult.source(
                source: Original(),
                quality: ExportQuality.high,
                render: (_, _) async =>
                    throw StateError('The fake exporter owns rendering'),
                ambient: AmbientState.calm,
                styleId: 'static',
              ),
              export: export,
              photoExporter: pipeline,
              styleStills: NoStills(),
              settings: AppSettings(store: InMemoryPreferencesStore()),
              log: log,
              capture: capture,
              onSourceReleased: () => released = true,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Processing 12.0 MP…'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
              .onPressed,
          isNull,
        );
        if (action == 'Close') {
          await tester.pumpWidget(const SizedBox.shrink());
          expect(released, isFalse);
          pipeline.gate.complete();
          await tester.pump();
          expect(released, isTrue);
          expect(file.existsSync(), isFalse);
          return;
        }
        pipeline.gate.complete();
        await tester.pump();
        expect(find.text('Processing 12.0 MP…'), findsNothing);
        expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 4);
        expect(capture.value.toJson()['width'], 4000);
        expect(capture.value.toJson()['height'], 3000);
        expect(pipeline.retainedBytes, [0]);
        if (action == 'Change format') {
          final replacement = (await tester.runAsync(
            () => buildTestImage(width: 3, height: 3),
          ))!;
          final replacementFile = File('${directory.path}/square.png')
            ..writeAsStringSync('replacement');
          pipeline.replacement = PhotoExport(replacement, replacementFile, {
            ...photo.metadata,
            'width': 3000,
          });
          await tapChip(tester, find.text('Square 1:1'));
          await tester.pump();
          await tester.pump();
          expect(pipeline.formats, [
            ExportFormat.original,
            ExportFormat.square,
          ]);
          expect(pipeline.retainedBytes, [0, 4 * 3 * 4]);
          expect(
            tester.widget<RawImage>(find.byType(RawImage)).image,
            replacement,
          );
          expect(file.existsSync(), isTrue);
          await tapChip(tester, find.text('Original'));
          await tester.pump();
          expect(pipeline.formats, [
            ExportFormat.original,
            ExportFormat.square,
          ]);
          expect(tester.widget<RawImage>(find.byType(RawImage)).image, preview);
          expect(capture.value.toJson()['width'], 4000);
          await tester.tap(find.text('Share'));
          await tester.pump();
          expect(export.sharedFiles.single, file);
          await tester.pumpWidget(const SizedBox.shrink());
          expect(released, isTrue);
          expect(replacementFile.existsSync(), isFalse);
          return;
        }
        await tester.tap(find.text(action));
        await tester.pump();
        final received = action == 'Save'
            ? export.savedFiles
            : export.sharedFiles;
        expect(received.single.path, file.path);
        expect(
          export.composed,
          isEmpty,
          reason: 'No second render or thumbnail encoding',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        expect(released, isTrue);
      },
    );
  }
}
