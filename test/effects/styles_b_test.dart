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

// Kaleido and Mosaic: visibility, signature lanes, distortion budget and
// aspect correctness. The generic response matrix for both lives in
// styles_set2_test.dart, noise_visibility_test.dart and
// ambient_response_test.dart.
const _ids = ['kaleido', 'mosaic'];
const _micro = SignatureState(x: 0.125, y: 0.25, z: 0.5, w: 0.75);

final _axisCos = math.cos(math.pi / 15);
final _axisSin = math.sin(math.pi / 15);

const _lively = AmbientState(
  noise: 0.6,
  light: 0.6,
  motion: 0.35,
  bass: 0.7,
  mid: 0.55,
  treble: 0.35,
  seed: 0.37,
  motionDirX: 0.6,
  motionDirY: 0.8,
);
// Mild enough that no lane saturates the effect.
const _gentle = AmbientState(
  noise: 0.35,
  light: 0.6,
  motion: 0.2,
  bass: 0.2,
  mid: 0.2,
  treble: 0.2,
  seed: 0.37,
  motionDirX: 0.6,
  motionDirY: 0.8,
);
const _intense = AmbientState(
  noise: 0.9,
  light: 0.4,
  motion: 0.65,
  bass: 0.9,
  mid: 0.75,
  treble: 0.6,
  seed: 0.37,
  motionDirX: 0.6,
  motionDirY: 0.8,
);
const _maximum = AmbientState(
  noise: 1,
  light: 0,
  motion: 1,
  bass: 1,
  mid: 1,
  treble: 1,
  seed: 0.37,
  motionDirX: 0.6,
  motionDirY: 0.8,
);

const _maximumStill = AmbientState(
  noise: 1,
  light: 0,
  bass: 1,
  mid: 1,
  treble: 1,
  seed: 0.37,
);

// Every state the budget is measured in: noise, motion and the bands together,
// and the mid values where two wedge counts crossfade.
const _midQuarter = AmbientState(
  noise: 1,
  light: 0.5,
  motion: 0.5,
  bass: 0.5,
  mid: 0.25,
  treble: 0.5,
  seed: 0.37,
  motionDirX: -0.8,
  motionDirY: 0.6,
);
const _midThreeQuarter = AmbientState(
  noise: 0.8,
  light: 0.9,
  motion: 0,
  bass: 1,
  mid: 0.75,
  treble: 1,
  seed: 0.62,
);
const _budgetStates = [
  _lively,
  _intense,
  _maximum,
  _maximumStill,
  _midQuarter,
  _midThreeQuarter,
];

/// The brightest a pixel may be in [state]: 118% of the photo as dragged by
/// the shader's own trail. Each tap (1.5% and 3.1% of the short side behind
/// the shake) is interpolated like the GPU does, the taps are combined with
/// the real 0.28/0.52 and 0.24/0.52 weights, and the result is blended at
/// 0.55 * 0.68 of the motion. Two codes cover the fingerprint and rounding.
List<double> _liftBound(Uint8List data, ui.Image image, AmbientState state) {
  final width = image.width;
  final height = image.height;
  final short = math.min(width, height).toDouble();
  var dx = state.motionDirX;
  var dy = state.motionDirY;
  final largest = math.max(dx.abs(), dy.abs());
  if (largest == 0) {
    dx = 0;
    dy = 0;
  } else {
    final sx = dx / largest;
    final sy = dy / largest;
    final length = math.sqrt(sx * sx + sy * sy);
    dx = sx / length;
    dy = sy / length;
  }
  final motion = state.motion;
  double lumaAt(int x, int y) =>
      _luma(data, (y.clamp(0, height - 1) * width + x.clamp(0, width - 1)) * 4);
  // Bilinear luma at a position in pixels, texel centres at +0.5.
  double sample(double px, double py) {
    final fx = px - 0.5;
    final fy = py - 0.5;
    final x0 = fx.floor();
    final y0 = fy.floor();
    final tx = fx - x0;
    final ty = fy - y0;
    final top = lumaAt(x0, y0) * (1 - tx) + lumaAt(x0 + 1, y0) * tx;
    final bottom = lumaAt(x0, y0 + 1) * (1 - tx) + lumaAt(x0 + 1, y0 + 1) * tx;
    return top * (1 - ty) + bottom * ty;
  }

  final bound = List<double>.filled(width * height, 0);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final own = lumaAt(x, y);
      var reference = own;
      if (motion > 0) {
        // The shader samples at uv - (dirX, -dirY) * distance * motion.
        double tap(double distance) => sample(
          x + 0.5 - dx * distance * motion * short,
          y + 0.5 + dy * distance * motion * short,
        );
        final trail = (tap(0.015) * 0.28 + tap(0.031) * 0.24) / 0.52;
        reference = math.max(own, own + 0.374 * motion * (trail - own));
      }
      bound[y * width + x] = reference * 1.18 + 2;
    }
  }
  return bound;
}

AmbientState _withSignature(AmbientState state, SignatureState signature) =>
    AmbientState(
      noise: state.noise,
      light: state.light,
      motion: state.motion,
      motionDirX: state.motionDirX,
      motionDirY: state.motionDirY,
      bass: state.bass,
      mid: state.mid,
      treble: state.treble,
      seed: state.seed,
      signature: signature,
    );

double _luma(Uint8List d, int i) =>
    d[i] * 0.2126 + d[i + 1] * 0.7152 + d[i + 2] * 0.0722;

int _peak(Uint8List a, Uint8List b) {
  var peak = 0;
  for (var i = 0; i < a.length; i++) {
    if (i % 4 != 3) peak = math.max(peak, (a[i] - b[i]).abs());
  }
  return peak;
}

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
    expect(floats.every((v) => v.isFinite && v >= 0 && v <= 1), isTrue);
    expect([
      for (var i = 3; i < floats.length; i += 4) floats[i],
    ], everyElement(1));
    return await pixels(image);
  } finally {
    image.dispose();
  }
}

// A spatially coherent portrait/landscape-agnostic scene: sky, sun, hills,
// a house, a door and windows. Smooth regions and sharp edges.
Future<ui.Image> _scene({int width = 256, int height = 192}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.scale(width / 256, height / 192);
  canvas.drawPaint(
    ui.Paint()
      ..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(0, 192), [
        const ui.Color(0xff365778),
        const ui.Color(0xffdcc69c),
      ]),
  );
  canvas.drawCircle(
    const ui.Offset(208, 35),
    22,
    ui.Paint()..color = const ui.Color(0xffedcd76),
  );
  canvas.drawPath(
    ui.Path()
      ..moveTo(0, 122)
      ..lineTo(70, 63)
      ..lineTo(149, 119)
      ..lineTo(215, 82)
      ..lineTo(256, 127)
      ..lineTo(256, 192)
      ..lineTo(0, 192)
      ..close(),
    ui.Paint()..color = const ui.Color(0xff345849),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(83, 112, 91, 68),
    ui.Paint()..color = const ui.Color(0xffcc956e),
  );
  canvas.drawPath(
    ui.Path()
      ..moveTo(74, 115)
      ..lineTo(129, 77)
      ..lineTo(184, 115)
      ..close(),
    ui.Paint()..color = const ui.Color(0xff6e3833),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(119, 141, 20, 39),
    ui.Paint()..color = const ui.Color(0xff303b49),
  );
  for (final x in [92.0, 148.0]) {
    canvas.drawRect(
      ui.Rect.fromLTWH(x, 129, 13, 15),
      ui.Paint()..color = const ui.Color(0xffb3d1dd),
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

// Hard black and white edges: the worst case for any mirror or tile.
Future<ui.Image> _checker() async {
  const side = 128;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final value = (x ~/ 4 + y ~/ 4).isEven ? 0 : 255;
      canvas.drawRect(
        ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
        ui.Paint()..color = ui.Color.fromARGB(255, value, value, value),
      );
    }
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(side, side);
  } finally {
    picture.dispose();
  }
}

Future<ui.Image> _crop(ui.Image source, ui.Rect area) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawImage(source, -area.topLeft, ui.Paint());
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(area.width.round(), area.height.round());
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Mosaic is a visible style and Kaleido stays hidden', () {
    final mosaic = kRegisteredStyles.singleWhere((s) => s.id == 'mosaic');
    expect(mosaic.isPlaceholder, isFalse);
    expect(mosaic.name.trim(), isNotEmpty);
    expect(kStyles.map((s) => s.id), contains('mosaic'));
    // Kaleido's finished recipe waits in the repo for a later release.
    final kaleido = kRegisteredStyles.singleWhere((s) => s.id == 'kaleido');
    expect(kaleido.isPlaceholder, isTrue);
    expect(kStyles.map((s) => s.id), isNot(contains('kaleido')));
    // No placeholder is ever selectable, whatever their number.
    for (final style in kRegisteredStyles.where((s) => s.isPlaceholder)) {
      expect(kStyles.map((s) => s.id), isNot(contains(style.id)));
    }
  });

  for (final id in _ids) {
    group(id, () {
      late EffectRenderer renderer;
      late ui.Image scene;
      late Uint8List clean;

      setUp(() async {
        renderer = await EffectRenderer.load(
          kRegisteredStyles.singleWhere((s) => s.id == id),
        );
        scene = await _scene();
        clean = await pixels(scene);
      });
      tearDown(() {
        renderer.dispose();
        scene.dispose();
      });

      test(
        'neutral controls return the photo, fingerprint at most 1 code',
        () async {
          for (final seed in [0.0, 0.37, 1.0]) {
            final plain = await _render(
              renderer,
              scene,
              AmbientState(seed: seed),
              time: seed * 1000,
            );
            expect(difference(clean, plain), lessThanOrEqualTo(0.1));
            expect(_peak(clean, plain), 0, reason: 'exact at neutral');
            final signed = await _render(
              renderer,
              scene,
              AmbientState(seed: seed, signature: _micro),
              time: seed * 1000,
            );
            expect(_peak(plain, signed), lessThanOrEqualTo(1));
          }
          // Colour-only signature lanes have nothing to modulate at neutral.
          final colour = await _render(
            renderer,
            scene,
            const AmbientState(
              signature: SignatureState(
                warmth: 1,
                hue: -1,
                chromaAllowance: 0.65,
                tilt: 1,
                axisX: 0.97,
                axisY: 0.24,
                pulse: 1,
              ),
            ),
          );
          expect(_peak(clean, colour), lessThanOrEqualTo(1));
        },
      );

      test(
        'the micro-fingerprint stays within one code under full controls',
        () async {
          for (final state in [_lively, _maximum]) {
            final plain = await _render(renderer, scene, state);
            final signed = await _render(
              renderer,
              scene,
              _withSignature(state, _micro),
            );
            expect(_peak(plain, signed), lessThanOrEqualTo(1));
          }
        },
      );

      if (id == 'mosaic') {
        test(
          'visible on a real-looking scene at lively, intense and maximum',
          () async {
            final maes = <double>[];
            for (final state in [_lively, _intense, _maximum]) {
              final output = await _render(renderer, scene, state);
              maes.add(difference(clean, output));
            }
            // ignore: avoid_print
            print('$id: scene MAE lively/intense/max = $maes');
            expect(maes.first, greaterThanOrEqualTo(3.0));
            expect(maes[1], greaterThanOrEqualTo(maes.first));
            expect(maes[2], greaterThanOrEqualTo(maes[1]));
          },
        );
      }

      if (id == 'mosaic') {
        test(
          'distortion budget holds in every rendered state, moving or not',
          () async {
            final checker = await _checker();
            addTearDown(checker.dispose);
            const extremes = [
              SignatureState(
                x: 0.125,
                y: 0.25,
                z: 0.5,
                w: 0.75,
                warmth: 1,
                hue: 1,
                chromaAllowance: 0.65,
                tilt: 1,
                pulse: 1,
              ),
              SignatureState(
                x: 0.125,
                y: 0.25,
                z: 0.5,
                w: 0.75,
                warmth: -1,
                hue: -1,
                tilt: -1,
                pulse: -1,
              ),
            ];
            var worstDamaged = 0.0;
            var worstDark = 0.0;
            var worstPeak = 0;
            for (final source in [scene, checker]) {
              final original = await pixels(source);
              for (final base in _budgetStates) {
                // Brightness may only rise to 118% of the photo as the trail
                // taps of this very state would drag it.
                final bound = _liftBound(original, source, base);
                for (final signature in [SignatureState.neutral, ...extremes]) {
                  for (final time in [0.5, 17.3, 1000000.0]) {
                    final output = await _render(
                      renderer,
                      source,
                      _withSignature(base, signature),
                      time: time,
                    );
                    var damaged = 0;
                    var dark = 0;
                    for (var i = 0; i < output.length; i += 4) {
                      var local = 0;
                      for (var c = 0; c < 3; c++) {
                        local = math.max(
                          local,
                          (output[i + c] - original[i + c]).abs(),
                        );
                      }
                      worstPeak = math.max(worstPeak, local);
                      if (local > 96) damaged++;
                      if (_luma(original, i) > 64 && _luma(output, i) < 16) {
                        dark++;
                      }
                      expect(
                        _luma(output, i),
                        lessThanOrEqualTo(bound[i ~/ 4]),
                        reason: 'moving brightness at pixel ${i ~/ 4}',
                      );
                    }
                    worstDamaged = math.max(
                      worstDamaged,
                      damaged / (output.length / 4),
                    );
                    worstDark = math.max(worstDark, dark / (output.length / 4));
                  }
                }
              }
            }
            // ignore: avoid_print
            print(
              '$id: budget worstPeak=$worstPeak damaged>96=$worstDamaged '
              'dark=$worstDark',
            );
            // The shared budget: 45 percent of the original always survives
            // (0.55 * 255 = 140, plus the fingerprint and rounding), at most a
            // fifth of the pixels move by more than 96 codes, in every state.
            expect(worstPeak, lessThanOrEqualTo(142));
            expect(worstDamaged, lessThanOrEqualTo(0.20));
            expect(worstDark, lessThan(0.03));
          },
        );
      }

      test('noise zero stays the photo whatever the bands do', () async {
        for (final state in const [
          AmbientState(bass: 1),
          AmbientState(mid: 1),
          AmbientState(treble: 1),
          AmbientState(bass: 1, mid: 0.4, treble: 1, seed: 0.8),
        ]) {
          final output = await _render(renderer, scene, state);
          expect(difference(clean, output), lessThanOrEqualTo(0.1));
          expect(_peak(clean, output), 0);
        }
      });

      test(
        'high bands with neutral controls and a mood stay the photo',
        () async {
          const mood = SignatureState(
            warmth: 1,
            hue: -1,
            chromaAllowance: 0.65,
            tilt: 1,
            axisX: 0.97,
            axisY: 0.24,
            pulse: 1,
          );
          for (final state in const [
            AmbientState(bass: 1, mid: 1, treble: 1, signature: mood),
            AmbientState(bass: 0.3, mid: 0.9, treble: 0.6, signature: mood),
          ]) {
            final output = await _render(renderer, scene, state);
            // No fingerprint: nothing moves at all.
            expect(_peak(clean, output), 0);
          }
        },
      );

      test('the reserved lane changes no pixel', () async {
        for (final state in const [_lively, _maximum]) {
          final plain = await _render(renderer, scene, state);
          final reserved = await _render(
            renderer,
            scene,
            _withSignature(state, const SignatureState(reserved: 1)),
          );
          expect(reserved, orderedEquals(plain));
        }
      });

      if (id == 'mosaic') {
        test('each signature lane modulates the recipe within its bound', () async {
          final signals = <String, SignatureState>{
            'warmth -1': const SignatureState(warmth: -1),
            'warmth +1': const SignatureState(warmth: 1),
            'hue -1': const SignatureState(hue: -1),
            'hue +1': const SignatureState(hue: 1),
            'chroma .65': const SignatureState(chromaAllowance: 0.65),
            'tilt -1': const SignatureState(tilt: -1),
            'tilt +1': const SignatureState(tilt: 1),
            'axis -12deg': SignatureState(axisX: _axisCos, axisY: -_axisSin),
            'axis +12deg': SignatureState(axisX: _axisCos, axisY: _axisSin),
            'pulse -1': const SignatureState(pulse: -1),
            'pulse +1': const SignatureState(pulse: 1),
          };
          final base = await _render(renderer, scene, _gentle);
          final baseline = difference(clean, base);
          for (final entry in signals.entries) {
            final output = await _render(
              renderer,
              scene,
              _withSignature(_gentle, entry.value),
            );
            final moved = difference(base, output);
            // Every lane is audible, and none is a second effect.
            expect(moved, greaterThan(0.005), reason: entry.key);
            if (entry.key.startsWith('axis')) {
              // A heading turns the whole pattern: two independent renders of
              // the same effect, each inside the budget.
              expect(moved, lessThan(baseline * 1.6), reason: entry.key);
            } else {
              // Colour, tilt and pulse lanes stay a small share of the effect.
              expect(moved, lessThan(baseline * 0.6), reason: entry.key);
            }
            // Reproducible: same inputs, same pixels.
            final again = await _render(
              renderer,
              scene,
              _withSignature(_gentle, entry.value),
            );
            expect(again, orderedEquals(output), reason: entry.key);
          }
        });
      }

      test('geometry is aspect correct: the centre of a wide or tall frame '
          'matches the square frame', () async {
        final state = AmbientState(
          noise: 0.8,
          light: 0.5,
          bass: 0.4,
          mid: 0.3,
          treble: 0.4,
          seed: 0.37,
        );
        for (final tall in [false, true]) {
          final width = tall ? 96 : 192;
          final height = tall ? 192 : 96;
          final frame = await _scene(width: width, height: height);
          addTearDown(frame.dispose);
          final centre = await _crop(
            frame,
            tall
                ? const ui.Rect.fromLTWH(0, 48, 96, 96)
                : const ui.Rect.fromLTWH(48, 0, 96, 96),
          );
          addTearDown(centre.dispose);
          final wide = await _render(renderer, frame, state);
          final square = await _render(renderer, centre, state);
          // The fold is measured in short sides from the centre, so it must
          // not depend on the long side.
          var sum = 0;
          var count = 0;
          for (var y = 0; y < 96; y++) {
            for (var x = 0; x < 96; x++) {
              final d2 =
                  math.pow(x - 47.5, 2) + math.pow(y - 47.5, 2).toDouble();
              // Mirrored sources stay inside both frames out to this disc.
              if (d2 > math.pow(id == 'kaleido' ? 0.46 * 96 : 0.36 * 96, 2)) {
                continue;
              }
              final wx = tall ? x : x + 48;
              final wy = tall ? y + 48 : y;
              final a = (wy * width + wx) * 4;
              final b = (y * 96 + x) * 4;
              for (var c = 0; c < 3; c++) {
                sum += (wide[a + c] - square[b + c]).abs();
              }
              count += 3;
            }
          }
          expect(sum / count, lessThan(1.5), reason: tall ? 'tall' : 'wide');
        }
      });

      test('a preview frame and a still of the same controls match', () async {
        const state = AmbientState(
          noise: 0.7,
          light: 0.3,
          motion: 0.4,
          bass: 0.5,
          mid: 0.5,
          treble: 0.5,
          seed: 0.61,
          motionDirX: -0.6,
          motionDirY: 0.8,
        );
        final still = await _render(renderer, scene, state, time: 2.5);
        final recorder = ui.PictureRecorder();
        renderer.paint(
          ui.Canvas(recorder),
          ui.Size(scene.width.toDouble(), scene.height.toDouble()),
          image: scene,
          ambient: state,
          time: 2.5,
        );
        final picture = recorder.endRecording();
        final preview = await picture.toImage(scene.width, scene.height);
        picture.dispose();
        final previewPixels = await pixels(preview);
        preview.dispose();
        expect(previewPixels, orderedEquals(still));
      });
    });
  }

  group('kaleido', () {
    late EffectRenderer renderer;
    late ui.Image scene;
    late Uint8List clean;

    setUp(() async {
      renderer = await EffectRenderer.load(
        kRegisteredStyles.singleWhere((s) => s.id == 'kaleido'),
      );
      scene = await _scene();
      clean = await pixels(scene);
    });
    tearDown(() {
      renderer.dispose();
      scene.dispose();
    });

    test(
      'the mirror segments fade to nothing as the controls go to zero',
      () async {
        final distances = <double>[];
        for (final noise in [0.0, 0.02, 0.1, 0.4, 0.7, 1.0]) {
          distances.add(
            difference(
              clean,
              await _render(renderer, scene, AmbientState(noise: noise)),
            ),
          );
        }
        expect(distances.first, 0);
        expect(distances[1], lessThan(0.6));
        for (var i = 1; i < distances.length; i++) {
          expect(distances[i], greaterThanOrEqualTo(distances[i - 1]));
        }
        expect(distances[3], greaterThan(0));
        expect(distances.last, greaterThan(distances[3]));
      },
    );

    test(
      'the central disc stays photographic at full noise and bands',
      () async {
        final output = await _render(
          renderer,
          scene,
          const AmbientState(noise: 1, bass: 1, mid: 1, treble: 1, seed: 0.9),
        );
        // The mirror reaches in at most to 0.30 short sides from the centre:
        // the disc inside it is the untouched photo.
        final short = math.min(scene.width, scene.height).toDouble();
        for (var y = 0; y < scene.height; y++) {
          for (var x = 0; x < scene.width; x++) {
            final dx = x + 0.5 - scene.width / 2;
            final dy = y + 0.5 - scene.height / 2;
            if (math.sqrt(dx * dx + dy * dy) / short > 0.29) continue;
            final i = (y * scene.width + x) * 4;
            for (var c = 0; c < 3; c++) {
              expect(
                (output[i + c] - clean[i + c]).abs(),
                lessThanOrEqualTo(1),
              );
            }
          }
        }
      },
    );

    test(
      'the reach is circular in short sides on wide and tall frames',
      () async {
        // Share of pixels that moved by more than 3 codes between two radii
        // (in short sides), over every angle. A reach measured in UV would be
        // an ellipse: the share would differ between a wide and a tall frame.
        Future<double> changed(
          int width,
          int height,
          double from,
          double to,
        ) async {
          final frame = await _scene(width: width, height: height);
          addTearDown(frame.dispose);
          final original = await pixels(frame);
          final output = await _render(
            renderer,
            frame,
            const AmbientState(noise: 1, seed: 0.5),
          );
          final short = math.min(width, height).toDouble();
          var count = 0;
          var total = 0;
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              final dx = x + 0.5 - width / 2;
              final dy = y + 0.5 - height / 2;
              final d = math.sqrt(dx * dx + dy * dy) / short;
              if (d < from || d >= to) continue;
              total++;
              final i = (y * width + x) * 4;
              var peak = 0;
              for (var c = 0; c < 3; c++) {
                peak = math.max(peak, (output[i + c] - original[i + c]).abs());
              }
              if (peak > 3) count++;
            }
          }
          return count / total;
        }

        for (final size in const [(256, 128), (128, 256)]) {
          // Inside the protected disc, whatever the frame: nothing moves.
          expect(await changed(size.$1, size.$2, 0.05, 0.28), 0);
        }
        final wide = await changed(256, 128, 0.36, 0.48);
        final tall = await changed(128, 256, 0.36, 0.48);
        // Beyond the soft edge a good share of the wedges is mirrored in both.
        expect(wide, greaterThan(0.15));
        expect(tall, greaterThan(0.15));
        expect(wide / tall, inInclusiveRange(0.7, 1.45));
        // Across the soft edge itself the two frames agree as well.
        final wideEdge = await changed(256, 128, 0.30, 0.36);
        final tallEdge = await changed(128, 256, 0.30, 0.36);
        expect(wideEdge, greaterThan(0.02));
        expect(tallEdge, greaterThan(0.02));
        expect(wideEdge / tallEdge, inInclusiveRange(0.5, 2.0));
      },
    );
  });

  group('mosaic', () {
    late EffectRenderer renderer;
    late ui.Image source;
    late Uint8List clean;

    setUp(() async {
      renderer = await EffectRenderer.load(
        kRegisteredStyles.singleWhere((s) => s.id == 'mosaic'),
      );
      source = await testImage(width: 128, height: 96);
      clean = await pixels(source);
    });
    tearDown(() {
      renderer.dispose();
      source.dispose();
    });

    test(
      'tiles are square and the same size on wide and tall frames',
      () async {
        // A smooth ramp along one axis: a tile flattens it into steps whose
        // width (in px) is the tile size along that axis. Rendered at real
        // wide and tall sizes: equal widths on both axes mean square tiles,
        // and equal widths across frames mean the size follows the short side.
        Future<double> stepWidth(
          int width,
          int height, {
          required bool horizontal,
        }) async {
          final ramp = await _gradientImage(
            width,
            height,
            horizontal: horizontal,
          );
          addTearDown(ramp.dispose);
          final out = await _render(
            renderer,
            ramp,
            const AmbientState(noise: 1, seed: 0.2),
          );
          // Sign changes of the gradient along three lines, averaged.
          var total = 0.0;
          for (final fraction in [0.3, 0.5, 0.7]) {
            var changes = 0;
            var previous = 0.0;
            final line = ((horizontal ? height : width) * fraction).round();
            final length = horizontal ? width : height;
            for (var k = 1; k < length; k++) {
              final a = horizontal
                  ? (line * width + k) * 4
                  : (k * width + line) * 4;
              final b = horizontal
                  ? (line * width + k - 1) * 4
                  : ((k - 1) * width + line) * 4;
              final d = _luma(out, a) - _luma(out, b);
              if (previous != 0 && d != 0 && (d > 0) != (previous > 0)) {
                changes++;
              }
              if (d != 0) previous = d;
            }
            total += length / math.max(1, changes);
          }
          return total / 3;
        }

        final wideX = await stepWidth(384, 192, horizontal: true);
        final wideY = await stepWidth(384, 192, horizontal: false);
        final tallX = await stepWidth(192, 384, horizontal: true);
        final tallY = await stepWidth(192, 384, horizontal: false);
        // ignore: avoid_print
        print('mosaic tile steps wide=$wideX/$wideY tall=$tallX/$tallY');
        expect(wideX / wideY, inInclusiveRange(0.75, 1.33));
        expect(tallX / tallY, inInclusiveRange(0.75, 1.33));
        expect(wideX / tallX, inInclusiveRange(0.8, 1.25));
        expect(wideY / tallY, inInclusiveRange(0.8, 1.25));
      },
    );

    test('no tap reaches further than 5% of the short side', () async {
      // Every tile tap goes through the shared limiter, measured from the
      // output pixel; the renders below confirm the footprint in practice.
      final shader = File('shaders/mosaic.frag').readAsStringSync();
      expect(shader, contains('signatureLimitOffset(target - uv, uSize)'));
      expect(
        RegExp(r'boundedAt\(uv, ').allMatches(shader).length,
        greaterThanOrEqualTo(3),
      );
      // Black on one side of a hard edge, white on the other. A black pixel
      // farther from the edge than 5% of the short side (plus the bilinear
      // footprint) must stay black, however the tiles, the slide and the
      // spread are driven. Both axes, with everything active (but the glint,
      // which paints highlights on purpose).
      Future<ui.Image> edgeImage(bool vertical) async {
        const width = 384;
        const height = 256;
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawPaint(ui.Paint()..color = const ui.Color(0xffffffff));
        canvas.drawRect(
          vertical
              ? const ui.Rect.fromLTWH(0, 0, width / 2, height + 0.0)
              : const ui.Rect.fromLTWH(0, 0, width + 0.0, height / 2),
          ui.Paint()..color = const ui.Color(0xff000000),
        );
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(width, height);
        } finally {
          picture.dispose();
        }
      }

      for (final vertical in [true, false]) {
        final image = await edgeImage(vertical);
        addTearDown(image.dispose);
        for (final dir in const [
          (1.0, 0.0),
          (-1.0, 0.0),
          (0.0, 1.0),
          (0.0, -1.0),
        ]) {
          for (final seed in [0.1, 0.35, 0.6, 0.9]) {
            final output = await _render(
              renderer,
              image,
              AmbientState(
                noise: 1,
                motion: 0.5,
                mid: 1,
                treble: 0,
                bass: 1,
                seed: seed,
                motionDirX: dir.$1,
                motionDirY: dir.$2,
              ),
            );
            final limit = 0.05 * 256 + 3;
            var worst = 0;
            for (var y = 0; y < 256; y++) {
              for (var x = 0; x < 384; x++) {
                final away = vertical ? 192 - x : 128 - y;
                if (away <= limit) continue;
                final i = (y * 384 + x) * 4;
                worst = math.max(worst, output[i]);
              }
            }
            expect(
              worst,
              lessThanOrEqualTo(2),
              reason: 'white leaked past 5% (vertical=$vertical dir=$dir)',
            );
          }
        }
      }
    });

    test('noise tiles the photo, bands only add bounded detail', () async {
      final lowNoise = await _render(
        renderer,
        source,
        const AmbientState(noise: 0.3, seed: 0.5),
      );
      final highNoise = await _render(
        renderer,
        source,
        const AmbientState(noise: 1, seed: 0.5),
      );
      expect(
        difference(clean, highNoise),
        greaterThan(difference(clean, lowNoise)),
      );
      final bands = await _render(
        renderer,
        source,
        const AmbientState(bass: 1, mid: 1, treble: 1, seed: 0.5),
      );
      // Bands alone never rival full noise.
      expect(difference(clean, bands), lessThan(difference(clean, highNoise)));
    });
  });
}

Future<ui.Image> _gradientImage(
  int width,
  int height, {
  required bool horizontal,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final extent = horizontal ? width : height;
  for (var k = 0; k < extent; k++) {
    final value = (40 + 175 * k / (extent - 1)).round();
    canvas.drawRect(
      horizontal
          ? ui.Rect.fromLTWH(k.toDouble(), 0, 1, height.toDouble())
          : ui.Rect.fromLTWH(0, k.toDouble(), width.toDouble(), 1),
      ui.Paint()..color = ui.Color.fromARGB(255, value, value, value),
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}
