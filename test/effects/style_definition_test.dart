import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/effects/style_definition.dart';

void main() {
  test('styles have unique ids, names and existing shader assets', () {
    expect(kRegisteredStyles.map((style) => style.id).toSet(), {
      'static',
      'tape',
      'prism',
      'phosphor',
      'ripple',
      'thermal',
      // Six future recipes are registered now as neutral placeholders.
      'datamosh',
      'chladni',
      'risograph',
      'bleed',
      'kaleido',
      'mosaic',
    });
    expect(
      kRegisteredStyles.map((style) => style.id).toSet().length,
      kRegisteredStyles.length,
    );
    for (final style in kRegisteredStyles) {
      expect(style.name.trim(), isNotEmpty);
      expect(style.shaderAsset, startsWith('shaders/'));
      expect(File(style.shaderAsset).existsSync(), isTrue);
    }
  });

  test('only implemented styles are selectable', () {
    final ids = kStyles.map((style) => style.id).toList();
    // The six styles of 1.1 stay, in this order; Mosaic, Chladni and Bleed ship
    // in 1.2.0.
    for (final id in [
      'static',
      'tape',
      'phosphor',
      'ripple',
      'thermal',
      'prism',
      'mosaic',
      'chladni',
      'bleed',
    ]) {
      expect(ids, contains(id));
      expect(
        kRegisteredStyles.singleWhere((style) => style.id == id).isPlaceholder,
        isFalse,
        reason: id,
      );
    }
    expect(
      ids.where(
        {'static', 'tape', 'phosphor', 'ripple', 'thermal', 'prism'}.contains,
      ),
      ['static', 'tape', 'phosphor', 'ripple', 'thermal', 'prism'],
    );
    // Kaleido keeps its recipe in the repo but stays hidden until it is ready.
    expect(ids, isNot(contains('kaleido')));
    expect(
      kRegisteredStyles
          .singleWhere((style) => style.id == 'kaleido')
          .isPlaceholder,
      isTrue,
    );
    // Whatever the number of unfinished recipes, none of them is selectable.
    expect(kStyles.any((style) => style.isPlaceholder), isFalse);
    expect(kStyles, kRegisteredStyles.where((style) => !style.isPlaceholder));
    for (final style in kRegisteredStyles.where((s) => s.isPlaceholder)) {
      expect(ids, isNot(contains(style.id)));
    }
  });
}
