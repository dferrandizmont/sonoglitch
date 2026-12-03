import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_controller.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/ambient/motion_service.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/spectrum_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';
import 'package:sonoglitch/camera/camera_controls.dart';
import 'package:sonoglitch/camera/camera_metrics.dart';
import 'package:sonoglitch/debug/capture_metrics.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/debug/device_summary.dart';
import 'package:sonoglitch/debug/diagnostic_exporter.dart';
import 'package:sonoglitch/effects/effect_renderer.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/export/export_format.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/features/import/import_screen.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/features/onboarding/onboarding_screen.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/result/result_screen.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/settings/self_timer.dart';
import 'package:sonoglitch/features/settings/settings_screen.dart';
import 'package:sonoglitch/features/styles/style_controller.dart';
import 'package:sonoglitch/features/styles/style_sheet.dart';
import 'package:sonoglitch/features/styles/styles_screen.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/theme/app_theme.dart';

import '../features/onboarding_test.dart' show FakePermissionGateway;
import '../support/fakes.dart';
import '../support/harness.dart';
import '../support/style_fakes.dart';

/// How a screen is shown: language, text scale and window.
class A11yEnv {
  const A11yEnv({
    this.locale = const Locale('en'),
    this.textScale = 1,
    this.size = const Size(400, 800),
  });

  final Locale locale;
  final double textScale;
  final Size size;

  /// The small window with the largest text that the app supports.
  static const small = Size(320, 568);

  String get label =>
      '${locale.languageCode} ${size.width.toInt()}x${size.height.toInt()} '
      'text ${textScale}x';

  MediaQueryData media(MediaQueryData base) => base.copyWith(
    textScaler: TextScaler.linear(textScale),
    disableAnimations: true,
  );
}

/// One screen of the app that the suite pumps with fakes.
class A11yScreen {
  const A11yScreen(this.name, this.pump);

  final String name;
  final Future<void> Function(WidgetTester tester, A11yEnv env) pump;
}

/// Wraps [home] in the theme, language and text scale of [env].
Widget a11yApp(A11yEnv env, Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  locale: env.locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) =>
      MediaQuery(data: env.media(MediaQuery.of(context)), child: child!),
  home: home,
);

void a11ySize(WidgetTester tester, A11yEnv env) {
  tester.view.physicalSize = env.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets the picture and the previews finish, and the buttons end the
/// transition between their states.
Future<void> a11ySettle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 600));
}

/// Paints the brightest scene a camera can show, so the controls over the
/// picture are measured on their worst background.
class WhiteRenderer implements EffectRenderer {
  WhiteRenderer(this.style);

  @override
  final StyleDefinition style;

  @override
  void paint(
    ui.Canvas canvas,
    ui.Size size, {
    required ui.Image image,
    required AmbientState ambient,
    required double time,
  }) => canvas.drawRect(
    ui.Offset.zero & size,
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );

  @override
  Future<ui.Image> renderToImage(
    ui.Image source, {
    required AmbientState ambient,
    required double time,
    int maxSide = 2048,
  }) async => throw UnsupportedError('The suite does not render stills');

  @override
  void dispose() {}
}

/// The viewfinder over a white scene, with the tip gone and every control
/// that a camera can offer: torch, zoom and a self-timer.
Future<ViewfinderHarness> pumpFullViewfinder(
  WidgetTester tester,
  A11yEnv env, {
  bool hint = false,
  bool diagnostics = false,
  SelfTimer timer = SelfTimer.threeSeconds,
}) async {
  a11ySize(tester, env);
  final settings = AppSettings(store: InMemoryPreferencesStore());
  await settings.load();
  await settings.setTipsSeen(!hint);
  await settings.setSelfTimer(timer);
  final styles = StyleController(
    log: DebugLog(),
    loader: (style) async => WhiteRenderer(style),
  );
  addTearDown(styles.dispose);
  final harness = await pumpViewfinder(
    tester,
    styles: styles,
    settings: settings,
    diagnostics: diagnostics,
    locale: env.locale,
    mediaQuery: env.media(MediaQueryData(size: env.size)),
  );
  final frame = (await tester.runAsync(buildFlatTestImage))!;
  harness.fakeCamera.publishFrame(frame);
  harness.fakeCamera.publishControls(
    const CameraControls(torchAvailable: true, range: ZoomRange(1, 8)),
  );
  await a11ySettle(tester);
  return harness;
}

/// The files and the settings that the screens of the suite share.
class A11yFixture {
  A11yFixture._(this.directory, this.log, this.export, this.settings);

  final Directory directory;
  final DebugLog log;
  final FakeExportService export;
  final AppSettings settings;

  static Future<A11yFixture> create() async {
    final directory = Directory.systemTemp.createTempSync('sonoglitch_a11y_');
    final log = DebugLog();
    final settings = AppSettings(store: InMemoryPreferencesStore());
    await settings.load();
    return A11yFixture._(
      directory,
      log,
      FakeExportService(log: log, directory: directory),
      settings,
    );
  }

  void dispose() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}

/// Builds the result screen of a photo of the camera, with its original.
///
/// With [withOriginal] false the picture was rendered before it arrived, so
/// there is no original to compare with.
Future<A11yFixture> pumpResult(
  WidgetTester tester,
  A11yEnv env, {
  bool withOriginal = true,
}) async {
  a11ySize(tester, env);
  final fixture = await A11yFixture.create();
  addTearDown(fixture.dispose);
  final original = (await tester.runAsync(
    () => buildTestImage(width: 40, height: 20),
  ))!;
  final picture = (await tester.runAsync(
    () => buildTestImage(width: 24, height: 12),
  ))!;
  fixture.export.crops[ExportFormat.original] = (await tester.runAsync(
    () => buildTestImage(width: 40, height: 20),
  ))!;
  const ambient = AmbientState(noise: .7, light: .4, motion: .2);
  final capture = withOriginal
      ? CaptureResult.source(
          source: CloningSource(original),
          quality: ExportQuality.high,
          render: (image, maxSide) async => picture.clone(),
          ambient: ambient,
          time: 12.5,
          styleId: 'static',
        )
      : CaptureResult(rendered: picture, ambient: ambient, styleId: 'static');
  await tester.pumpWidget(
    a11yApp(
      env,
      ResultScreen(
        result: capture,
        export: fixture.export,
        photoExporter: RecordingExporter(
          export: fixture.export,
          log: fixture.log,
          directory: fixture.directory,
        ),
        styleStills: RecordingStills(picture),
        settings: fixture.settings,
        log: fixture.log,
        capture: CaptureMetrics(),
      ),
    ),
  );
  await a11ySettle(tester);
  return fixture;
}

/// Builds the screen where a photo of the gallery gets its effect.
Future<void> pumpImport(
  WidgetTester tester,
  A11yEnv env, {
  double light = 0.42,
}) async {
  a11ySize(tester, env);
  final fixture = await A11yFixture.create();
  addTearDown(fixture.dispose);
  final picture = (await tester.runAsync(
    () => buildTestImage(width: 24, height: 12),
  ))!;
  final photo = ImportedPhoto(
    source: CloningSource(picture, width: 4000, height: 2000),
    preview: picture.clone(),
    initialLight: light,
  );
  await tester.pumpWidget(
    a11yApp(
      env,
      ImportScreen(
        photo: photo,
        settings: fixture.settings,
        log: fixture.log,
        styleStills: RecordingStills(picture),
      ),
    ),
  );
  await a11ySettle(tester);
}

/// Builds the settings screen.
Future<void> pumpSettings(WidgetTester tester, A11yEnv env) async {
  a11ySize(tester, env);
  final fixture = await A11yFixture.create();
  addTearDown(fixture.dispose);
  final ambient = AmbientController(
    noise: NoiseService(decibelStream: const Stream<double>.empty()),
    motion: MotionService(
      samples: const Stream<AccelSample>.empty(),
      gyroSamples: const Stream<AccelSample>.empty(),
      gravitySamples: const Stream<AccelSample>.empty(),
    ),
    light: LightService(ambientLight: FakeAmbientLightSource()),
    spectrum: SpectrumService(source: const NoopSpectrumSource()),
  );
  addTearDown(ambient.dispose);
  await tester.pumpWidget(
    a11yApp(
      env,
      SettingsScreen(
        settings: fixture.settings,
        donationUrl: 'https://example.com/support',
        openLink: (_) async => true,
        log: fixture.log,
        exporter: DiagnosticExporter(log: fixture.log),
        ambient: ambient,
        metrics: ValueNotifier<CameraMetricsData>(const CameraMetricsData()),
        capture: CaptureMetrics(),
        styleId: 'static',
        device: const DeviceSummary(
          model: 'test',
          systemVersion: 'test',
          platform: 'test',
        ),
      ),
    ),
  );
  await a11ySettle(tester);
}

/// Builds the onboarding screen, or the demo that it opens.
Future<void> pumpOnboarding(
  WidgetTester tester,
  A11yEnv env, {
  bool demo = false,
}) async {
  a11ySize(tester, env);
  final picture = (await tester.runAsync(
    () => buildTestImage(width: 24, height: 32),
  ))!;
  await tester.pumpWidget(
    a11yApp(
      env,
      OnboardingScreen(
        permissions: FakePermissionGateway(),
        onContinue: (_) {},
        demoStills: RecordingStills(picture),
        demoSceneBuilder: () async => picture.clone(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (demo) {
    final button = find.byKey(const ValueKey('onboarding-demo'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
  await a11ySettle(tester);
}

/// Opens the sheet of the styles of the viewfinder over a plain page.
Future<void> pumpStyleSheet(WidgetTester tester, A11yEnv env) async {
  a11ySize(tester, env);
  final styles = StyleController(log: DebugLog());
  addTearDown(styles.dispose);
  await tester.pumpWidget(
    a11yApp(
      env,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showStyleSheet(
                context,
                styles: styles.styles,
                selectedStyleId: styles.style.id,
                onSelect: (_) {},
                onRandom: () {},
                onMatch: () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await a11ySettle(tester);
}

/// The screens of the app that the suite covers.
List<A11yScreen> a11yScreens() => [
  A11yScreen('viewfinder, first run', (tester, env) async {
    a11ySize(tester, env);
    await pumpViewfinder(
      tester,
      locale: env.locale,
      mediaQuery: env.media(MediaQueryData(size: env.size)),
    );
    await a11ySettle(tester);
  }),
  A11yScreen('viewfinder, every control over a white scene', (
    tester,
    env,
  ) async {
    await pumpFullViewfinder(tester, env);
  }),
  A11yScreen('viewfinder, counting down', (tester, env) async {
    await pumpFullViewfinder(tester, env);
    await tester.tap(find.byKey(const ValueKey('vf-shutter')));
    await tester.pump(const Duration(milliseconds: 100));
    await a11ySettle(tester);
  }),
  A11yScreen('onboarding', (tester, env) => pumpOnboarding(tester, env)),
  A11yScreen('demo', (tester, env) => pumpOnboarding(tester, env, demo: true)),
  A11yScreen('settings', pumpSettings),
  A11yScreen('styles', (tester, env) async {
    a11ySize(tester, env);
    final styles = StyleController(log: DebugLog());
    addTearDown(styles.dispose);
    await tester.pumpWidget(a11yApp(env, StylesScreen(styles: styles)));
    await tester.pumpAndSettle();
  }),
  A11yScreen('style sheet', pumpStyleSheet),
  A11yScreen('result', (tester, env) async {
    await pumpResult(tester, env);
  }),
  A11yScreen('result, without an original', (tester, env) async {
    await pumpResult(tester, env, withOriginal: false);
  }),
  A11yScreen('import', (tester, env) => pumpImport(tester, env)),
  A11yScreen(
    'import, light at its maximum',
    (tester, env) => pumpImport(tester, env, light: 1),
  ),
];
