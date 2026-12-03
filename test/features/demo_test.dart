import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/features/demo/demo_scene.dart';
import 'package:sonoglitch/features/demo/demo_screen.dart';
import 'package:sonoglitch/features/demo/demo_signals.dart';
import 'package:sonoglitch/features/onboarding/onboarding_screen.dart';
import 'package:sonoglitch/features/onboarding/permission_gateway.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/theme/app_theme.dart';

import '../support/fakes.dart';
import '../support/style_fakes.dart';
import 'onboarding_test.dart' show FakePermissionGateway;

/// Stills that take their time, like a phone that cannot keep up.
class SlowStills extends RecordingStills {
  SlowStills(super.picture, this.delay);

  final Duration delay;

  @override
  Future<ui.Image> render(
    StyleDefinition style,
    ui.Image source, {
    required AmbientState ambient,
    required double time,
    required int maxSide,
  }) async {
    await Future<void>.delayed(delay);
    return super.render(
      style,
      source,
      ambient: ambient,
      time: time,
      maxSide: maxSide,
    );
  }
}

void main() {
  late RecordingStills stills;
  late ui.Image picture;

  Future<void> pumpOnboarding(
    WidgetTester tester,
    FakePermissionGateway gateway, {
    bool reducedMotion = true,
    double textScale = 1,
    Locale locale = const Locale('en'),
    Size size = const Size(400, 800),
    void Function(bool)? onContinue,
    RecordingStills Function(ui.Image)? makeStills,
    Future<ui.Image> Function(ui.Image)? makeScene,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    picture = (await tester.runAsync(
      () => buildTestImage(width: 24, height: 32),
    ))!;
    stills = makeStills?.call(picture) ?? RecordingStills(picture);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reducedMotion,
          ),
          child: child!,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OnboardingScreen(
          permissions: gateway,
          onContinue: onContinue ?? (_) {},
          demoStills: stills,
          demoSceneBuilder: () =>
              makeScene?.call(picture) ?? Future.value(picture.clone()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the demo. With the simulation running nothing ever settles, so
  /// the route is given a fixed time to arrive.
  Future<void> openDemo(
    WidgetTester tester, {
    bool reducedMotion = true,
  }) async {
    // The button is under the fold on a small screen with large text.
    final button = find.byKey(const ValueKey('onboarding-demo'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    if (reducedMotion) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  String value(WidgetTester tester, String control) =>
      tester.widget<Text>(find.byKey(ValueKey('demo-$control-value'))).data!;

  Future<void> choose(WidgetTester tester, DemoMode mode) async {
    final chip = find.byKey(ValueKey('demo-mode-${mode.name}'));
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();
    await tester.pump();
  }

  Future<void> resume(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  group('demo levels', () {
    test('are whole percents inside 0..1 at any time', () {
      for (final mode in DemoMode.values) {
        for (var t = 0.0; t < 40; t += 0.37) {
          final levels = demoLevels(mode, t);
          for (final level in [levels.noise, levels.light, levels.motion]) {
            expect(level, inInclusiveRange(0, 1));
            expect((level * 100).roundToDouble(), closeTo(level * 100, 1e-9));
          }
        }
      }
    });

    test('a single control moves while the others stay where they are', () {
      final early = demoLevels(DemoMode.noise, demoSweepSeconds / 4);
      final late = demoLevels(DemoMode.noise, demoSweepSeconds * 3 / 4);
      expect(early.noise, greaterThan(late.noise));
      expect(early.light, 0.5);
      expect(late.light, 0.5);
      expect(early.motion, 0);
      expect(late.motion, 0);
      final light = demoLevels(DemoMode.light, demoSweepSeconds / 4);
      expect((light.noise, light.motion), (0, 0));
      final motion = demoLevels(DemoMode.motion, demoSweepSeconds / 4);
      expect((motion.noise, motion.light), (0, 0.5));
    });

    test('do not depend on the time when they are still', () {
      for (final mode in DemoMode.values) {
        expect(
          demoLevels(mode, 0, still: true),
          demoLevels(mode, 123.4, still: true),
        );
      }
      expect(demoLevels(DemoMode.noise, 0, still: true).noise, 0.8);
    });
  });

  testWidgets('the sample picture is drawn by code, always the same', (
    tester,
  ) async {
    final bytes = await tester.runAsync(() async {
      final image = await renderDemoScene();
      expect((image.width, image.height), (demoSceneWidth, demoSceneHeight));
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    });
    final again = await tester.runAsync(() async {
      final image = await renderDemoScene();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    });
    expect(bytes, again);
    // Not a flat picture: it has to show the effects.
    expect(bytes!.toSet().length, greaterThan(100));
  });

  testWidgets('the demo opens without asking for any permission', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    await pumpOnboarding(tester, gateway);
    expect(find.text('Try a demo'), findsOneWidget);
    await openDemo(tester);
    expect(find.byType(DemoScreen), findsOneWidget);
    expect(
      find.text('Demo: simulated sound, light and movement'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('demo-preview')), findsOneWidget);
    expect(gateway.requested, isEmpty);
    expect(gateway.settingsOpened, 0);
    // The picture is drawn with the three simulated values.
    expect(stills.calls, isNotEmpty);
    expect(stills.calls.last.ambient.rawDb, isNull);
    expect(stills.calls.last.ambient.rawLuma, isNull);
  });

  testWidgets('leaving the demo goes back to the onboarding, asking nothing', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    await pumpOnboarding(tester, gateway);
    await openDemo(tester);
    await tester.tap(
      find.byType(BackButton).evaluate().isEmpty
          ? find.byIcon(Icons.arrow_back)
          : find.byType(BackButton),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DemoScreen), findsNothing);
    expect(find.text('Allow camera and microphone'), findsOneWidget);
    expect(gateway.requested, isEmpty);
  });

  testWidgets('the choices change the values, one control at a time', (
    tester,
  ) async {
    await pumpOnboarding(tester, FakePermissionGateway());
    await openDemo(tester);
    expect(
      [value(tester, 'noise'), value(tester, 'light'), value(tester, 'motion')],
      ['40%', '50%', '40%'],
    );

    await choose(tester, DemoMode.noise);
    expect(
      [value(tester, 'noise'), value(tester, 'light'), value(tester, 'motion')],
      ['80%', '50%', '0%'],
    );
    await choose(tester, DemoMode.light);
    expect(
      [value(tester, 'noise'), value(tester, 'light'), value(tester, 'motion')],
      ['0%', '80%', '0%'],
    );
    await choose(tester, DemoMode.motion);
    expect(
      [value(tester, 'noise'), value(tester, 'light'), value(tester, 'motion')],
      ['0%', '50%', '80%'],
    );
    await choose(tester, DemoMode.mixed);
    expect(value(tester, 'noise'), '40%');

    // The renderer got the values that are shown, and the same seed.
    final last = stills.calls.last;
    expect(
      (last.ambient.noise, last.ambient.light, last.ambient.motion),
      (0.4, 0.5, 0.4),
    );
    expect(stills.calls.map((call) => call.time).toSet(), hasLength(1));
    expect(find.byKey(const ValueKey('demo-caption')), findsOneWidget);
  });

  testWidgets('the simulation moves by itself', (tester) async {
    final gateway = FakePermissionGateway();
    await pumpOnboarding(tester, gateway, reducedMotion: false);
    await openDemo(tester, reducedMotion: false);
    final first = [
      value(tester, 'noise'),
      value(tester, 'light'),
      value(tester, 'motion'),
    ];
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final later = [
      value(tester, 'noise'),
      value(tester, 'light'),
      value(tester, 'motion'),
    ];
    expect(later, isNot(first));
    // Noise, light and motion all go through whole percents.
    expect(later.every((text) => RegExp(r'^\d+%$').hasMatch(text)), isTrue);
    expect(gateway.requested, isEmpty);
  });

  testWidgets('with reduced motion the simulation stays still', (tester) async {
    await pumpOnboarding(tester, FakePermissionGateway());
    await openDemo(tester);
    final before = stills.calls.length;
    final first = [value(tester, 'noise'), value(tester, 'motion')];
    await tester.pump(const Duration(seconds: 20));
    expect([value(tester, 'noise'), value(tester, 'motion')], first);
    expect(stills.calls.length, before);
    // The choices still work, with static values.
    await choose(tester, DemoMode.noise);
    expect(value(tester, 'noise'), '80%');
    await tester.pump(const Duration(seconds: 20));
    expect(value(tester, 'noise'), '80%');
  });

  testWidgets('Use the camera goes back to the permission flow', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(
      cameraGranted: true,
      microphoneGranted: false,
    );
    // The permissions are not granted yet when the screen opens.
    gateway.checkOverride = (_) async => false;
    var continued = false;
    await pumpOnboarding(tester, gateway, onContinue: (_) => continued = true);
    await openDemo(tester);
    expect(gateway.requested, isEmpty);
    await tester.tap(find.byKey(const ValueKey('demo-use-camera')));
    await tester.pumpAndSettle();
    expect(find.byType(DemoScreen), findsNothing);
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);
    expect(continued, isFalse);
  });

  testWidgets('a camera refused for good is not asked again from the demo', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(cameraPermanentlyDenied: true);
    await pumpOnboarding(tester, gateway);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);
    await openDemo(tester);
    await tester.tap(find.byKey(const ValueKey('demo-use-camera')));
    await tester.pumpAndSettle();
    expect(gateway.requested, hasLength(2));
    expect(find.text('Open system settings'), findsOneWidget);
  });

  testWidgets('a picture that cannot be made can be tried again', (
    tester,
  ) async {
    var attempts = 0;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final image = (await tester.runAsync(() => buildTestImage()))!;
    stills = RecordingStills(image);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DemoScreen(
          log: DebugLog(),
          styleStills: stills,
          sceneBuilder: () async {
            attempts++;
            if (attempts == 1) throw StateError('no picture');
            return image.clone();
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('The demo could not be drawn.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-preview')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final locale in const [Locale('en'), Locale('es')]) {
    testWidgets('fits 320x568 with text at 2x in ${locale.languageCode}', (
      tester,
    ) async {
      final gateway = FakePermissionGateway();
      await pumpOnboarding(
        tester,
        gateway,
        locale: locale,
        textScale: 2,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
      final demoButton = find.byKey(const ValueKey('onboarding-demo'));
      expect(demoButton, findsOneWidget);
      await tester.ensureVisible(demoButton);
      expect(tester.getSize(demoButton).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(demoButton).width, greaterThanOrEqualTo(48));
      await openDemo(tester);
      expect(find.byType(DemoScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      final targets = <Finder>[
        find.byKey(const ValueKey('demo-use-camera')),
        find.byType(IconButton),
        for (final mode in DemoMode.values)
          find.byKey(ValueKey('demo-mode-${mode.name}')),
      ];
      for (final target in targets) {
        final box = target.evaluate().first.renderObject! as RenderBox;
        expect(box.size.height, greaterThanOrEqualTo(48), reason: '$target');
        expect(box.size.width, greaterThanOrEqualTo(48), reason: '$target');
      }
      // Every choice can be reached by scrolling and works.
      await tester.ensureVisible(
        find.byKey(const ValueKey('demo-mode-motion')),
      );
      await choose(tester, DemoMode.motion);
      expect(tester.takeException(), isNull);
      expect(
        value(tester, 'motion'),
        locale.languageCode == 'es' ? '80 %' : '80%',
      );
      expect(
        find.byKey(const ValueKey('demo-use-camera')).hitTestable(),
        findsOneWidget,
      );
    });
  }

  testWidgets('moving, it fits 320x568 with text at 2x', (tester) async {
    await pumpOnboarding(
      tester,
      FakePermissionGateway(),
      reducedMotion: false,
      textScale: 2,
      size: const Size(320, 568),
    );
    await openDemo(tester, reducedMotion: false);
    expect(find.byType(DemoScreen), findsOneWidget);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the meters are spoken with their value', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpOnboarding(tester, FakePermissionGateway());
    final entry = tester
        .getSemantics(find.byKey(const ValueKey('onboarding-demo')))
        .getSemanticsData();
    expect(entry.label, 'Try a demo');
    expect(
      entry.hint,
      'Shows the effect on a sample picture. No permissions needed.',
    );
    await openDemo(tester);
    expect(
      tester.getSemantics(
        find.descendant(
          of: find.byKey(const ValueKey('demo-noise')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.label == 'Noise' &&
                widget.properties.value != null,
          ),
        ),
      ),
      matchesSemantics(label: 'Noise', value: '40%'),
    );
    semantics.dispose();
  });

  testWidgets('Back returns to onboarding even after granting permissions', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    final continued = <bool>[];
    await pumpOnboarding(tester, gateway, onContinue: continued.add);
    await openDemo(tester);
    gateway.cameraGranted = true;
    gateway.microphoneGranted = true;
    await resume(tester);
    expect(continued, isEmpty);
    expect(find.byType(DemoScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(DemoScreen), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    await resume(tester);
    expect(continued, isEmpty);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(continued, [true]);
    expect(gateway.requested, isEmpty);
  });

  testWidgets('Use the camera continues with permissions granted in Settings', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    final continued = <bool>[];
    await pumpOnboarding(tester, gateway, onContinue: continued.add);
    await openDemo(tester);
    gateway.cameraGranted = true;
    gateway.microphoneGranted = true;
    await resume(tester);
    expect(continued, isEmpty);

    await tester.tap(find.byKey(const ValueKey('demo-use-camera')));
    await tester.pumpAndSettle();
    expect(find.byType(DemoScreen), findsNothing);
    expect(continued, [true]);
    expect(gateway.requested, isEmpty);
  });

  testWidgets('Use the camera honors a permission revoked on a later resume', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    final continued = <bool>[];
    await pumpOnboarding(tester, gateway, onContinue: continued.add);
    await openDemo(tester);
    gateway.cameraGranted = true;
    gateway.microphoneGranted = true;
    await resume(tester);

    gateway.cameraGranted = false;
    await resume(tester);
    await tester.tap(find.byKey(const ValueKey('demo-use-camera')));
    await tester.pumpAndSettle();
    expect(continued, isEmpty);
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);
    expect(find.text('Allow camera and microphone'), findsOneWidget);
  });

  testWidgets('Use the camera does not ask again for a declined microphone', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(cameraGranted: true);
    final continued = <bool>[];
    await pumpOnboarding(tester, gateway, onContinue: continued.add);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);
    expect(find.text('Continue without microphone'), findsOneWidget);
    await openDemo(tester);
    await tester.tap(find.byKey(const ValueKey('demo-use-camera')));
    await tester.pumpAndSettle();
    expect(gateway.requested, hasLength(2));
    expect(continued, [false]);
  });

  testWidgets('a slow renderer shows each finished picture with its levels', (
    tester,
  ) async {
    await pumpOnboarding(
      tester,
      FakePermissionGateway(),
      reducedMotion: false,
      makeStills: (picture) =>
          SlowStills(picture, const Duration(milliseconds: 350)),
    );
    await openDemo(tester, reducedMotion: false);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      final shown = tester
          .widget<RawImage>(find.byKey(const ValueKey('demo-preview')))
          .image;
      final frame = stills.produced.indexWhere(
        (image) => identical(image, shown),
      );
      expect(frame, greaterThanOrEqualTo(0));
      final levels = stills.calls[frame].ambient;
      expect(
        [
          value(tester, 'noise'),
          value(tester, 'light'),
          value(tester, 'motion'),
        ],
        [
          for (final level in [levels.noise, levels.light, levels.motion])
            '${(level * 100).round()}%',
        ],
      );
    }
    // Never two draws at once, and about one per draw time, not per update.
    expect(stills.maxActive, 1);
    expect(stills.calls.length, lessThan(16));
    expect(stills.produced.length, greaterThan(1));
    // Let the draw in flight end before the test does.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a renderer that keeps failing is not tried in a loop', (
    tester,
  ) async {
    await pumpOnboarding(
      tester,
      FakePermissionGateway(),
      reducedMotion: false,
      makeStills: (picture) =>
          RecordingStills(picture)..failing.add(kStyles.first.id),
    );
    await openDemo(tester, reducedMotion: false);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('The effect preview could not be drawn.'), findsOneWidget);
    expect(stills.calls, hasLength(1));
    // Trying again draws once more, and fails once more.
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(stills.calls, hasLength(2));
    expect(find.text('Try again'), findsOneWidget);
    // Once the renderer works, the simulation goes on.
    stills.failing.clear();
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const ValueKey('demo-preview')), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(stills.calls.length, greaterThan(3));
  });

  testWidgets('a picture that fails after the demo was left is ignored', (
    tester,
  ) async {
    final late = Completer<ui.Image>();
    await pumpOnboarding(
      tester,
      FakePermissionGateway(),
      makeScene: (_) => late.future,
    );
    await openDemo(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(DemoScreen), findsNothing);
    late.completeError(StateError('late failure'));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a picture that arrives after the demo was left is released', (
    tester,
  ) async {
    final late = Completer<ui.Image>();
    await pumpOnboarding(
      tester,
      FakePermissionGateway(),
      makeScene: (_) => late.future,
    );
    await openDemo(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    late.complete(picture.clone());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [Locale('en'), Locale('es')]) {
    testWidgets('the values stay whole at 2x text in ${locale.languageCode}', (
      tester,
    ) async {
      await pumpOnboarding(
        tester,
        FakePermissionGateway(),
        locale: locale,
        textScale: 2,
        size: const Size(320, 568),
      );
      await openDemo(tester);
      for (final mode in [DemoMode.noise, DemoMode.light, DemoMode.motion]) {
        await choose(tester, mode);
        for (final control in ['noise', 'light', 'motion']) {
          final finder = find.byKey(ValueKey('demo-$control-value'));
          final text = tester.widget<Text>(finder);
          final box = tester.renderObject<RenderParagraph>(finder);
          final painter = TextPainter(
            text: TextSpan(
              text: text.data,
              style: DefaultTextStyle.of(tester.element(finder)).style
                  .merge(text.style),
            ),
            textDirection: TextDirection.ltr,
            textScaler: const TextScaler.linear(2),
          )..layout();
          // One line, as wide as the whole text, not clipped.
          expect(box.size.height, lessThanOrEqualTo(painter.height + 0.5));
          expect(box.size.width, greaterThanOrEqualTo(painter.width - 0.5));
          expect(box.didExceedMaxLines, isFalse);
          // And inside the row, next to the name and the bar.
          final row = tester.getRect(find.byKey(ValueKey('demo-$control')));
          expect(tester.getRect(finder).right, lessThanOrEqualTo(row.right));
        }
      }
      expect(tester.takeException(), isNull);
    });
  }
}
