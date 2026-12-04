import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/camera/burst_cache.dart';
import 'package:sonoglitch/camera/camera_service.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_burst_ring.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_controls.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_shutter.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

Widget _app(
  Widget child, {
  String language = 'en',
  bool reduced = false,
  double scale = 1,
}) => MaterialApp(
  locale: Locale(language),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, home) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      disableAnimations: reduced,
      textScaler: TextScaler.linear(scale),
    ),
    child: home!,
  ),
  home: Scaffold(body: Center(child: child)),
);

Widget _shutter({
  required bool burstActive,
  int burstShot = 0,
  bool busy = false,
}) => ViewfinderShutterRow(
  armed: false,
  busy: busy,
  burstActive: burstActive,
  burstShot: burstShot,
  pulse: const AlwaysStoppedAnimation(0),
  onAutoShot: () {},
  onShutter: () {},
  onBurst: () {},
  onFlip: () {},
  shutterLabel: 'Shutter',
);

/// How many arcs of the ring are lit, read from the painter.
double _lit(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey('vf-burst-ring')),
  );
  return (paint.painter! as BurstRingPainter).lit;
}

void main() {
  testWidgets('the ring shows round the shutter only while a burst runs', (
    tester,
  ) async {
    final ring = find.byKey(const ValueKey('vf-burst-ring'));
    await tester.pumpWidget(_app(_shutter(burstActive: false)));
    expect(ring, findsNothing);

    await tester.pumpWidget(_app(_shutter(burstActive: true, busy: true)));
    expect(ring, findsOneWidget);
    // The ring is a halo: it sits outside the shutter and takes no touches.
    final shutter = tester.getRect(find.byKey(const ValueKey('vf-shutter')));
    final halo = tester.getRect(ring);
    expect(halo.width, greaterThan(shutter.width));
    expect(halo.center, shutter.center);

    await tester.pumpWidget(_app(_shutter(burstActive: false)));
    expect(ring, findsNothing);
  });

  testWidgets('the lit arcs count the photos taken, and fill in', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_shutter(burstActive: true, busy: true)));
    expect(_lit(tester), 0);
    for (final shot in [1, 2, 3, 4]) {
      await tester.pumpWidget(
        _app(_shutter(burstActive: true, burstShot: shot, busy: true)),
      );
      // The arc fills over a moment, not at once.
      await tester.pump(const Duration(milliseconds: 20));
      expect(_lit(tester), inExclusiveRange(shot - 1, shot));
      await tester.pumpAndSettle();
      expect(_lit(tester), shot.toDouble());
    }
    // Never more arcs than photos of a burst.
    await tester.pumpWidget(
      _app(_shutter(burstActive: true, burstShot: 9, busy: true)),
    );
    await tester.pumpAndSettle();
    expect(_lit(tester), 4);
  });

  testWidgets('with reduced motion the arcs light at once', (tester) async {
    await tester.pumpWidget(
      _app(_shutter(burstActive: true, busy: true), reduced: true),
    );
    await tester.pumpWidget(
      _app(
        _shutter(burstActive: true, burstShot: 2, busy: true),
        reduced: true,
      ),
    );
    await tester.pump();
    expect(_lit(tester), 2);
    await tester.pumpAndSettle();
  });

  for (final (language, waiting, count) in [
    ('en', 'Taking a burst…', 'Taking photo 3 of 4…'),
    ('es', 'Haciendo una ráfaga…', 'Haciendo la foto 3 de 4…'),
  ]) {
    testWidgets('the status line follows the burst in $language', (
      tester,
    ) async {
      Widget slot({bool burst = true, int shot = 0}) => ViewfinderStatusSlot(
        capturing: true,
        armed: false,
        burst: burst,
        burstShot: shot,
      );
      await tester.pumpWidget(_app(slot(), language: language));
      expect(find.text(waiting), findsOneWidget);
      await tester.pumpWidget(_app(slot(shot: 3), language: language));
      expect(find.text(count), findsOneWidget);
      await tester.pumpWidget(_app(slot(burst: false), language: language));
      expect(find.text(waiting), findsNothing);
      expect(find.text(count), findsNothing);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('the burst tip sits in the status line at scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          ViewfinderStatusSlot(
            capturing: false,
            armed: false,
            hint: 'Hold the shutter for a burst of 4.',
            dismissible: true,
          ),
          scale: scale,
        ),
      );
      expect(find.byIcon(Icons.burst_mode_outlined), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(tester.takeException(), isNull);
      // It keeps the slot: nothing around it moves.
      expect(
        tester.getSize(find.byKey(const ValueKey('vf-status'))).height,
        24,
      );
    });
  }

  testWidgets('anything the camera says takes the place of the tip', (
    tester,
  ) async {
    for (final slot in [
      const ViewfinderStatusSlot(capturing: true, armed: false, hint: 'Tip'),
      const ViewfinderStatusSlot(capturing: false, armed: true, hint: 'Tip'),
      const ViewfinderStatusSlot(
        capturing: false,
        armed: false,
        error: 'Oops',
        hint: 'Tip',
      ),
    ]) {
      await tester.pumpWidget(_app(slot));
      expect(find.text('Tip'), findsNothing);
      expect(find.byIcon(Icons.burst_mode_outlined), findsNothing);
    }
  });

  group('on the screen', () {
    const tip = 'Hold the shutter for a burst of 4.';

    Future<ViewfinderHarness> pump(
      WidgetTester tester, {
      _BurstCamera? camera,
      bool tipsSeen = false,
      bool burstTipSeen = false,
    }) {
      final settings = AppSettings(
        store: InMemoryPreferencesStore({
          AppSettings.tipsSeenKey: tipsSeen,
          AppSettings.burstTipSeenKey: burstTipSeen,
        }),
      );
      return pumpViewfinder(tester, camera: camera, settings: settings);
    }

    testWidgets(
      'upgraders who dismissed the first tip still get the burst tip',
      (tester) async {
        final harness = await pump(tester, tipsSeen: true);
        expect(harness.settings.tipsSeen, isTrue);
        expect(find.text(tip), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('it is not shown to someone who has seen it', (tester) async {
      await pump(tester, tipsSeen: true, burstTipSeen: true);
      expect(find.text(tip), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('tapping the line dismisses it for good', (tester) async {
      final harness = await pump(tester, tipsSeen: true);
      await tester.tap(find.text(tip));
      await tester.pump();
      expect(find.text(tip), findsNothing);
      expect(harness.settings.burstTipSeen, isTrue);
      expect(
        await harness.settings.store.getBool(
          AppSettings.burstTipSeenKey,
          defaultValue: false,
        ),
        isTrue,
      );
      // The first-run tip is a different flag and stays as it was.
      expect(harness.settings.tipsSeen, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a screen reader dismisses the tip from a 48 high target', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final harness = await pump(tester, tipsSeen: true);
      final node = tester.getSemantics(find.bySemanticsLabel(tip));
      expect(node.rect.height, greaterThanOrEqualTo(48));
      expect(node.rect.width, greaterThanOrEqualTo(48));
      tester.semantics.tap(find.semantics.byLabel(tip));
      await tester.pump();
      expect(harness.settings.burstTipSeen, isTrue);
      expect(find.text(tip), findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a burst answers the tip, and shows the count on the ring', (
      tester,
    ) async {
      final camera = _BurstCamera();
      final harness = await pump(tester, camera: camera, tipsSeen: true);
      final ring = find.byKey(const ValueKey('vf-burst-ring'));
      expect(find.text(tip), findsOneWidget);
      expect(ring, findsNothing);

      await tester.longPress(find.byKey(const ValueKey('vf-shutter')));
      await tester.pump();
      expect(camera.bursts, 1);
      expect(harness.settings.burstTipSeen, isTrue);
      expect(ring, findsOneWidget);
      expect(find.textContaining('Taking'), findsOneWidget);
      expect(find.text(tip), findsNothing);

      // The camera took two photos: two arcs lit, and the line says which.
      await tester.pump(const Duration(milliseconds: 400));
      expect(_lit(tester), 2);
      expect(find.text('Taking photo 2 of 4…'), findsOneWidget);

      camera.gate.completeError(StateError('stop'));
      await tester.pump();
      await tester.pump();
      expect(ring, findsNothing);
      expect(find.textContaining('Taking'), findsNothing);
      // It does not come back.
      expect(find.text(tip), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a plain photo leaves the tip alone', (tester) async {
      final harness = await pump(tester, tipsSeen: true);
      await tester.tap(find.byKey(const ValueKey('vf-shutter')));
      await tester.pump();
      expect(harness.settings.burstTipSeen, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

class _BurstCamera extends FakeCameraService {
  _BurstCamera() : super(light: LightService(), log: DebugLog());

  final gate = Completer<void>();
  int bursts = 0;

  @override
  Future<({List<({StillCapture still, T frozen})> frames, bool timedOut})>
  captureBurst<T>({
    required BurstCache cache,
    required T Function() freeze,
  }) async {
    bursts++;
    for (var shot = 0; shot < 2; shot++) {
      freeze();
    }
    await gate.future;
    return (frames: <({StillCapture still, T frozen})>[], timedOut: false);
  }
}
