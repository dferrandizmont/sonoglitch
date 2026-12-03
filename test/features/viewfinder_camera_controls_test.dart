import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/camera/camera_controls.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/effects/effect_view.dart';
import 'package:sonoglitch/features/styles/style_controller.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_gestures.dart';

import '../support/browsing_fakes.dart';
import '../support/fakes.dart';
import '../support/harness.dart';

const _both = CameraControls(torchAvailable: true, range: ZoomRange(1, 8));
const _zoomOnly = CameraControls(range: ZoomRange(1, 8));

final _torch = find.byKey(const ValueKey('vf-torch'));
final _zoom = find.byKey(const ValueKey('vf-zoom'));
final _preview = find.byKey(const ValueKey('style-preview'));

/// Puts two fingers on the preview and spreads them from [fromSpan] to
/// [toSpan] dp apart, while they travel [drift] dp to the right together.
Future<void> pinch(
  WidgetTester tester, {
  required double fromSpan,
  required double toSpan,
  double drift = 0,
}) async {
  // Above the middle of the screen, where the tip and the rail live.
  final center = Offset(tester.getCenter(_preview).dx, 150);
  final a = await tester.startGesture(center - Offset(fromSpan / 2, 0));
  final b = await tester.startGesture(center + Offset(fromSpan / 2, 0));
  const steps = 10;
  final spread = (toSpan - fromSpan) / 2 / steps;
  for (var i = 0; i < steps; i++) {
    await a.moveBy(Offset(-spread + drift / steps, 0));
    await b.moveBy(Offset(spread + drift / steps, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pump();
}

Future<ViewfinderHarness> pumpWith(
  WidgetTester tester,
  CameraControls? controls, {
  Locale? locale,
  MediaQueryData? mediaQuery,
  AppSettings? settings,
}) async {
  final styles = StyleController(
    log: DebugLog(),
    loader: (style) async => FakeBrowsingRenderer(style),
  );
  addTearDown(styles.dispose);
  final harness = await pumpViewfinder(
    tester,
    styles: styles,
    locale: locale,
    mediaQuery: mediaQuery,
    settings: settings,
  );
  if (controls != null) harness.fakeCamera.publishControls(controls);
  await tester.pump();
  return harness;
}

void main() {
  group('torch', () {
    testWidgets('is not offered when the camera has none', (tester) async {
      await pumpWith(tester, null);
      expect(_torch, findsNothing);
      expect(_zoom, findsNothing);

      // A camera that zooms but has no torch, like the front one.
      final harness = await pumpWith(tester, _zoomOnly);
      expect(harness.fakeCamera.controls.value.torchAvailable, isFalse);
      expect(_torch, findsNothing);
      expect(_zoom, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('toggles and says its state', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final harness = await pumpWith(tester, _both);
        final camera = harness.fakeCamera;
        expect(_torch, findsOneWidget);
        expect(
          tester.getSemantics(_torch),
          matchesSemantics(
            isButton: true,
            hasToggledState: true,
            isToggled: false,
            hasTapAction: true,
            label: 'Torch',
          ),
        );

        await tester.tap(_torch);
        await tester.pump();
        expect(camera.controls.value.torchOn, isTrue);
        expect(
          tester.getSemantics(_torch),
          matchesSemantics(
            isButton: true,
            hasToggledState: true,
            isToggled: true,
            hasTapAction: true,
            label: 'Torch',
          ),
        );

        await tester.tap(_torch);
        await tester.pump();
        expect(camera.controls.value.torchOn, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('has a Spanish label', (tester) async {
      await pumpWith(tester, _both, locale: const Locale('es'));
      expect(find.byTooltip('Linterna'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is locked while a photo is being taken', (tester) async {
      final harness = await pumpWith(tester, _both);
      final gate = Completer<void>();
      harness.fakeCamera.captureGate = gate;
      await tester.tap(find.byKey(const ValueKey('vf-shutter')));
      await tester.pump();

      await tester.tap(_torch);
      await tester.pump();
      expect(harness.fakeCamera.controls.value.torchOn, isFalse);

      gate.complete();
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('goes out when another screen covers the viewfinder', (
      tester,
    ) async {
      final harness = await pumpWith(tester, _both);
      await tester.tap(_torch);
      await tester.pump();
      expect(harness.fakeCamera.controls.value.torchOn, isTrue);

      await tester.tap(find.byKey(const ValueKey('vf-settings')));
      await tester.pumpAndSettle();

      expect(harness.fakeCamera.paused, isTrue);
      expect(harness.fakeCamera.controls.value.torchOn, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('goes out when the app goes to the background', (tester) async {
      final harness = await pumpWith(tester, _both);
      await tester.tap(_torch);
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(harness.fakeCamera.controls.value.torchOn, isFalse);
      // It stays off when the app comes back: the user lights it again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(harness.fakeCamera.controls.value.torchOn, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('goes out and is renewed when the camera is flipped', (
      tester,
    ) async {
      final harness = await pumpWith(tester, _both);
      await tester.tap(_torch);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('vf-flip')));
      await tester.pump();

      expect(harness.fakeCamera.flips, 1);
      expect(harness.fakeCamera.controls.value, CameraControls.none);
      expect(_torch, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('zoom button', () {
    testWidgets('reads the zoom and jumps between 1x and 2x', (tester) async {
      final harness = await pumpWith(tester, _both);
      final camera = harness.fakeCamera;
      expect(find.text('1.0×'), findsOneWidget);

      await tester.tap(_zoom);
      await tester.pump();
      expect(camera.controls.value.zoom, 2);
      expect(find.text('2.0×'), findsOneWidget);

      await tester.tap(_zoom);
      await tester.pump();
      expect(camera.controls.value.zoom, 1);
      expect(find.text('1.0×'), findsOneWidget);

      // The highlight is a timer of the screen, gone with it.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('stops at the tightest zoom of a short range', (tester) async {
      final harness = await pumpWith(
        tester,
        const CameraControls(range: ZoomRange(1, 1.5)),
      );

      // The label promises the zoom the tap really goes to.
      expect(find.byTooltip('Zoom 1.0×. Tap to go to 1.5×'), findsOneWidget);
      await tester.tap(_zoom);
      await tester.pump();
      expect(harness.fakeCamera.controls.value.zoom, 1.5);
      expect(find.byTooltip('Zoom 1.5×. Tap to go to 1.0×'), findsOneWidget);

      await tester.tap(_zoom);
      await tester.pump();
      expect(harness.fakeCamera.controls.value.zoom, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is not shown when the camera cannot zoom', (tester) async {
      await pumpWith(tester, const CameraControls(torchAvailable: true));
      expect(_zoom, findsNothing);
      expect(_torch, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('has labels in both languages', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpWith(tester, _both);
        expect(
          find.bySemanticsLabel('Zoom 1.0×. Tap to go to 2.0×'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpWith(tester, _both, locale: const Locale('es'));
        expect(
          find.bySemanticsLabel('Zoom 1,0×. Toca para ir a 2,0×'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    });

    testWidgets('does not leave timers behind with reduced motion', (
      tester,
    ) async {
      await pumpWith(
        tester,
        _both,
        mediaQuery: const MediaQueryData(
          size: Size(800, 600),
          disableAnimations: true,
        ),
      );
      await tester.tap(_zoom);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('pinch and swipe', () {
    testWidgets('a pinch zooms and does not change the style', (tester) async {
      final harness = await pumpWith(tester, _both);
      final style = harness.styles.style.id;

      await pinch(tester, fromSpan: 100, toSpan: 300);

      final zoom = harness.fakeCamera.controls.value.zoom;
      expect(zoom, inExclusiveRange(2, 4));
      expect(find.text('${zoom.toStringAsFixed(1)}×'), findsOneWidget);
      expect(harness.styles.style.id, style);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a pinch that travels sideways is not a swipe', (tester) async {
      final harness = await pumpWith(tester, _both);
      final style = harness.styles.style.id;

      await pinch(tester, fromSpan: 100, toSpan: 200, drift: 200);
      await tester.pumpAndSettle();

      expect(harness.fakeCamera.controls.value.zoom, greaterThan(1));
      expect(harness.styles.style.id, style);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a swipe that turns into a pinch never changes the style', (
      tester,
    ) async {
      final harness = await pumpWith(tester, _both);
      final style = harness.styles.style.id;

      // The first finger already travelled further than a swipe needs.
      final a = await tester.startGesture(const Offset(400, 150));
      await a.moveBy(const Offset(-120, 0));
      await tester.pump();
      final b = await tester.startGesture(const Offset(600, 150));
      for (var i = 0; i < 8; i++) {
        await a.moveBy(const Offset(-15, 0));
        await b.moveBy(const Offset(15, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Lifting the fingers one after the other does not swipe either.
      await a.up();
      await tester.pump();
      await b.up();
      await tester.pumpAndSettle();

      expect(harness.styles.style.id, style);
      expect(harness.fakeCamera.controls.value.zoom, greaterThan(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a one finger swipe changes the style and not the zoom', (
      tester,
    ) async {
      final harness = await pumpWith(tester, _both);
      final style = harness.styles.style.id;

      await tester.dragFrom(const Offset(400, 150), const Offset(-200, 0));
      await tester.pumpAndSettle();

      expect(harness.styles.style.id, isNot(style));
      expect(harness.fakeCamera.controls.value.zoom, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('the zoom stays inside the range of the camera', (
      tester,
    ) async {
      final harness = await pumpWith(tester, _both);

      await pinch(tester, fromSpan: 60, toSpan: 780);
      expect(harness.fakeCamera.controls.value.zoom, 8);

      await pinch(tester, fromSpan: 780, toSpan: 60);
      expect(harness.fakeCamera.controls.value.zoom, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a pinch without zoom on the camera does nothing', (
      tester,
    ) async {
      final harness = await pumpWith(tester, null);
      final style = harness.styles.style.id;

      await pinch(tester, fromSpan: 100, toSpan: 300);

      expect(harness.fakeCamera.controls.value.zoom, 1);
      expect(harness.styles.style.id, style);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('gesture helpers', () {
    test('a second finger cancels the swipe for good', () {
      final swipe = StyleSwipeGesture()..start(const Offset(300, 300));
      swipe.update(const Offset(300, 300), pointerCount: 2);
      swipe.update(const Offset(100, 300));
      expect(swipe.end(800), isNull);

      swipe.start(const Offset(300, 300));
      swipe.update(const Offset(100, 300));
      expect(swipe.end(800), 1);
    });

    test('a swipe is given up when a second finger lands', () {
      final swipe = StyleSwipeGesture()..start(const Offset(300, 300));
      swipe.update(const Offset(100, 300));
      swipe.markMultiTouch();
      expect(swipe.end(800), isNull);
    });

    test('the pinch starts again whenever the fingers change', () {
      final pinch = PinchZoomGesture()..start();
      expect(pinch.update(pointerCount: 1, scale: 1, currentZoom: 1), isNull);
      expect(pinch.update(pointerCount: 2, scale: 1, currentZoom: 1), 1);
      expect(pinch.update(pointerCount: 2, scale: 2, currentZoom: 1), 2);
      // One finger leaves and comes back: the zoom of now is the new base.
      expect(pinch.update(pointerCount: 1, scale: 1, currentZoom: 2), isNull);
      expect(pinch.update(pointerCount: 2, scale: 1, currentZoom: 2), 2);
      expect(pinch.update(pointerCount: 2, scale: 2, currentZoom: 2), 4);
    });

    test('the zoom ranges and the quick zoom', () {
      const range = ZoomRange(1, 8);
      expect(range.clamp(0.2), 1);
      expect(range.clamp(3), 3);
      expect(range.clamp(30), 8);
      expect(range.clamp(double.nan), 1);
      expect(const CameraControls(range: range).nextQuickZoom, 2);
      expect(const CameraControls(range: range, zoom: 2).nextQuickZoom, 1);
      expect(const CameraControls(range: range, zoom: 5).nextQuickZoom, 1);
      expect(CameraControls.none.zoomAvailable, isFalse);
      expect(
        const CameraControls(range: ZoomRange(1, 1.1)).zoomAvailable,
        isFalse,
      );
      expect(const CameraControls(range: range).zoomAvailable, isTrue);
    });
  });

  group('grid', () {
    testWidgets('is off by default and follows the setting', (tester) async {
      final harness = await pumpWith(tester, null);
      expect(find.byKey(const ValueKey('vf-grid')), findsNothing);

      await harness.settings.setGridEnabled(true);
      await tester.pump();
      expect(find.byKey(const ValueKey('vf-grid')), findsOneWidget);

      await harness.settings.setGridEnabled(false);
      await tester.pump();
      expect(find.byKey(const ValueKey('vf-grid')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sits above the preview, below the controls, outside the '
        'effect', (tester) async {
      final store = InMemoryPreferencesStore();
      final settings = AppSettings(store: store);
      await settings.load();
      await settings.setGridEnabled(true);
      final harness = await pumpWith(tester, _both, settings: settings);
      final preview = await tester.runAsync(buildTestImage);
      harness.fakeCamera.publishFrame(preview!);
      await tester.pump();

      final grid = find.byKey(const ValueKey('vf-grid'));
      expect(grid, findsOneWidget);
      // It takes no touch: the swipe and the buttons below and above work.
      expect(
        find.descendant(of: grid, matching: find.byType(IgnorePointer)),
        findsWidgets,
      );
      // It is not part of the preview that the effect draws.
      expect(
        find.descendant(of: _preview, matching: find.byType(EffectView)),
        findsOneWidget,
      );
      expect(find.descendant(of: _preview, matching: grid), findsNothing);
      // Paint order is tree order: preview, then grid, then the controls.
      final widgets = tester.allWidgets.toList();
      final previewAt = widgets.indexOf(tester.widget(_preview));
      final gridAt = widgets.indexOf(tester.widget(grid));
      final controlsAt = widgets.indexOf(
        tester.widget(find.byKey(const ValueKey('vf-settings'))),
      );
      expect(previewAt, lessThan(gridAt));
      expect(gridAt, lessThan(controlsAt));
      await tester.tap(find.byKey(const ValueKey('vf-settings')));
      await tester.pumpAndSettle();
      expect(harness.fakeCamera.paused, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is drawn at the thirds of the screen', (tester) async {
      final settings = AppSettings(store: InMemoryPreferencesStore());
      await settings.load();
      await settings.setGridEnabled(true);
      await pumpWith(tester, null, settings: settings);

      final painter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('vf-grid-paint')))
          .painter!;
      final lines = <Offset>[];
      final recorder = _RecordingCanvas(lines);
      painter.paint(recorder, const Size(300, 600));

      // Two vertical and two horizontal lines, each with its own shadow.
      expect(lines.where((o) => o.dx == 100), isNotEmpty);
      expect(lines.where((o) => o.dx == 200), isNotEmpty);
      expect(lines.where((o) => o.dy == 200), isNotEmpty);
      expect(lines.where((o) => o.dy == 400), isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('is remembered between sessions', (tester) async {
      final store = InMemoryPreferencesStore();
      final first = AppSettings(store: store);
      await first.load();
      expect(first.gridEnabled, isFalse);
      await first.setGridEnabled(true);

      final second = AppSettings(store: store);
      await second.load();
      expect(second.gridEnabled, isTrue);
    });

    testWidgets('is switched in the settings screen', (tester) async {
      final settings = AppSettings(store: InMemoryPreferencesStore());
      await settings.load();
      await pumpSettingsScreen(tester, settings);

      await tester.scrollUntilVisible(
        find.text('Grid'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(settings.gridEnabled, isFalse);
      await tester.tap(find.text('Grid'));
      await tester.pump();
      expect(settings.gridEnabled, isTrue);
      await tester.tap(find.text('Grid'));
      await tester.pump();
      expect(settings.gridEnabled, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('layout', () {
    for (final size in [const Size(320, 568), const Size(393, 852)]) {
      testWidgets('the rail has full touch targets and clears the controls '
          'on $size', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final handle = tester.ensureSemantics();
        try {
          const padding = EdgeInsets.only(top: 48, bottom: 24);
          await pumpWith(
            tester,
            _both,
            locale: const Locale('es'),
            mediaQuery: MediaQueryData(
              size: size,
              padding: padding,
              textScaler: const TextScaler.linear(1.3),
            ),
          );
          final safe = Rect.fromLTRB(
            0,
            padding.top,
            size.width,
            size.height - padding.bottom,
          );
          final others = [
            'vf-meters',
            'vf-settings',
            'vf-style-bar',
            'vf-auto-shot',
            'vf-shutter',
            'vf-flip',
            'vf-hint',
            'vf-status',
          ];
          for (final key in ['vf-torch', 'vf-zoom']) {
            final finder = find.byKey(ValueKey(key));
            expect(finder.hitTestable(), findsOneWidget, reason: key);
            final rect = tester.getRect(finder);
            expect(rect.width, greaterThanOrEqualTo(48), reason: key);
            expect(rect.height, greaterThanOrEqualTo(48), reason: key);
            expect(safe.contains(rect.topLeft), isTrue, reason: key);
            expect(safe.contains(rect.bottomRight), isTrue, reason: key);
            expect(
              tester.getSemantics(finder).rect.width,
              greaterThanOrEqualTo(48),
            );
            for (final other in others) {
              expect(
                rect.overlaps(tester.getRect(find.byKey(ValueKey(other)))),
                isFalse,
                reason: '$key overlaps $other',
              );
            }
          }
          expect(
            tester.getRect(_torch).overlaps(tester.getRect(_zoom)),
            isFalse,
          );
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        } finally {
          handle.dispose();
        }
      });
    }

    testWidgets('the hint keeps clear of the rail', (tester) async {
      const size = Size(393, 852);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpWith(
        tester,
        _both,
        mediaQuery: const MediaQueryData(size: size),
      );
      final hint = find.byKey(const ValueKey('vf-hint'));
      expect(hint, findsOneWidget);
      for (final rail in [_torch, _zoom]) {
        expect(tester.getRect(hint).overlaps(tester.getRect(rail)), isFalse);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

/// A canvas that only remembers where the lines start.
class _RecordingCanvas implements Canvas {
  _RecordingCanvas(this.starts);
  final List<Offset> starts;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => starts.add(p1);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
