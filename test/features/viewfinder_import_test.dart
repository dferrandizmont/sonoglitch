import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/routes.dart';

import '../support/fakes.dart';
import '../support/harness.dart';
import '../support/import_fakes.dart';

final _import = find.byKey(const ValueKey('vf-import'));
final _settings = find.byKey(const ValueKey('vf-settings'));

void main() {
  /// Lets a real decode of the chosen photo finish, which the fake clock of a
  /// widget test cannot do on its own.
  Future<void> letDecodeFinish(
    WidgetTester tester, {
    bool Function()? until,
  }) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (until != null && until()) break;
      if (until == null && i >= 3) break;
    }
    await tester.pump();
  }

  testWidgets('the gallery button is a 48 dp button with its own label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpViewfinder(tester, photoPicker: FakePhotoPicker());
      expect(_import, findsOneWidget);
      expect(tester.getSize(_import), const Size(48, 48));
      expect(_import.hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Import a photo from the gallery'),
        ),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          label: 'Import a photo from the gallery',
        ),
      );
      // It sits by the settings button, not over the shutter or the rail.
      expect(
        tester.getTopRight(_import).dx,
        lessThan(tester.getTopLeft(_settings).dx),
      );
      expect(tester.getTopLeft(_import).dy, tester.getTopLeft(_settings).dy);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the label is in Spanish too', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpViewfinder(
        tester,
        photoPicker: FakePhotoPicker(),
        locale: const Locale('es'),
      );
      expect(
        find.bySemanticsLabel('Importar una foto de la galería'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      handle.dispose();
    }
  });

  testWidgets('it stays reachable on a 320 dp screen with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpViewfinder(
      tester,
      photoPicker: FakePhotoPicker(),
      mediaQuery: const MediaQueryData(
        size: Size(320, 568),
        textScaler: TextScaler.linear(2),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_import.hitTestable(), findsOneWidget);
    expect(_settings.hitTestable(), findsOneWidget);
    expect(tester.getSize(_import).width, greaterThanOrEqualTo(48));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelling the picker returns to the viewfinder silently', (
    tester,
  ) async {
    final picker = FakePhotoPicker();
    final harness = await pumpViewfinder(tester, photoPicker: picker);
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(picker.calls, 1);
    expect(harness.pushed, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    // The button is available again for another try.
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(picker.calls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a photo that cannot be decoded shows a short message', (
    tester,
  ) async {
    final picker = FakePhotoPicker(
      bytes: Uint8List.fromList(List<int>.filled(64, 3)),
    );
    final harness = await pumpViewfinder(tester, photoPicker: picker);
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(harness.pushed, isEmpty);
    expect(find.text('That photo could not be opened.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a picker that fails shows the same message, in Spanish', (
    tester,
  ) async {
    final picker = FakePhotoPicker(
      error: PlatformException(code: 'already_active'),
    );
    final harness = await pumpViewfinder(
      tester,
      photoPicker: picker,
      locale: const Locale('es'),
    );
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(harness.pushed, isEmpty);
    expect(find.text('No se pudo abrir esa foto.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a chosen photo opens the import screen with the photo', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(
      () => solidPng(40, 20, const ui.Color(0xFF808080)),
    ))!;
    final picker = FakePhotoPicker(bytes: bytes);
    final harness = await pumpViewfinder(tester, photoPicker: picker);
    await tester.tap(_import);
    await letDecodeFinish(tester, until: () => harness.pushed.isNotEmpty);

    final route = harness.pushed.single;
    expect(route.name, Routes.importPhoto);
    final photo = route.arguments! as ImportedPhoto;
    expect(photo.source.width, 40);
    expect(photo.source.height, 20);
    expect(photo.initialLight, inExclusiveRange(0.4, 0.6));
    expect(find.byType(SnackBar), findsNothing);
    photo.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'startup opens a recovered selection without reopening the picker',
    (tester) async {
      final picker = FakePhotoPicker(
        recoveredBytes: await tester.runAsync(
          () => solidPng(40, 20, const ui.Color(0xFF808080)),
        ),
      );
      final harness = await pumpViewfinder(tester, photoPicker: picker);
      await letDecodeFinish(tester, until: () => harness.pushed.isNotEmpty);

      final route = harness.pushed.single;
      expect(route.name, Routes.importPhoto);
      final photo = route.arguments! as ImportedPhoto;
      expect((photo.source.width, photo.source.height), (40, 20));
      photo.dispose();
      expect(picker.recoveryCalls, 1);
      expect(picker.calls, 0);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a second tap while the photo is being chosen is ignored', (
    tester,
  ) async {
    final gate = Completer<void>();
    final picker = FakePhotoPicker()..gate = gate;
    await pumpViewfinder(tester, photoPicker: picker);
    await tester.tap(_import);
    await tester.pump();
    // The person is still choosing: the button is off and a tap does nothing.
    await tester.tap(_import, warnIfMissed: false);
    await tester.pump();
    expect(picker.calls, 1);
    gate.complete();
    await letDecodeFinish(tester);
    expect(picker.calls, 1);
    // Once the picker is done, the button works again.
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(picker.calls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the import does not touch the camera', (tester) async {
    final harness = await pumpViewfinder(
      tester,
      photoPicker: FakePhotoPicker(),
      styles: FakeStyleController(log: DebugLog()),
    );
    final captures = harness.fakeCamera.captures;
    await tester.tap(_import);
    await letDecodeFinish(tester);
    expect(harness.fakeCamera.captures, captures);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
