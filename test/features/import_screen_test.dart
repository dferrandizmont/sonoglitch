import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/export/export_format.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/features/import/import_editor.dart';
import 'package:sonoglitch/features/import/import_screen.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/result/result_screen.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/routes.dart';
import 'package:sonoglitch/theme/app_theme.dart';

import '../support/fakes.dart';
import '../support/style_fakes.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

void main() {
  late Directory directory;
  late DebugLog log;
  late FakeExportService export;
  late RecordingStills stills;
  late ImportedPhoto photo;
  late AppSettings settings;
  late List<RouteSettings> pushed;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('sonoglitch_import_ui_');
    log = DebugLog();
    export = FakeExportService(log: log, directory: directory);
    settings = AppSettings(store: InMemoryPreferencesStore());
    await settings.load();
    pushed = [];
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> pumpImport(
    WidgetTester tester, {
    double light = 0.42,
    Locale locale = const Locale('en'),
    double textScale = 1,
    Size size = const Size(400, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picture = (await tester.runAsync(
      () => buildTestImage(width: 24, height: 12),
    ))!;
    stills = RecordingStills(picture);
    photo = ImportedPhoto(
      source: CloningSource(picture, width: 4000, height: 2000),
      preview: picture.clone(),
      initialLight: light,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        onGenerateRoute: (route) {
          pushed.add(route);
          return MaterialPageRoute<void>(
            settings: route,
            builder: (_) => const Scaffold(body: Text('result route')),
          );
        },
        home: ImportScreen(
          photo: photo,
          settings: settings,
          log: log,
          styleStills: stills,
        ),
      ),
    );
    await settle(tester);
  }

  Slider sliderOf(WidgetTester tester, String key) => tester.widget<Slider>(
    find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(Slider),
    ),
  );

  testWidgets('the screen has the three controls, the styles and Apply', (
    tester,
  ) async {
    await pumpImport(tester);
    expect(find.text('Import photo'), findsOneWidget);
    expect(find.text('NOISE'), findsOneWidget);
    expect(find.text('LIGHT'), findsOneWidget);
    expect(find.text('MOVEMENT'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));
    for (final style in kStyles) {
      expect(find.byKey(ValueKey('import-style-${style.id}')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('import-apply')), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);
    expect(find.byKey(const ValueKey('import-hint')), findsOneWidget);
  });

  testWidgets('the controls start at the photo, zero and zero', (tester) async {
    await pumpImport(tester, light: 0.42);
    expect(sliderOf(tester, 'import-noise').value, 0);
    expect(sliderOf(tester, 'import-light').value, 0.42);
    expect(sliderOf(tester, 'import-motion').value, 0);
    expect(find.text('0%'), findsNWidgets(2));
    expect(find.text('42%'), findsOneWidget);
    // The first preview is already drawn with those values.
    expect(stills.calls.first.ambient.light, 0.42);
    expect(stills.calls.first.ambient.noise, 0);
  });

  testWidgets('the sliders are named and spoken as a percent', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpImport(tester, light: 0.42);
    for (final (key, label, value) in [
      ('import-noise', 'Noise', '0%'),
      ('import-light', 'Light', '42%'),
      ('import-motion', 'Movement', '0%'),
    ]) {
      // The label, the value and the slider are one node: read its data.
      final data = tester
          .getSemantics(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics && widget.properties.slider == true,
              ),
            ),
          )
          .getSemanticsData();
      expect(data.label, label, reason: key);
      expect(data.value, value, reason: key);
      expect(data.flagsCollection.isSlider, isTrue, reason: key);
      expect(data.hasAction(SemanticsAction.increase), isTrue, reason: key);
      // At zero there is nothing to take away.
      expect(
        data.hasAction(SemanticsAction.decrease),
        value != '0%',
        reason: key,
      );
    }
    final preview = tester.getSemantics(
      find.byKey(const ValueKey('import-preview')),
    );
    expect(preview.label, 'Preview of the imported photo with the effect');
    semantics.dispose();
  });

  testWidgets('every control is at least 48 dp tall and Apply too', (
    tester,
  ) async {
    await pumpImport(tester);
    for (final key in ['import-noise', 'import-light', 'import-motion']) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(48),
        reason: key,
      );
    }
    expect(
      tester.getSize(find.byKey(const ValueKey('import-apply'))).height,
      greaterThanOrEqualTo(48),
    );
    for (final style in kStyles) {
      expect(
        tester.getSize(find.byKey(ValueKey('import-style-${style.id}'))).height,
        greaterThanOrEqualTo(48),
        reason: style.id,
      );
    }
  });

  testWidgets('moving a slider draws the preview with the new value', (
    tester,
  ) async {
    await pumpImport(tester);
    await tester.drag(
      find.descendant(
        of: find.byKey(const ValueKey('import-noise')),
        matching: find.byType(Slider),
      ),
      const Offset(400, 0),
    );
    await settle(tester);
    expect(sliderOf(tester, 'import-noise').value, greaterThan(0.5));
    expect(stills.calls.last.ambient.noise, greaterThan(0.5));
    // The other two did not move.
    expect(stills.calls.last.ambient.motion, 0);
    expect(stills.calls.last.ambient.light, 0.42);
    expect(find.byKey(const ValueKey('import-preview')), findsOneWidget);
  });

  testWidgets('choosing a style draws the preview with its shader', (
    tester,
  ) async {
    await pumpImport(tester);
    final other = kStyles[1];
    await tester.tap(find.byKey(ValueKey('import-style-${other.id}')));
    await settle(tester);
    expect(stills.calls.last.styleId, other.id);
    expect(stills.calls.last.maxSide, importEditorPreviewSide);
  });

  testWidgets('Apply fixes the values and opens the result with them', (
    tester,
  ) async {
    await pumpImport(tester);
    await tester.drag(
      find.descendant(
        of: find.byKey(const ValueKey('import-motion')),
        matching: find.byType(Slider),
      ),
      const Offset(200, 0),
    );
    await settle(tester);
    final motion = sliderOf(tester, 'import-motion').value;
    expect(motion, greaterThan(0));

    await tester.tap(find.byKey(const ValueKey('import-apply')));
    await settle(tester);

    final route = pushed.singleWhere((route) => route.name == Routes.result);
    final result = route.arguments! as CaptureResult;
    expect(result.imported, isTrue);
    expect(result.ambient.noise, 0);
    expect(result.ambient.light, 0.42);
    expect(result.ambient.motion, motion);
    expect(result.styleId, kStyles.first.id);
    expect(result.quality, settings.exportQuality);
    expect(result.context, isNull);
    expect(result.ambient.rawDb, isNull);
  });

  testWidgets('leaving the screen releases the photo and the preview', (
    tester,
  ) async {
    await pumpImport(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(photo.preview.debugDisposed, isTrue);
    expect(stills.disposed, isFalse, reason: 'the stills of a test are lent');
  });

  testWidgets(
    'leaving during a render keeps its input alive until it finishes',
    (tester) async {
      await pumpImport(tester);
      final style = kStyles[1];
      final gate = stills.gates[style.id] = Completer<void>();
      await tester.tap(find.byKey(ValueKey('import-style-${style.id}')));
      await settle(tester);
      final input = stills.inputs.last;
      expect(stills.active, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(photo.preview.debugDisposed, isTrue);
      expect(input.debugDisposed, isFalse);

      gate.complete();
      await settle(tester);
      expect(stills.active, 0);
      expect(input.debugDisposed, isTrue);
      expect(stills.produced.last.debugDisposed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed style hides the stale preview and blocks Apply until retry',
    (tester) async {
      await pumpImport(tester, locale: const Locale('es'));
      final apply = find.byKey(const ValueKey('import-apply'));
      final preview = find.byKey(const ValueKey('import-preview'));
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      expect(preview, findsOneWidget);

      final style = kStyles[1];
      stills.failing.add(style.id);
      await tester.tap(find.byKey(ValueKey('import-style-${style.id}')));
      await settle(tester);
      final failure = find.text(
        'No se pudo mostrar la vista previa del efecto.',
      );
      expect(failure, findsOneWidget);
      expect(preview, findsNothing);
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      expect(pushed, isEmpty);

      stills.failing.clear();
      final gate = stills.gates[style.id] = Completer<void>();
      await tester.tap(find.text('Reintentar'));
      await settle(tester);
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      gate.complete();
      await settle(tester);
      expect(failure, findsNothing);
      expect(preview, findsOneWidget);
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);

      await tester.tap(apply);
      await settle(tester);
      final result = pushed.single.arguments! as CaptureResult;
      expect(result.styleId, style.id);
    },
  );

  for (final scale in [1.0, 2.0]) {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets(
        'a small screen does not overflow (${locale.languageCode}, x$scale)',
        (tester) async {
          await pumpImport(
            tester,
            locale: locale,
            textScale: scale,
            size: const Size(320, 568),
          );
          expect(tester.takeException(), isNull);
          // Everything that scrolls can still reach Apply.
          expect(find.byKey(const ValueKey('import-apply')), findsOneWidget);
          await tester.ensureVisible(
            find.byKey(const ValueKey('import-style-prism')),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('in Spanish the screen speaks Spanish', (tester) async {
    await pumpImport(tester, locale: const Locale('es'));
    expect(find.text('Importar foto'), findsOneWidget);
    expect(find.text('Aplicar'), findsOneWidget);
    expect(find.text('RUIDO'), findsOneWidget);
    expect(find.text('42 %'), findsOneWidget);
  });

  testWidgets('no measured value is shown on the import screen', (
    tester,
  ) async {
    await pumpImport(tester);
    for (final text in ['dB', 'lx', 'hPa', 'm/s', '°', 'Hz']) {
      expect(find.textContaining(text), findsNothing, reason: text);
    }
  });

  group('the result of an imported photo', () {
    Future<void> pumpResult(
      WidgetTester tester, {
      required bool imported,
      Locale locale = const Locale('en'),
    }) async {
      final original = (await tester.runAsync(
        () => buildTestImage(width: 40, height: 20),
      ))!;
      final picture = (await tester.runAsync(
        () => buildTestImage(width: 24, height: 12),
      ))!;
      export.crops[ExportFormat.original] = (await tester.runAsync(
        () => buildTestImage(width: 40, height: 20),
      ))!;
      stills = RecordingStills(picture);
      final capture = CaptureResult.source(
        source: CloningSource(original),
        quality: ExportQuality.high,
        render: (image, maxSide) async => picture.clone(),
        ambient: const AmbientState(noise: .3, light: .5, motion: .1),
        time: 1,
        styleId: 'static',
        imported: imported,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ResultScreen(
            result: capture,
            export: export,
            photoExporter: RecordingExporter(
              export: export,
              log: log,
              directory: directory,
            ),
            styleStills: stills,
            settings: settings,
            log: log,
            capture: CaptureMetrics(),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('shows no readings, no sound strip and says Adjust', (
      tester,
    ) async {
      await pumpResult(tester, imported: true);
      // The measured readings of the camera do not exist here.
      expect(find.byKey(const ValueKey('res-readings')), findsNothing);
      expect(find.textContaining('dB'), findsNothing);
      expect(find.textContaining('Noise'), findsNothing);
      expect(find.text('Readings'), findsNothing);
      expect(find.byKey(const ValueKey('res-layout-soundStrip')), findsNothing);
      expect(find.byKey(const ValueKey('res-layout-poster')), findsOneWidget);
      expect(find.byKey(const ValueKey('res-layout-full')), findsOneWidget);
      expect(find.text('Adjust'), findsOneWidget);
      expect(find.text('Retake'), findsNothing);
      // It still saves and shares like a capture.
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    });

    testWidgets('a photo of the camera keeps its readings and its strip', (
      tester,
    ) async {
      await pumpResult(tester, imported: false);
      expect(find.byKey(const ValueKey('res-readings')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('res-layout-soundStrip')),
        findsOneWidget,
      );
      expect(find.text('Retake'), findsOneWidget);
      expect(find.text('Adjust'), findsNothing);
    });
  });
}
