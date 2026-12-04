import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/features/result/result_toolbar.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool savingAll,
    bool reduced = false,
    double scale = 1,
    Size size = const Size(360, 640),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: ResultToolbar(
            busy: savingAll,
            ready: !savingAll,
            onRetake: () {},
            onShare: () {},
            onSave: () {},
            onSaveAll: () {},
            savingAll: savingAll,
          ),
        ),
      ),
    );
  }

  testWidgets('Save all shows its progress while the photos are saved', (
    tester,
  ) async {
    await pump(tester, savingAll: false);
    expect(find.text('Save all'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await pump(tester, savingAll: true);
    expect(find.text('Saving…'), findsOneWidget);
    expect(find.text('Save all'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // The other buttons wait, and the target keeps its size.
    final button = find.byType(OutlinedButton).last;
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
  });

  testWidgets('with reduced motion the progress is a still glyph', (
    tester,
  ) async {
    await pump(tester, savingAll: true, reduced: true);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
    await tester.pumpAndSettle();
  });

  for (final (scale, size) in [
    (2.0, const Size(360, 640)),
    (1.0, const Size(640, 360)),
  ]) {
    testWidgets('the saving state fits at scale $scale in $size', (
      tester,
    ) async {
      await pump(tester, savingAll: true, scale: scale, size: size);
      expect(tester.takeException(), isNull);
      final rect = tester.getRect(find.text('Saving…'));
      expect(rect.right, lessThanOrEqualTo(size.width));
    });
  }
}
