import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/export/export_quality.dart';
import 'package:sonoglitch/features/result/capture_result.dart';
import 'package:sonoglitch/features/result/result_burst_strip.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';

import '../support/fakes.dart';
import '../support/style_fakes.dart';

class _ThumbnailSource extends CloningSource {
  _ThumbnailSource(super.image) : super(width: 4000, height: 3000);
  final gate = Completer<void>();
  ui.Image? decoded;

  @override
  Future<ui.Image> decode(int width, int height) async {
    final image = decoded = await super.decode(width, height);
    await gate.future;
    return image;
  }
}

void main() {
  testWidgets('burst thumbnails are bounded, sequential and disposed', (
    tester,
  ) async {
    final image = (await tester.runAsync(buildTestImage))!;
    addTearDown(image.dispose);
    final sources = [
      for (var index = 0; index < 4; index++) _ThumbnailSource(image),
    ];
    final frames = [
      for (final source in sources)
        CaptureResult.source(
          source: source,
          render: (image, _) async => image.clone(),
          quality: ExportQuality.high,
          ambient: AmbientState.calm,
          styleId: 'static',
        ),
    ];
    var selected = 0;
    Future<void> pump(Locale locale, {bool enabled = true}) =>
        tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ResultBurstStrip(
                frames: frames,
                selected: selected,
                onSelect: enabled ? (index) => selected = index : null,
              ),
            ),
          ),
        );

    await pump(const Locale('en'));
    expect(sources.first.requests, [(144, 108)]);
    expect(sources[1].requests, isEmpty);
    final second = find.bySemanticsLabel('Photo 2 of 4');
    expect(second, findsOneWidget);
    await tester.tap(second);
    expect(selected, 1);
    await pump(const Locale('es'), enabled: false);
    final secondLabel = find.bySemanticsLabel('Foto 2 de 4');
    expect(
      tester.getSemantics(secondLabel),
      matchesSemantics(
        label: 'Foto 2 de 4',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasEnabledState: true,
      ),
    );

    sources.first.gate.complete();
    await tester.pump();
    expect(sources[1].requests, [(144, 108)]);
    expect(sources[2].requests, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(sources.first.decoded!.debugDisposed, isTrue);
    sources[1].gate.complete();
    await tester.pump();
    expect(sources[1].decoded!.debugDisposed, isTrue);
    expect(sources[2].requests, isEmpty);
  });

  testWidgets('tiles show a placeholder until decoded and mark the selection', (
    tester,
  ) async {
    final image = (await tester.runAsync(buildTestImage))!;
    addTearDown(image.dispose);
    final sources = [
      for (var index = 0; index < 4; index++) _ThumbnailSource(image),
    ];
    final frames = [
      for (final source in sources)
        CaptureResult.source(
          source: source,
          render: (image, _) async => image.clone(),
          quality: ExportQuality.high,
          ambient: AmbientState.calm,
          styleId: 'static',
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ResultBurstStrip(frames: frames, selected: 2, onSelect: (_) {}),
        ),
      ),
    );
    expect(find.text('BURST'), findsOneWidget);
    // Four numbered tiles; none has its preview yet.
    for (final number in ['1', '2', '3', '4']) {
      expect(find.text(number), findsOneWidget);
    }
    expect(find.byIcon(Icons.image_outlined), findsNWidgets(4));
    expect(find.byType(RawImage), findsNothing);
    // Only the selected tile carries the check.
    double markOpacity(int index) => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(ValueKey('res-burst-$index')),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect([for (var i = 0; i < 4; i++) markOpacity(i)], [0, 0, 1, 0]);

    sources.first.gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsNWidgets(3));
    for (final source in sources.skip(1)) {
      source.gate.complete();
    }
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNWidgets(4));
    expect(find.byIcon(Icons.image_outlined), findsNothing);
  });

  testWidgets('a frame whose preview fails stays selectable', (tester) async {
    final image = (await tester.runAsync(buildTestImage))!;
    addTearDown(image.dispose);
    final frames = [
      CaptureResult.source(
        source: _FailingSource(image),
        render: (image, _) async => image.clone(),
        quality: ExportQuality.high,
        ambient: AmbientState.calm,
        styleId: 'static',
      ),
    ];
    var selected = -1;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ResultBurstStrip(
            frames: frames,
            selected: 0,
            onSelect: (index) => selected = index,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Photo 1 of 1'));
    expect(selected, 0);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the notice reads in full at text scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const Scaffold(
            body: ResultBurstNotice(
              message: 'No se han podido hacer todas las fotos.',
            ),
          ),
        ),
      );
      expect(
        find.bySemanticsLabel('No se han podido hacer todas las fotos.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      final box = tester.getRect(
        find.byKey(const ValueKey('res-burst-notice')),
      );
      expect(box.right, lessThanOrEqualTo(320));
    });
  }
}

class _FailingSource extends CloningSource {
  _FailingSource(super.image) : super(width: 4000, height: 3000);

  @override
  Future<ui.Image> decode(int width, int height) =>
      Future.error(StateError('no preview'));
}
