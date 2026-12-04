import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_state.dart';
import 'package:sonoglitch/ambient/signature/signature_state.dart';
import 'package:sonoglitch/effects/effect_renderer.dart';
import 'package:sonoglitch/effects/style_definition.dart';

import 'effect_renderer_test.dart' show difference, pixels, testImage;
import 'new_styles_test.dart' show sig2bScene;

// Chladni (sand on a vibrating plate) and Bleed (ink running from edges).
// Both honour the same contract as the launch styles: noise is the disturbance
// intensity, light is tone and contrast, motion is trails; the spectrum, seed
// and contextual signature only modulate within the shared distortion budget.
const _ids = ['chladni', 'bleed'];

StyleDefinition _style(String id) =>
    kRegisteredStyles.singleWhere((style) => style.id == id);

double _luma(Uint8List data, int i) =>
    data[i] * 0.2126 + data[i + 1] * 0.7152 + data[i + 2] * 0.0722;

Future<Uint8List> _render(
  EffectRenderer renderer,
  ui.Image source,
  AmbientState state, {
  double time = 1.25,
}) async {
  final image = await renderer.renderToImage(
    source,
    ambient: state,
    time: time,
  );
  try {
    final raw = (await image.toByteData(
      format: ui.ImageByteFormat.rawExtendedRgba128,
    ))!;
    final floats = raw.buffer.asFloat32List(
      raw.offsetInBytes,
      raw.lengthInBytes ~/ Float32List.bytesPerElement,
    );
    var finite = true;
    var opaque = true;
    for (var i = 0; i < floats.length; i++) {
      finite = finite && floats[i].isFinite && floats[i] >= 0 && floats[i] <= 1;
      if (i % 4 == 3) opaque = opaque && floats[i] == 1;
    }
    expect(finite, isTrue, reason: 'finite, displayable output');
    expect(opaque, isTrue, reason: 'alpha is exactly one');
    return await pixels(image);
  } finally {
    image.dispose();
  }
}

// Largest single-channel difference, in RGB8 codes.
int _peak(Uint8List a, Uint8List b) {
  var peak = 0;
  for (var i = 0; i < a.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      peak = math.max(peak, (a[i + c] - b[i + c]).abs());
    }
  }
  return peak;
}

double _correlation(Uint8List a, Uint8List b) {
  var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0;
  final count = a.length ~/ 4;
  for (var i = 0; i < a.length; i += 4) {
    final x = _luma(a, i);
    final y = _luma(b, i);
    sa += x;
    sb += y;
    saa += x * x;
    sbb += y * y;
    sab += x * y;
  }
  final cov = sab / count - sa / count * sb / count;
  final va = saa / count - math.pow(sa / count, 2);
  final vb = sbb / count - math.pow(sb / count, 2);
  return cov / math.sqrt(va * vb);
}

// Every contextual lane at once, at its bound: warm, hue-shifted, chroma-capped,
// bright tilt, 12 degree axis and a full pulse.
final _extremes = SignatureState(
  warmth: 1,
  hue: -1,
  chromaAllowance: 0.65,
  tilt: 1,
  axisX: math.cos(math.pi / 15),
  axisY: math.sin(math.pi / 15),
  pulse: 1,
);

AmbientState _active(
  SignatureState signature, {
  double noise = 1,
  double light = 0.35,
  double motion = 0.5,
}) => AmbientState(
  noise: noise,
  light: light,
  motion: motion,
  motionDirX: 0.6,
  motionDirY: 0.8,
  bass: 0.6,
  mid: 0.6,
  treble: 0.6,
  seed: 0.29,
  signature: signature,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'chladni and bleed are selectable and have their own shader and copy',
    () {
      for (final id in _ids) {
        final style = _style(id);
        expect(style.isPlaceholder, isFalse, reason: id);
        expect(kStyles, contains(style));
        final source = File(style.shaderAsset).readAsStringSync();
        // GPU cost stays near the visible styles (Tape and Prism take up to
        // 28 taps): a handful of texture call sites, one small loop bound.
        expect(RegExp(r'imageAt\(').allMatches(source).length, lessThan(16));
        // Every loop must be one this scan can account for: a counted loop
        // from zero with a literal bound. Anything else is rejected.
        final keywords = RegExp(r'\bfor\s*\(').allMatches(source).length;
        final loops = [
          for (final match in RegExp(
            r'\bfor\s*\(\s*int\s+\w+\s*=\s*0\s*;\s*\w+\s*<\s*(\d+)\s*;'
            r'\s*(?:\+\+\w+|\w+\+\+|\w+\s*\+=\s*1)\s*\)',
          ).allMatches(source))
            int.parse(match[1]!),
        ];
        expect(loops.length, keywords, reason: 'an unaccounted loop');
        expect(loops.fold<int>(0, (a, b) => a + b), lessThanOrEqualTo(12));
        expect(RegExp(r'\bdo\s*\{').hasMatch(source), isFalse);
        // The scan must see the loops that exist: Bleed's spiral, none in Chladni.
        expect(loops, id == 'bleed' ? [12] : isEmpty);
        expect(RegExp(r'\bwhile\s*\(').hasMatch(source), isFalse);
        expect(source, contains('signatureMicroFingerprint'));
        expect(source, contains('signatureLimitOffset'));
      }
      for (final arb in ['lib/l10n/app_en.arb', 'lib/l10n/app_es.arb']) {
        final text = File(arb).readAsStringSync();
        for (final id in _ids) {
          final key = 'styleDesc${id[0].toUpperCase()}${id.substring(1)}';
          expect(text, contains('"$key"'), reason: '$arb $key');
        }
      }
    },
  );

  for (final id in _ids) {
    group(id, () {
      late EffectRenderer renderer;
      late ui.Image source;
      late Uint8List clean;
      setUp(() async {
        renderer = await EffectRenderer.load(_style(id));
        source = await testImage(width: 192, height: 144);
        clean = await pixels(source);
      });
      tearDown(() {
        renderer.dispose();
        source.dispose();
      });

      test(
        'neutral controls keep the photo whatever the signals say',
        () async {
          const fingerprint = SignatureState(x: 0.3, y: 0.6, z: 0.9, w: 0.2);
          for (final time in [0.0, 3.0, 1000000.0]) {
            final signals = AmbientState(
              bass: 1,
              mid: 1,
              treble: 1,
              seed: 1,
              signature: _extremes,
            );
            final rendered = await _render(
              renderer,
              source,
              signals,
              time: time,
            );
            expect(difference(clean, rendered), lessThanOrEqualTo(0.1));
            // The per-capture micro-fingerprint is one 8-bit code at most.
            final stamped = await _render(
              renderer,
              source,
              AmbientState(signature: fingerprint),
              time: time,
            );
            final plain = await _render(renderer, source, const AmbientState());
            expect(_peak(plain, stamped), lessThanOrEqualTo(1));
          }
        },
      );

      test(
        'bands and seed shape the effect only together with noise',
        () async {
          final none = await _render(
            renderer,
            source,
            const AmbientState(noise: 0.6, seed: 0.37),
          );
          final bands = <Uint8List>[];
          for (final state in const [
            AmbientState(noise: 0.6, bass: 1, seed: 0.37),
            AmbientState(noise: 0.6, mid: 1, seed: 0.37),
            AmbientState(noise: 0.6, treble: 1, seed: 0.37),
          ]) {
            bands.add(await _render(renderer, source, state));
            expect(difference(none, bands.last), greaterThan(0.5));
          }
          for (var i = 0; i < bands.length; i++) {
            for (var j = i + 1; j < bands.length; j++) {
              expect(difference(bands[i], bands[j]), greaterThan(0.5));
            }
          }
          const calm = AmbientState(bass: 1, mid: 1, treble: 1, seed: 0.37);
          expect(
            difference(clean, await _render(renderer, source, calm)),
            lessThanOrEqualTo(0.1),
          );
        },
      );

      test('seed gives a repeatable and distinct photo', () async {
        const base = AmbientState(noise: 0.8, bass: 0.5, mid: 0.5, treble: 0.5);
        final first = await _render(renderer, source, base.withSeed(0.17));
        final other = await _render(renderer, source, base.withSeed(0.81));
        expect(difference(first, other), greaterThan(0.5));
        expect(
          await _render(renderer, source, base.withSeed(0.17)),
          orderedEquals(first),
        );
        final zero = await _render(renderer, source, base.withSeed(0));
        final one = await _render(renderer, source, base.withSeed(1));
        expect(difference(zero, one), greaterThan(0.5));
      });

      test(
        'each contextual signal is measurable, bounded and repeatable',
        () async {
          final signals = <String, SignatureState>{
            'warmth': const SignatureState(warmth: 1),
            'hue': const SignatureState(hue: 1),
            'chroma': const SignatureState(chromaAllowance: 0.65),
            'tilt': const SignatureState(tilt: 1),
            'axis': SignatureState(
              axisX: math.cos(math.pi / 15),
              axisY: math.sin(math.pi / 15),
            ),
            'pulse': const SignatureState(pulse: 1),
          };
          final reference = await _render(
            renderer,
            source,
            _active(SignatureState.neutral),
          );
          for (final entry in signals.entries) {
            final state = _active(entry.value);
            final changed = await _render(renderer, source, state);
            expect(
              difference(reference, changed),
              greaterThan(0.01),
              reason: '${entry.key} must be measurable',
            );
            expect(
              await _render(renderer, source, state),
              orderedEquals(changed),
              reason: '${entry.key} must be deterministic',
            );
            if (const {'warmth', 'hue', 'chroma'}.contains(entry.key)) {
              // Warmth and hue are at most a 4% gain on the effect layer; the
              // chroma allowance only scales the saturation the effect adds.
              expect(
                _peak(reference, changed),
                lessThanOrEqualTo(entry.key == 'chroma' ? 24 : 12),
                reason: '${entry.key} stays inside its colour cap',
              );
            }
          }
        },
      );

      test('the signature never replaces the controls', () async {
        // At noise zero even the extremes of every lane leave the photo
        // alone, while light still grades it.
        final graded = await _render(
          renderer,
          source,
          const AmbientState(light: 0.9),
        );
        final withSignals = await _render(
          renderer,
          source,
          AmbientState(
            light: 0.9,
            bass: 1,
            mid: 1,
            treble: 1,
            seed: 0.4,
            signature: _extremes,
          ),
        );
        expect(withSignals, orderedEquals(graded));
        expect(difference(clean, graded), greaterThan(2));
      });

      test('combined extremes stay recognisable inside the budget', () async {
        final scene = await sig2bScene();
        addTearDown(scene.dispose);
        final original = await pixels(scene);
        for (final (light, motion) in [
          (0.0, 1.0),
          (1.0, 1.0),
          (0.0, 0.0),
          (1.0, 0.0),
        ]) {
          for (final time in [0.0, 1.25, 1000000.0]) {
            final output = await _render(
              renderer,
              scene,
              AmbientState(
                noise: 1,
                light: light,
                motion: motion,
                motionDirX: -0.6,
                motionDirY: 0.8,
                bass: 1,
                mid: 1,
                treble: 1,
                seed: 1,
                signature: _extremes,
              ),
              time: time,
            );
            // The photo is never replaced: at least 45% of it survives in
            // every channel, and light grading stays inside the same cap.
            expect(_peak(original, output), lessThanOrEqualTo(142));
            expect(_correlation(original, output), greaterThan(0.70));
            var dark = 0;
            var lumaSum = 0.0;
            for (var i = 0; i < output.length; i += 4) {
              // Without a trail, brightening is held to 18% of the untouched
              // photo, pixel by pixel (+1 code of rounding).
              if (motion == 0) {
                expect(
                  _luma(output, i),
                  lessThanOrEqualTo(_luma(original, i) * 1.18 + 1),
                );
              }
              // At least 45% of every channel survives, midtones included
              // (+2 codes for the fingerprint and rounding).
              for (var c = 0; c < 3; c++) {
                expect(
                  output[i + c],
                  greaterThanOrEqualTo(original[i + c] * 0.45 - 2),
                );
                expect(
                  output[i + c],
                  lessThanOrEqualTo(original[i + c] * 0.45 + 0.55 * 255 + 2),
                );
              }
              lumaSum += _luma(output, i) - _luma(original, i);
              if (_luma(original, i) > 64 && _luma(output, i) < 16) dark++;
            }
            expect(dark / (output.length / 4), lessThan(0.03));
            // No flash: the mean brightness never rises by more than 4%.
            expect(lumaSum / (output.length / 4), lessThan(10));
          }
        }
      });

      test(
        'sampling footprint is within five percent of the short side',
        () async {
          // A step edge against identically processed constant fields: any
          // difference beyond the bound comes from an illegal tap.
          for (final (w, h) in [(128, 96), (96, 128)]) {
            for (final vertical in [false, true]) {
              Future<ui.Image> fixture(int kind) async {
                final recorder = ui.PictureRecorder();
                final canvas = ui.Canvas(recorder);
                canvas.drawPaint(
                  ui.Paint()..color = const ui.Color(0xff303030),
                );
                if (kind != 0) {
                  canvas.drawRect(
                    kind == 2
                        ? ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble())
                        : (vertical
                              ? ui.Rect.fromLTWH(0, h / 2, w.toDouble(), h / 2)
                              : ui.Rect.fromLTWH(
                                  w / 2,
                                  0,
                                  w / 2,
                                  h.toDouble(),
                                )),
                    ui.Paint()..color = const ui.Color(0xffd0d0d0),
                  );
                }
                final picture = recorder.endRecording();
                try {
                  return await picture.toImage(w, h);
                } finally {
                  picture.dispose();
                }
              }

              final images = [
                await fixture(0),
                await fixture(1),
                await fixture(2),
              ];
              try {
                for (final time in [0.0, 17.3, 1000000.0]) {
                  for (final motion in [0.0, 1.0]) {
                    final state = AmbientState(
                      noise: 1,
                      motion: motion,
                      motionDirX: 0.6,
                      motionDirY: 0.8,
                      bass: 1,
                      mid: 1,
                      treble: 1,
                      seed: 0.37,
                      signature: _extremes,
                    );
                    final out = [
                      for (final image in images)
                        await _render(renderer, image, state, time: time),
                    ];
                    final shortSide = math.min(w, h);
                    var worst = 0;
                    for (var y = 0; y < h; y++) {
                      for (var x = 0; x < w; x++) {
                        final distance = vertical
                            ? y + 0.5 - h / 2
                            : x + 0.5 - w / 2;
                        if (distance.abs() <= shortSide * 0.05 + 1) continue;
                        final i = (y * w + x) * 4;
                        final reference = distance < 0 ? out[0] : out[2];
                        for (var c = 0; c < 3; c++) {
                          worst = math.max(
                            worst,
                            (out[1][i + c] - reference[i + c]).abs(),
                          );
                        }
                      }
                    }
                    expect(worst, lessThanOrEqualTo(1), reason: '${w}x$h');
                  }
                }
              } finally {
                for (final image in images) {
                  image.dispose();
                }
              }
            }
          }
        },
      );

      test('noise steps each grow by at least thirty percent', () async {
        final changes = <double>[];
        for (final noise in [0.25, 0.5, 1.0]) {
          changes.add(
            difference(
              clean,
              await _render(
                renderer,
                source,
                AmbientState(noise: noise, seed: 0.37),
              ),
            ),
          );
        }
        expect(changes[0], greaterThan(0.15));
        expect(changes[1], greaterThan(changes[0] * 1.3));
        expect(changes[2], greaterThan(changes[1] * 1.3));
      });

      test('light changes colour balance and brightness variance', () async {
        final dark = await _render(
          renderer,
          source,
          const AmbientState(light: 0.1),
        );
        final bright = await _render(
          renderer,
          source,
          const AmbientState(light: 0.9),
        );
        double balance(Uint8List d) {
          var sum = 0.0;
          for (var i = 0; i < d.length; i += 4) {
            sum += d[i] - d[i + 2];
          }
          return sum / (d.length / 4);
        }

        double variance(Uint8List d) {
          var sum = 0.0, square = 0.0;
          for (var i = 0; i < d.length; i += 4) {
            final y = _luma(d, i);
            sum += y;
            square += y * y;
          }
          final count = d.length / 4;
          return square / count - math.pow(sum / count, 2);
        }

        expect(difference(dark, bright), greaterThan(2));
        expect((balance(bright) - balance(dark)).abs(), greaterThan(3));
        expect(
          (variance(bright) - variance(dark)).abs() /
              math.max(variance(dark), variance(bright)),
          greaterThan(0.01),
        );
      });

      test('motion transports a ramp along both signed axes', () async {
        for (final (w, h) in [(160, 96), (96, 160)]) {
          for (final vertical in [false, true]) {
            final recorder = ui.PictureRecorder();
            final canvas = ui.Canvas(recorder);
            for (var y = 0; y < h; y++) {
              for (var x = 0; x < w; x++) {
                final v = (32 + 190 * (vertical ? y / (h - 1) : x / (w - 1)))
                    .round();
                canvas.drawRect(
                  ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
                  ui.Paint()..color = ui.Color.fromARGB(255, v, v, v),
                );
              }
            }
            final picture = recorder.endRecording();
            final ramp = await picture.toImage(w, h);
            picture.dispose();
            try {
              double interior(Uint8List d) {
                var sum = 0.0;
                var count = 0;
                for (var y = h ~/ 5; y < h * 4 ~/ 5; y++) {
                  for (var x = w ~/ 5; x < w * 4 ~/ 5; x++) {
                    sum += _luma(d, (y * w + x) * 4);
                    count++;
                  }
                }
                return sum / count;
              }

              final base = interior(await pixels(ramp));
              final means = <double>[];
              for (final sign in [-1.0, 1.0]) {
                means.add(
                  interior(
                    await _render(
                      renderer,
                      ramp,
                      AmbientState(
                        motion: 1,
                        motionDirX: vertical ? 0 : sign,
                        motionDirY: vertical ? sign : 0,
                      ),
                    ),
                  ),
                );
              }
              // Sensor axes are X right, Y up; texture V increases downwards.
              final darker = means[vertical ? 0 : 1];
              final brighter = means[vertical ? 1 : 0];
              expect(darker, lessThan(base - 0.4), reason: '${w}x$h');
              expect(brighter, greaterThan(base + 0.4), reason: '${w}x$h');
            } finally {
              ramp.dispose();
            }
          }
        }
      });

      test('noise does not flatten a textured photo into new blocks', () async {
        for (final seed in [0.0, 0.37, 0.81]) {
          final loud = await _render(
            renderer,
            source,
            AmbientState(noise: 1, seed: seed, bass: 0.5, mid: 0.5, treble: 1),
          );
          var newFlat = 0;
          for (var y = 0; y < source.height - 1; y++) {
            for (var x = 0; x < source.width - 1; x++) {
              final i = (y * source.width + x) * 4;
              final offsets = [
                i,
                i + 4,
                i + source.width * 4,
                i + source.width * 4 + 4,
              ];
              var before = 0;
              var after = 0;
              for (var c = 0; c < 3; c++) {
                final a = offsets.map((j) => clean[j + c]);
                final b = offsets.map((j) => loud[j + c]);
                before = math.max(
                  before,
                  a.reduce(math.max) - a.reduce(math.min),
                );
                after = math.max(
                  after,
                  b.reduce(math.max) - b.reduce(math.min),
                );
              }
              if (before > 24 && after <= 1) newFlat++;
            }
          }
          expect(newFlat, 0, reason: 'seed $seed');
        }
      });

      test('noise zero to a hair above it does not pop', () async {
        // A hard edge with every band up: nothing may switch on at once.
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawPaint(ui.Paint()..color = const ui.Color(0xff203040));
        canvas.drawRect(
          const ui.Rect.fromLTWH(32, 0, 64, 96),
          ui.Paint()..color = const ui.Color(0xffe0d0c0),
        );
        final picture = recorder.endRecording();
        final edge = await picture.toImage(128, 96);
        picture.dispose();
        try {
          AmbientState at(double noise, double light) => AmbientState(
            noise: noise,
            light: light,
            bass: 1,
            mid: 1,
            treble: 1,
            seed: 0.37,
          );
          final zero = await _render(renderer, edge, at(0, 0.5));
          final hair = await _render(renderer, edge, at(0.00001, 0.5));
          expect(_peak(zero, hair), lessThanOrEqualTo(2));
          final left = await _render(renderer, edge, at(0.5, 0.5 - 0.00001));
          final right = await _render(renderer, edge, at(0.5, 0.5 + 0.00001));
          expect(difference(left, right), lessThan(0.25));
        } finally {
          edge.dispose();
        }
      });

      test('a bassy tilt reaches further, a hissy one is finer', () async {
        AmbientState tilted(double tilt) => AmbientState(
          noise: 0.8,
          bass: 0.5,
          mid: 0.5,
          treble: 0.5,
          seed: 0.37,
          signature: SignatureState(tilt: tilt),
        );
        final scene = await sig2bScene();
        addTearDown(scene.dispose);
        final original = await pixels(scene);
        final bassy = await _render(renderer, scene, tilted(-1));
        final hissy = await _render(renderer, scene, tilted(1));
        // Both styles spend 15% more of their reach on the bass side.
        expect(
          difference(original, bassy),
          greaterThan(difference(original, hissy)),
        );
      });

      test(
        'a trail and noise together never lift a pixel past the trail',
        () async {
          // Reference: the trail alone, with the same effective drag (the trail
          // eases by 55% at full noise) and a hair of noise. Noise may add at
          // most 18% on top of the dragged photo or the untouched one, never on
          // top of a bright neighbour. Rounding of RGB8 is allowed separately.
          final scene = await sig2bScene();
          addTearDown(scene.dispose);
          final original = await pixels(scene);
          for (final motion in [0.4, 0.8, 1.0]) {
            AmbientState state(double noise, double drag) => AmbientState(
              noise: noise,
              motion: drag,
              motionDirX: 0.6,
              motionDirY: 0.8,
              bass: 0.5,
              mid: 0.5,
              treble: 0.5,
              seed: 0.37,
            );
            final trailOnly = await _render(
              renderer,
              scene,
              state(0.000001, motion * 0.45),
            );
            final noisy = await _render(renderer, scene, state(1, motion));
            for (var i = 0; i < noisy.length; i += 4) {
              final ceiling = math.max(_luma(original, i), _luma(trailOnly, i));
              expect(
                _luma(noisy, i),
                lessThanOrEqualTo(ceiling * 1.18 + 1),
                reason: 'motion $motion',
              );
            }
          }
        },
      );

      test(
        'brightness and retention hold together on a saturated edge',
        () async {
          // Saturated blue beside white: pulling the blue towards white must be
          // held under the ceiling AND above 45% of every channel, together.
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);
          canvas.drawPaint(ui.Paint()..color = const ui.Color(0xffffffff));
          canvas.drawRect(
            const ui.Rect.fromLTWH(0, 0, 64, 96),
            ui.Paint()..color = const ui.Color(0xff1428ff),
          );
          final picture = recorder.endRecording();
          final edge = await picture.toImage(128, 96);
          picture.dispose();
          try {
            final original = await pixels(edge);
            for (final noise in [0.4, 0.7, 1.0]) {
              for (final time in [0.0, 1.25, 17.3]) {
                final out = await _render(
                  renderer,
                  edge,
                  AmbientState(
                    noise: noise,
                    bass: 0.5,
                    mid: 0.5,
                    treble: 1,
                    seed: 0.37,
                  ),
                  time: time,
                );
                for (var i = 0; i < out.length; i += 4) {
                  expect(
                    _luma(out, i),
                    lessThanOrEqualTo(_luma(original, i) * 1.18 + 1),
                    reason: 'luma at pixel ${i ~/ 4}, noise $noise',
                  );
                  for (var c = 0; c < 3; c++) {
                    expect(
                      out[i + c],
                      greaterThanOrEqualTo(original[i + c] * 0.45 - 1),
                      reason: 'channel $c at pixel ${i ~/ 4}, noise $noise',
                    );
                  }
                }
              }
            }
          } finally {
            edge.dispose();
          }
        },
      );

      test('motion crossing zero does not pop, even with no direction', () async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawPaint(ui.Paint()..color = const ui.Color(0xff182030));
        canvas.drawRect(
          const ui.Rect.fromLTWH(48, 0, 40, 96),
          ui.Paint()..color = const ui.Color(0xfff0e8d8),
        );
        final picture = recorder.endRecording();
        final edge = await picture.toImage(128, 96);
        picture.dispose();
        try {
          for (final (dx, dy) in [(0.0, 0.0), (0.6, 0.8)]) {
            AmbientState at(double motion) => AmbientState(
              noise: 0.6,
              motion: motion,
              motionDirX: dx,
              motionDirY: dy,
              bass: 0.6,
              mid: 0.4,
              treble: 0.5,
              seed: 0.37,
            );
            final still = await _render(renderer, edge, at(0));
            final hair = await _render(renderer, edge, at(0.00001));
            // A hair of motion changes nothing: the same pixels, a stray grain
            // at most (a hard grain threshold may flip under a 1e-7 shift).
            var moved = 0;
            for (var i = 0; i < still.length; i += 4) {
              for (var c = 0; c < 3; c++) {
                if ((still[i + c] - hair[i + c]).abs() > 2) {
                  moved++;
                  break;
                }
              }
            }
            expect(moved, lessThanOrEqualTo(3), reason: '$dx,$dy');
            expect(difference(still, hair), lessThan(0.02), reason: '$dx,$dy');
          }
        } finally {
          edge.dispose();
        }
      });

      test('bleed reach still answers to bass at full noise', () async {
        if (id != 'bleed') return;
        final scene = await sig2bScene();
        addTearDown(scene.dispose);
        AmbientState bass(double value) =>
            AmbientState(noise: 1, bass: value, seed: 0.37);
        final low = await _render(renderer, scene, bass(0));
        final high = await _render(renderer, scene, bass(1));
        expect(difference(low, high), greaterThan(0.3));
      });

      test('every live uniform is continuous', () async {
        const base = AmbientState(
          noise: 0.5,
          light: 0.4,
          motion: 0.5,
          motionDirX: 0.6,
          motionDirY: 0.8,
          bass: 0.4,
          mid: 0.6,
          treble: 0.5,
          seed: 0.37,
        );
        final reference = await _render(renderer, source, base);
        const e = 0.00001;
        // The seed is a per-capture constant, hashed into phases: it is not
        // part of the live continuity contract.
        for (var field = 0; field < 8; field++) {
          final state = AmbientState(
            noise: base.noise + (field == 0 ? e : 0),
            light: base.light + (field == 1 ? e : 0),
            motion: base.motion + (field == 2 ? e : 0),
            motionDirX: base.motionDirX + (field == 3 ? e : 0),
            motionDirY: base.motionDirY + (field == 4 ? e : 0),
            bass: base.bass + (field == 5 ? e : 0),
            mid: base.mid + (field == 6 ? e : 0),
            treble: base.treble + (field == 7 ? e : 0),
            seed: base.seed,
          );
          expect(
            difference(reference, await _render(renderer, source, state)),
            lessThan(0.25),
            reason: 'field $field',
          );
        }
        expect(
          difference(
            reference,
            await _render(renderer, source, base, time: 1.25 + e),
          ),
          lessThan(0.25),
        );
        // Mode and wetness boundaries of the patterns glide, they do not pop.
        for (final band in [0.1, 0.3, 0.5, 0.7, 0.9]) {
          for (final lane in [0, 1]) {
            AmbientState at(double v) => AmbientState(
              noise: 0.7,
              bass: lane == 0 ? v : 0.3,
              mid: lane == 1 ? v : 0.3,
              seed: 0.37,
            );
            expect(
              difference(
                await _render(renderer, source, at(band - e)),
                await _render(renderer, source, at(band + e)),
              ),
              lessThan(0.25),
              reason: 'band lane $lane at $band',
            );
          }
        }
      });
    });
  }

  test(
    'chladni and bleed differ from each other and from every visible style',
    () async {
      final source = await testImage(width: 128, height: 96);
      addTearDown(source.dispose);
      const state = AmbientState(noise: 0.8, light: 0.3, motion: 0.5);
      final results = <String, Uint8List>{};
      for (final style in kStyles) {
        final renderer = await EffectRenderer.load(style);
        try {
          results[style.id] = await _render(renderer, source, state);
        } finally {
          renderer.dispose();
        }
      }
      for (final id in _ids) {
        for (final other in results.keys.where((other) => other != id)) {
          expect(
            difference(results[id]!, results[other]!),
            greaterThan(5),
            reason: '$id and $other need separate identities',
          );
        }
      }
    },
  );
}
