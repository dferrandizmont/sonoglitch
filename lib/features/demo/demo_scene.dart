import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../camera/still_source.dart';

/// The size of the sample picture, in pixels. Portrait, like the camera.
const int demoSceneWidth = 768;
const int demoSceneHeight = 1024;

/// The sample picture of the demo.
///
/// It is not a photo: it is drawn with code, so it has no author and no
/// licence to respect, and nothing has to be bundled or downloaded. The scene
/// (a sun setting behind a city, over a lit grid) is made to show what the
/// three controls do: a smooth gradient and a bright disc for the light, hard
/// edges and fine lit windows for the noise and the trails of the movement.
///
/// The same size and the same pixels come out every time.
Future<ui.Image> renderDemoScene({
  int width = demoSceneWidth,
  int height = demoSceneHeight,
}) async {
  final recorder = ui.PictureRecorder();
  paintDemoScene(
    ui.Canvas(recorder),
    ui.Size(width.toDouble(), height.toDouble()),
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

/// Draws the sample picture on [canvas], filling [size].
void paintDemoScene(ui.Canvas canvas, ui.Size size) {
  final w = size.width;
  final h = size.height;
  final horizon = h * 0.62;
  final sun = ui.Offset(w * 0.5, h * 0.47);
  final sunRadius = w * 0.26;
  final random = math.Random(7);

  // Sky: deep indigo to a hot horizon.
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, w, horizon),
    ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset.zero,
        ui.Offset(0, horizon),
        const [
          ui.Color(0xFF140E33),
          ui.Color(0xFF4A1A6B),
          ui.Color(0xFFC2407E),
          ui.Color(0xFFFF8F5A),
          ui.Color(0xFFFFD58A),
        ],
        const [0, 0.32, 0.6, 0.86, 1],
      ),
  );

  // Stars.
  final star = ui.Paint();
  for (var i = 0; i < 90; i++) {
    final x = random.nextDouble() * w;
    final y = random.nextDouble() * h * 0.3;
    star.color = ui.Color.fromARGB(90 + random.nextInt(150), 255, 245, 230);
    canvas.drawCircle(ui.Offset(x, y), 0.6 + random.nextDouble() * 1.3, star);
  }

  // The sun: a glow, a disc and the bands that cut its lower half.
  canvas.drawCircle(
    sun,
    sunRadius * 2.1,
    ui.Paint()
      ..shader = ui.Gradient.radial(sun, sunRadius * 2.1, const [
        ui.Color(0x99FFC27A),
        ui.Color(0x00FF8F5A),
      ]),
  );
  canvas.save();
  canvas.clipRect(ui.Rect.fromLTWH(0, 0, w, horizon));
  canvas.drawCircle(
    sun,
    sunRadius,
    ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset(0, sun.dy - sunRadius),
        ui.Offset(0, sun.dy + sunRadius),
        const [
          ui.Color(0xFFFFF6C8),
          ui.Color(0xFFFFB45C),
          ui.Color(0xFFFF4F8B),
        ],
        const [0, 0.55, 1],
      ),
  );
  // The bands stay inside the disc, and show the sky behind it.
  canvas.clipPath(
    ui.Path()..addOval(ui.Rect.fromCircle(center: sun, radius: sunRadius)),
  );
  final cut = ui.Paint()..color = const ui.Color(0xFFC2407E);
  for (var i = 0; i < 6; i++) {
    final y = sun.dy + sunRadius * (0.05 + i * 0.16);
    final band = 3.0 + i * 2.6;
    canvas.drawRect(
      ui.Rect.fromLTWH(sun.dx - sunRadius, y, sunRadius * 2, band),
      cut,
    );
  }
  canvas.restore();

  // Distant mountains, two layers.
  _ridge(
    canvas,
    w,
    horizon,
    height: h * 0.11,
    seed: 3,
    top: const ui.Color(0xFF6B2A86),
    bottom: const ui.Color(0xFF3A1860),
  );
  _ridge(
    canvas,
    w,
    horizon,
    height: h * 0.07,
    seed: 11,
    top: const ui.Color(0xFF2E1450),
    bottom: const ui.Color(0xFF1B0C38),
  );

  // City: blocks with lit windows.
  final windows = ui.Paint();
  var x = -w * 0.02;
  while (x < w) {
    final blockWidth = w * (0.05 + random.nextDouble() * 0.07);
    final blockHeight = h * (0.05 + math.pow(random.nextDouble(), 2) * 0.22);
    final top = horizon - blockHeight;
    canvas.drawRect(
      ui.Rect.fromLTWH(x, top, blockWidth, blockHeight + 2),
      ui.Paint()..color = const ui.Color(0xFF120A26),
    );
    final step = w * 0.0125;
    for (var wy = top + step; wy < horizon - step; wy += step * 1.7) {
      for (
        var wx = x + step * 0.6;
        wx < x + blockWidth - step;
        wx += step * 1.5
      ) {
        if (random.nextDouble() < 0.42) {
          windows.color = random.nextDouble() < 0.18
              ? const ui.Color(0xFF55E5F2)
              : const ui.Color(0xFFFFC978);
          canvas.drawRect(
            ui.Rect.fromLTWH(wx, wy, step * 0.7, step * 0.9),
            windows,
          );
        }
      }
    }
    x += blockWidth + w * 0.004;
  }

  // Ground: a dark plane with a perspective grid and the sun's reflection.
  final ground = ui.Rect.fromLTWH(0, horizon, w, h - horizon);
  canvas.drawRect(
    ground,
    ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset(0, horizon),
        ui.Offset(0, h),
        const [ui.Color(0xFF2A0F4A), ui.Color(0xFF0B0618)],
      ),
  );
  canvas.save();
  canvas.clipRect(ground);
  final reflection = ui.Paint();
  for (var i = 0; i < 26; i++) {
    final t = i / 26;
    final y = horizon + (h - horizon) * t * t;
    final spread = sunRadius * (0.5 + 1.1 * t);
    reflection.color = ui.Color.fromARGB(
      (170 * (1 - t)).round(),
      255,
      170,
      100,
    );
    canvas.drawRect(
      ui.Rect.fromLTWH(sun.dx - spread, y, spread * 2, 1.5 + 3.5 * t),
      reflection,
    );
  }
  final line = ui.Paint()
    ..color = const ui.Color(0xCCB69CFF)
    ..strokeWidth = 1.6;
  final vanishing = ui.Offset(w * 0.5, horizon);
  for (var i = -12; i <= 12; i++) {
    canvas.drawLine(vanishing, ui.Offset(w * 0.5 + i * w * 0.18, h), line);
  }
  for (var i = 1; i <= 9; i++) {
    final t = i / 9;
    final y = horizon + (h - horizon) * t * t;
    canvas.drawLine(ui.Offset(0, y), ui.Offset(w, y), line);
  }
  canvas.restore();

  // A fine, fixed grain, so flat areas have something to break up.
  final grain = ui.Paint();
  for (var i = 0; i < 2600; i++) {
    final gx = random.nextDouble() * w;
    final gy = random.nextDouble() * h;
    grain.color = random.nextBool()
        ? ui.Color.fromARGB(10 + random.nextInt(24), 255, 255, 255)
        : ui.Color.fromARGB(10 + random.nextInt(24), 0, 0, 0);
    canvas.drawRect(ui.Rect.fromLTWH(gx, gy, 1.5, 1.5), grain);
  }
}

void _ridge(
  ui.Canvas canvas,
  double width,
  double base, {
  required double height,
  required int seed,
  required ui.Color top,
  required ui.Color bottom,
}) {
  final random = math.Random(seed);
  final path = ui.Path()..moveTo(0, base);
  const steps = 14;
  for (var i = 0; i <= steps; i++) {
    final peak = height * (0.25 + random.nextDouble() * 0.75);
    path.lineTo(width * i / steps, base - peak);
  }
  path
    ..lineTo(width, base)
    ..close();
  canvas.drawPath(
    path,
    ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset(0, base - height),
        ui.Offset(0, base),
        [top, bottom],
      ),
  );
}

/// The sample picture as a source of the editor.
///
/// The demo never exports, so it only has to hand the picture back.
class DemoStill implements StillSource {
  DemoStill(this.image);

  final ui.Image image;

  @override
  int get width => image.width;

  @override
  int get height => image.height;

  @override
  int get compressedBytes => 0;

  @override
  Future<ui.Image> decode(int width, int height) async => image.clone();
}
