import 'dart:ui' show SemanticsAction, Tristate;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/effects/style_definition.dart';
import 'package:sonoglitch/features/settings/self_timer.dart';
import 'package:sonoglitch/features/viewfinder/viewfinder_controls.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/theme/app_theme.dart';

import 'a11y_screens.dart';

/// The language and window combinations that every screen is checked in.
const _envs = [
  A11yEnv(),
  A11yEnv(locale: Locale('es')),
  A11yEnv(textScale: 2, size: A11yEnv.small),
  A11yEnv(locale: Locale('es'), textScale: 2, size: A11yEnv.small),
];

SemanticsNode _root(WidgetTester tester) =>
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!;

/// Every node that a screen reader can reach, with its merged data.
List<(SemanticsNode, SemanticsData)> _nodes(WidgetTester tester) {
  final nodes = <(SemanticsNode, SemanticsData)>[];
  void visit(SemanticsNode node) {
    node.visitChildren((child) {
      visit(child);
      return true;
    });
    if (node.isMergedIntoParent ||
        node.isInvisible ||
        node.flagsCollection.isHidden) {
      return;
    }
    nodes.add((node, node.getSemanticsData()));
  }

  visit(_root(tester));
  return nodes;
}

const _controlActions = [
  SemanticsAction.tap,
  SemanticsAction.longPress,
  SemanticsAction.increase,
  SemanticsAction.decrease,
  SemanticsAction.customAction,
];

/// What a screen reader says for [data], without the parts that repeat.
String _spoken(SemanticsData data) => [
  data.label,
  data.value,
  data.tooltip,
].where((part) => part.isNotEmpty).join(', ');

/// The problems of the semantics of the screen that a guideline does not
/// catch: a control that a reader can operate but not name, and a name that
/// is read twice.
List<String> _problems(WidgetTester tester) {
  final problems = <String>[];
  for (final (node, data) in _nodes(tester)) {
    final where = 'node ${node.id} "${_spoken(data)}"';
    final operable = _controlActions.any(data.hasAction);
    // A value is not a name: a slider that only says "42%" has none.
    if (operable && data.label.isEmpty && data.tooltip.isEmpty) {
      problems.add('$where can be operated but has no label or tooltip');
    }
    final lines = data.label
        .split('\n')
        .map((line) => line.trim().toLowerCase())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length != lines.toSet().length) {
      problems.add('$where repeats a line of its label: ${data.label}');
    }
    if (data.tooltip.isNotEmpty && data.tooltip == data.label) {
      problems.add('$where has the same label and tooltip');
    }
    if (data.value.isNotEmpty && data.value == data.label) {
      problems.add('$where has the same label and value');
    }
  }
  // Walking the screen must not say the same thing twice in a row, which is
  // what a row does when its children keep speaking next to their parent.
  final walk = _walk(tester);
  for (var i = 1; i < walk.length; i++) {
    if (walk[i].isNotEmpty && walk[i] == walk[i - 1]) {
      problems.add('"${walk[i]}" is read twice in a row');
    }
  }
  return problems;
}

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  expect(_problems(tester), isEmpty);
}

/// The names that a screen reader says, in the order it walks the screen.
List<String> _walk(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    _spoken(node.getSemanticsData()),
];

/// Checks that the first node that starts with each of [names] comes after
/// the one before it.
void _expectOrder(WidgetTester tester, List<String> names) {
  final walk = _walk(tester);
  var last = -1;
  for (final name in names) {
    final index = walk.indexWhere((spoken) => spoken.startsWith(name));
    expect(index, isNot(-1), reason: '"$name" is not in $walk');
    expect(index, greaterThan(last), reason: '"$name" is out of order: $walk');
    last = index;
  }
}

SemanticsData _data(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).getSemanticsData();

/// The data of the one node that a screen reader says as [text].
SemanticsData _spokenData(WidgetTester tester, String text) {
  final found = [
    for (final (_, data) in _nodes(tester))
      if (_spoken(data) == text) data,
  ];
  expect(found, hasLength(1), reason: 'the nodes that say "$text"');
  return found.single;
}

/// The one node of the screen with this label.
SemanticsNode _node(String label) =>
    find.semantics.byLabel(label).evaluate().single;

Finder _key(String key) => find.byKey(ValueKey(key));

/// The node of a control of the viewfinder: its press target, when it has one.
Finder _control(String key) {
  final inner = find.descendant(
    of: _key(key),
    matching: find.byType(ViewfinderPressTarget),
  );
  return inner.evaluate().isEmpty ? _key(key) : inner;
}

void main() {
  group('every screen meets the guidelines', () {
    for (final screen in a11yScreens()) {
      for (final env in _envs) {
        testWidgets('${screen.name} (${env.label})', (tester) async {
          final handle = tester.ensureSemantics();
          await screen.pump(tester, env);
          await _expectAccessible(tester);
          handle.dispose();
        });
      }
    }
  });

  group('viewfinder', () {
    for (final (locale, expected) in [
      (
        const Locale('en'),
        const {
          'vf-shutter': 'Take a photo',
          'vf-flip': 'Switch camera',
          'vf-auto-shot':
              'Auto shot: takes the photo on a loud sound or sudden move',
          'vf-import': 'Import a photo from the gallery',
          'vf-settings': 'Settings',
          'vf-meters': 'Live sound, light and movement. Tap for help',
          'vf-style-prev': 'Previous style',
          'vf-style-next': 'Next style',
          'vf-torch': 'Torch',
          'vf-zoom': 'Zoom 1.0×. Tap to go to 2.0×',
          'vf-timer': 'Self-timer: 3 seconds. Tap to change to 10 seconds',
        },
      ),
      (
        const Locale('es'),
        const {
          'vf-shutter': 'Hacer una foto',
          'vf-flip': 'Cambiar de cámara',
          'vf-auto-shot': 'Disparo auto: hace la foto con un ruido fuerte o un movimiento brusco',
          'vf-import': 'Importar una foto de la galería',
          'vf-settings': 'Ajustes',
          'vf-meters': 'Sonido, luz y movimiento en directo. Toca para ayuda',
          'vf-style-prev': 'Estilo anterior',
          'vf-style-next': 'Estilo siguiente',
          'vf-torch': 'Linterna',
          'vf-zoom': 'Zoom 1,0×. Toca para ir a 2,0×',
          'vf-timer':
              'Temporizador: 3 segundos. Toca para cambiar a 10 segundos',
        },
      ),
    ]) {
      testWidgets('names and roles of the controls in ${locale.languageCode}', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpFullViewfinder(tester, A11yEnv(locale: locale));
        for (final entry in expected.entries) {
          final data = _data(tester, _control(entry.key));
          expect(data.label, entry.value, reason: entry.key);
          expect(
            data.hasAction(SemanticsAction.tap),
            isTrue,
            reason: entry.key,
          );
          if (entry.key != 'vf-meters') {
            expect(
              data.flagsCollection.isButton,
              isTrue,
              reason: '${entry.key} is a button',
            );
          }
        }
        // The two switches say their state, the buttons do not pretend to.
        for (final key in ['vf-torch', 'vf-auto-shot']) {
          final flags = _data(tester, _control(key)).flagsCollection;
          expect(flags.isToggled, Tristate.isFalse, reason: key);
        }
        for (final key in ['vf-shutter', 'vf-flip', 'vf-zoom', 'vf-timer']) {
          expect(
            _data(tester, _control(key)).flagsCollection.isToggled,
            Tristate.none,
            reason: key,
          );
        }
        handle.dispose();
      });
    }

    testWidgets('the switches follow their state', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv());
      for (final key in ['vf-torch', 'vf-auto-shot']) {
        await tester.tap(_key(key));
        await a11ySettle(tester);
        expect(
          _data(tester, _control(key)).flagsCollection.isToggled,
          Tristate.isTrue,
          reason: key,
        );
      }
      handle.dispose();
    });

    testWidgets('a busy shutter and a locked timer say they are disabled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv());
      await tester.tap(_key('vf-shutter'));
      await a11ySettle(tester);
      // While the countdown runs the shutter cancels it and the rest locks.
      // The shutter is the way out of the countdown.
      expect(
        _spokenData(
          tester,
          'Cancel the self-timer',
        ).hasAction(SemanticsAction.tap),
        isTrue,
      );
      for (final label in [
        'Self-timer: 3 seconds. Tap to change to 10 seconds',
        'Auto shot: takes the photo on a loud sound or sudden move',
      ]) {
        final data = _spokenData(tester, label);
        expect(data.flagsCollection.isEnabled, Tristate.isFalse, reason: label);
        expect(data.hasAction(SemanticsAction.tap), isFalse, reason: label);
      }
      handle.dispose();
    });

    testWidgets('a screen reader walks the screen from top to bottom', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv(), hint: true);
      _expectOrder(tester, [
        'Live sound, light and movement',
        'Import a photo',
        'Settings',
        'Sound, light and movement bend the picture',
        'How it works',
        'Dismiss the tip',
        'Torch',
        'Zoom',
        'Self-timer',
        'Previous style',
        'Style: ',
        'Next style',
        'Auto shot',
        'Take a photo',
        'Switch camera',
        'Camera preview',
      ]);
      handle.dispose();
    });

    testWidgets('the swipe between styles is also an action of the picture', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final harness = await pumpFullViewfinder(tester, const A11yEnv());
      final preview = _node('Camera preview').getSemanticsData();
      expect(preview.hasAction(SemanticsAction.customAction), isTrue);
      final first = harness.styles.style.id;

      tester.semantics.customAction(
        find.semantics.byLabel('Camera preview'),
        const CustomSemanticsAction(label: 'Next style'),
      );
      await a11ySettle(tester);
      final second = harness.styles.style.id;
      expect(second, isNot(first));

      tester.semantics.customAction(
        find.semantics.byLabel('Camera preview'),
        const CustomSemanticsAction(label: 'Previous style'),
      );
      await a11ySettle(tester);
      expect(harness.styles.style.id, first);
      handle.dispose();
    });

    testWidgets('the picture says its actions in Spanish', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv(locale: Locale('es')));
      final preview = _node('Vista previa de la cámara');
      final labels = [
        for (final id in preview.getSemanticsData().customSemanticsActionIds!)
          CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(labels, ['Estilo siguiente', 'Estilo anterior']);
      handle.dispose();
    });

    testWidgets('the zoom and the style bar are the alternatives to gestures', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final harness = await pumpFullViewfinder(tester, const A11yEnv());
      // The pinch has the zoom button, which jumps between 1x and 2x.
      await tester.tap(_key('vf-zoom'));
      await a11ySettle(tester);
      expect(harness.fakeCamera.controls.value.zoom, 2);
      expect(
        _data(tester, _control('vf-zoom')).label,
        'Zoom 2.0×. Tap to go to 1.0×',
      );
      // The swipe has the two buttons next to the style name.
      final before = harness.styles.style.id;
      await tester.tap(_key('vf-style-next'));
      await a11ySettle(tester);
      expect(harness.styles.style.id, isNot(before));
      handle.dispose();
    });

    testWidgets('only the countdown, the status and the style are announced', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv(), hint: true);
      // Nothing speaks on its own while the camera idles: the meters move all
      // the time and must stay silent.
      expect([
        for (final (_, data) in _nodes(tester))
          if (data.flagsCollection.isLiveRegion) _spoken(data),
      ], isEmpty);

      await tester.tap(_key('vf-shutter'));
      await a11ySettle(tester);
      final live = [
        for (final (_, data) in _nodes(tester))
          if (data.flagsCollection.isLiveRegion) _spoken(data),
      ];
      // One label for the whole countdown, not one per second.
      expect(live, ['Photo in 3 seconds']);
      await tester.pump(const Duration(seconds: 1));
      expect(
        [
          for (final (_, data) in _nodes(tester))
            if (data.flagsCollection.isLiveRegion) _spoken(data),
        ],
        ['Photo in 3 seconds'],
      );
      handle.dispose();
    });

    testWidgets('the style bar fits 270 dp with the largest text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(
        tester,
        const A11yEnv(textScale: 2, size: Size(270, 568)),
      );
      expect(tester.takeException(), isNull);
      for (final key in ['vf-style-prev', 'vf-style-bar', 'vf-style-next']) {
        expect(
          tester.getSize(_key(key)).height,
          greaterThanOrEqualTo(48),
          reason: key,
        );
      }
      handle.dispose();
    });

    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets(
        'every style name is laid out in full at 270 dp and 2x text in '
        '${locale.languageCode}',
        (tester) async {
          final handle = tester.ensureSemantics();
          final harness = await pumpFullViewfinder(
            tester,
            A11yEnv(locale: locale, textScale: 2, size: const Size(270, 568)),
          );
          for (final style in kStyles) {
            await harness.styles.select(style);
            await a11ySettle(tester);
            final name = find.descendant(
              of: _key('vf-style-bar'),
              matching: find.text(style.name.toUpperCase()),
            );
            expect(name, findsOneWidget, reason: style.id);
            final paragraph = tester.renderObject<RenderParagraph>(name);
            // Not cut by an ellipsis or a second line...
            expect(paragraph.didExceedMaxLines, isFalse, reason: style.id);
            // ...and, scaled or not, inside the bar and the screen.
            final bar = tester.getRect(_key('vf-style-bar'));
            final shown = tester.getRect(name);
            expect(
              bar.inflate(1).contains(shown.topLeft) &&
                  bar.inflate(1).contains(shown.bottomRight),
              isTrue,
              reason: '${style.id} $shown is not inside $bar',
            );
            expect(shown.right, lessThanOrEqualTo(270), reason: style.id);
            // Nothing is hidden by shrinking it to nothing.
            expect(
              shown.height,
              greaterThanOrEqualTo(AppTheme.styleNameFontSize),
              reason: style.id,
            );
            expect(tester.takeException(), isNull, reason: style.id);
          }
          handle.dispose();
        },
      );
    }

    testWidgets('the figure of the self-timer and the zoom stay white over '
        'a white scene', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpFullViewfinder(tester, const A11yEnv());
      final timer = tester.widget<Text>(_key('vf-timer-value'));
      final scrim = Color.alphaBlend(AppTheme.scrim, Colors.white);
      double ratio(Color a, Color b) {
        final x = a.computeLuminance();
        final y = b.computeLuminance();
        return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
      }

      expect(ratio(timer.style!.color!, scrim), greaterThanOrEqualTo(4.5));
      // Zoomed: the border is accent, the figure keeps its contrast.
      await tester.tap(_key('vf-zoom'));
      await a11ySettle(tester);
      final zoom = tester.widget<Text>(
        find.descendant(of: _key('vf-zoom'), matching: find.byType(Text)),
      );
      expect(ratio(zoom.style!.color!, scrim), greaterThanOrEqualTo(4.5));
      handle.dispose();
    });

    testWidgets('the self-timer says the next step in both languages', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final (locale, label) in [
        (const Locale('en'), 'Self-timer: off. Tap to change to 3 seconds'),
        (
          const Locale('es'),
          'Temporizador: desactivado. Toca para cambiar a 3 segundos',
        ),
      ]) {
        await pumpFullViewfinder(
          tester,
          A11yEnv(locale: locale),
          timer: SelfTimer.off,
        );
        expect(_data(tester, _control('vf-timer')).label, label);
      }
      handle.dispose();
    });
  });

  group('result', () {
    testWidgets('the photo has a name and an action to compare', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpResult(tester, const A11yEnv());
      final photo = _node('Photo with the effect');
      expect(photo.getSemanticsData().flagsCollection.isImage, isTrue);
      // The hold of the photo has no equivalent for a reader: the comparison
      // is a custom action and a button.
      expect(
        photo.getSemanticsData().hasAction(SemanticsAction.customAction),
        isTrue,
      );
      expect(
        photo.getSemanticsData().hasAction(SemanticsAction.longPress),
        isFalse,
      );
      tester.semantics.customAction(
        find.semantics.byLabel('Photo with the effect'),
        const CustomSemanticsAction(
          label: 'Compare with the original (or hold the photo)',
        ),
      );
      await a11ySettle(tester);
      expect(
        find.semantics.byLabel('Original photo, without the effect'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the back button, the tools and the selection are named', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpResult(tester, const A11yEnv());
      // The icon button is named by its tooltip, as the platform does.
      expect(
        _spokenData(tester, 'Back').hasAction(SemanticsAction.tap),
        isTrue,
      );
      for (final label in ['Retake', 'Share', 'Save']) {
        final data = _node(label).getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue, reason: label);
        expect(data.hasAction(SemanticsAction.tap), isTrue, reason: label);
      }
      final selected = _node('Static style').getSemanticsData();
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);
      expect(
        _node('Tape style').getSemanticsData().flagsCollection.isSelected,
        Tristate.isFalse,
      );
      // The three groups of the screen are titles a reader can jump between.
      for (final title in ['Style', 'Format', 'Layout']) {
        final data = _node(title).getSemanticsData();
        expect(data.flagsCollection.isHeader, isTrue, reason: title);
      }
      handle.dispose();
    });
  });

  group('result without an original', () {
    testWidgets('holding the photo never says that the original is shown', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpResult(tester, const A11yEnv(), withOriginal: false);
      expect(_node('Photo with the effect').getSemanticsData(), isNotNull);
      final hold = await tester.startGesture(
        tester.getCenter(find.byType(RawImage).first),
      );
      await tester.pump(const Duration(seconds: 1));
      // The picture on the screen is still the one with the effect, and so is
      // what a reader is told.
      expect(
        find.semantics.byLabel('Original photo, without the effect').evaluate(),
        isEmpty,
      );
      expect(
        find.semantics.byLabel('Photo with the effect').evaluate(),
        hasLength(1),
      );
      await hold.up();
      await a11ySettle(tester);
      handle.dispose();
    });

    testWidgets('holding the photo with an original says it', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpResult(tester, const A11yEnv());
      final hold = await tester.startGesture(
        tester.getCenter(find.byType(RawImage).first),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.semantics.byLabel('Original photo, without the effect').evaluate(),
        hasLength(1),
      );
      await hold.up();
      await a11ySettle(tester);
      handle.dispose();
    });
  });

  group('keyboard focus', () {
    /// Tabs until [labelStart] has the focus; returns whether it did.
    Future<bool> tabTo(WidgetTester tester, String labelStart) async {
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = [
          for (final (_, data) in _nodes(tester))
            if (data.flagsCollection.isFocused == Tristate.isTrue)
              _spoken(data),
        ];
        if (focused.any((spoken) => spoken.startsWith(labelStart))) return true;
      }
      return false;
    }

    Tristate focusOf(WidgetTester tester, String labelStart) => [
      for (final (_, data) in _nodes(tester))
        if (_spoken(data).startsWith(labelStart)) data,
    ].first.flagsCollection.isFocused;

    testWidgets('the sliders of the import say which one has the focus', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpImport(tester, const A11yEnv());
      expect(await tabTo(tester, 'Noise,'), isTrue);
      expect(focusOf(tester, 'Noise,'), Tristate.isTrue);
      expect(focusOf(tester, 'Light,'), Tristate.isFalse);
      expect(await tabTo(tester, 'Light,'), isTrue);
      expect(focusOf(tester, 'Light,'), Tristate.isTrue);
      expect(focusOf(tester, 'Noise,'), Tristate.isFalse);
      handle.dispose();
    });

    testWidgets('the styles say which one has the focus', (tester) async {
      final handle = tester.ensureSemantics();
      await a11yScreens()
          .firstWhere((screen) => screen.name == 'styles')
          .pump(tester, const A11yEnv());
      expect(await tabTo(tester, 'Static.'), isTrue);
      expect(focusOf(tester, 'Static.'), Tristate.isTrue);
      expect(focusOf(tester, 'Tape.'), Tristate.isFalse);
      expect(await tabTo(tester, 'Tape.'), isTrue);
      expect(focusOf(tester, 'Tape.'), Tristate.isTrue);
      expect(focusOf(tester, 'Static.'), Tristate.isFalse);
      handle.dispose();
    });
  });

  group('no repeats', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets(
        'a slider and a style are walked as one stop each in ${locale.languageCode}',
        (tester) async {
          final handle = tester.ensureSemantics();
          await pumpImport(tester, const A11yEnv());
          var walk = _walk(tester);
          // The name and the percent that the row draws are not stops of their own.
          expect(
            walk.where((spoken) => spoken.toLowerCase() == 'light'),
            isEmpty,
          );
          expect(walk.where((spoken) => spoken == '42%'), isEmpty);
          expect(
            walk.where((spoken) => spoken.startsWith('Light,')),
            hasLength(1),
          );

          await a11yScreens()
              .firstWhere((screen) => screen.name == 'styles')
              .pump(tester, A11yEnv(locale: locale));
          walk = _walk(tester);
          final l10n = await AppLocalizations.delegate.load(locale);
          for (final stop in [
            'Static',
            l10n.stylesSelected,
            l10n.styleDescStatic,
          ]) {
            expect(
              walk.where((spoken) => spoken == stop),
              isEmpty,
              reason: stop,
            );
          }
          expect(
            walk.where((spoken) => spoken.startsWith('Static.')),
            hasLength(1),
          );
          handle.dispose();
        },
      );
    }
  });

  group('import', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('100 % is shown whole at 2x text in ${locale.languageCode}', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpImport(
          tester,
          A11yEnv(locale: locale, textScale: 2, size: A11yEnv.small),
          light: 1,
        );
        final l10n = await AppLocalizations.delegate.load(locale);
        final text = find.descendant(
          of: find.byKey(const ValueKey('import-light')),
          matching: find.text(l10n.importLevelValue(100)),
        );
        // The hidden copy that sizes the column and the shown value.
        expect(text, findsWidgets);
        final shown = text.last;
        final paragraph = tester.renderObject<RenderParagraph>(shown);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
          ),
        );
        final row = tester.getRect(find.byKey(const ValueKey('import-light')));
        expect(
          row.inflate(0.5).contains(tester.getRect(shown).bottomRight),
          isTrue,
        );
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }

    testWidgets('a slider moves five percent per step of a reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpImport(tester, const A11yEnv());
      final light = find.semantics.byLabel('Light');
      expect(
        _data(tester, find.byKey(const ValueKey('import-light'))).value,
        '42%',
      );
      tester.semantics.increase(light);
      await a11ySettle(tester);
      expect(light.evaluate().single.getSemanticsData().value, '47%');
      tester.semantics.decrease(light);
      await a11ySettle(tester);
      tester.semantics.decrease(light);
      await a11ySettle(tester);
      expect(light.evaluate().single.getSemanticsData().value, '37%');
      // Each control is one node: its name and its percent are not read again.
      expect(find.semantics.byLabel('LIGHT').evaluate(), isEmpty);
      handle.dispose();
    });
  });

  group('titles and names', () {
    testWidgets('settings has titles for its sections', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSettings(tester, const A11yEnv());
      expect(
        _node('Camera').getSemanticsData().flagsCollection.isHeader,
        isTrue,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await a11ySettle(tester);
      for (final title in ['Troubleshooting', 'About']) {
        final data = _node(title).getSemanticsData();
        expect(data.flagsCollection.isHeader, isTrue, reason: title);
      }
      handle.dispose();
    });

    testWidgets('onboarding titles the screen and offers the demo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpOnboarding(tester, const A11yEnv());
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      final headline = _node(l10n.onboardingHeadline).getSemanticsData();
      expect(headline.flagsCollection.isHeader, isTrue);
      final demo = _data(tester, _control('onboarding-demo'));
      expect(demo.label, 'Try a demo');
      expect(demo.flagsCollection.isButton, isTrue);
      expect(demo.hint, l10n.onboardingDemoHint);
      handle.dispose();
    });

    testWidgets('a style is one name and one description, selected or not', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final (locale, label) in [
        (const Locale('en'), 'Static. Digital bands and tearing'),
        (const Locale('es'), 'Static. Bandas y desgarros digitales'),
      ]) {
        await a11yScreens()
            .firstWhere((screen) => screen.name == 'styles')
            .pump(tester, A11yEnv(locale: locale));
        final first = find.semantics.byLabel(label);
        expect(first.evaluate(), hasLength(1), reason: locale.languageCode);
        final data = first.evaluate().single.getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isSelected, Tristate.isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
      }
      handle.dispose();
    });
  });
}
