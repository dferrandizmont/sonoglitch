import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_shutter.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';

void main() {
  for (final (language, burstLabel) in [('en', 'Burst'), ('es', 'Ráfaga')]) {
    testWidgets('the shutter exposes and invokes $burstLabel in $language', (
      tester,
    ) async {
      var bursts = 0;
      var singles = 0;
      Future<void> pump({
        bool busy = false,
        bool counting = false,
        bool enabled = true,
      }) => tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ViewfinderShutterRow(
              armed: false,
              busy: busy,
              counting: counting,
              pulse: const AlwaysStoppedAnimation(0),
              onAutoShot: () {},
              onShutter: () => singles++,
              onBurst: enabled ? () => bursts++ : null,
              onFlip: () {},
              shutterLabel: 'Shutter',
              cancelLabel: 'Cancel',
            ),
          ),
        ),
      );
      await pump();
      final shutter = find.bySemanticsLabel('Shutter');
      final action = CustomSemanticsAction(label: burstLabel);
      final data = tester.getSemantics(shutter).getSemanticsData();
      expect(data.customSemanticsActionIds, [
        CustomSemanticsAction.getIdentifier(action),
      ]);
      tester.semantics.customAction(find.semantics.byLabel('Shutter'), action);
      expect(bursts, 1);

      await tester.longPress(find.byKey(const ValueKey('vf-shutter')));
      expect(bursts, 2);
      expect(singles, 0);
      await tester.tap(shutter);
      expect(singles, 1);
      expect(bursts, 2);

      await pump(busy: true);
      expect(
        tester
            .getSemantics(shutter)
            .getSemanticsData()
            .hasAction(SemanticsAction.customAction),
        isFalse,
      );
      await pump(counting: true);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Cancel'))
            .getSemanticsData()
            .hasAction(SemanticsAction.customAction),
        isFalse,
      );
      await pump(enabled: false);
      expect(
        tester
            .getSemantics(shutter)
            .getSemanticsData()
            .hasAction(SemanticsAction.customAction),
        isFalse,
      );
    });
  }
}
