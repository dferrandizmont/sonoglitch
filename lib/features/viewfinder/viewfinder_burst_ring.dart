import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Four arcs around the shutter while a burst runs, one for each photo.
///
/// An arc lights when its photo is taken, so the lit arcs count the photos.
/// The light fills the arc in a moment; with reduced motion it just appears.
class ViewfinderBurstRing extends StatelessWidget {
  const ViewfinderBurstRing({super.key, required this.shot, this.segments = 4});

  /// How many photos have been taken so far.
  final int shot;

  /// The arcs, one for each photo of the burst.
  final int segments;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: shot.clamp(0, segments).toDouble()),
          duration: AppTheme.motionDuration(context, AppTheme.fringeDuration),
          curve: AppTheme.motionCurve,
          builder: (context, lit, _) => CustomPaint(
            key: const ValueKey('vf-burst-ring'),
            painter: BurstRingPainter(segments: segments, lit: lit),
          ),
        ),
      ),
    ),
  );
}

/// Draws the arcs: [lit] of them are filled, the arc being filled partly.
class BurstRingPainter extends CustomPainter {
  const BurstRingPainter({required this.segments, required this.lit});

  /// Gap between two arcs, as an angle.
  static const double gap = math.pi / 12;

  final int segments;

  /// How many arcs are lit, from 0 to [segments]; the fraction is the arc
  /// that is being filled.
  final double lit;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = AppTheme.ringStrokeWidth + 1;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final span = 2 * math.pi / segments;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    for (var index = 0; index < segments; index++) {
      final start = -math.pi / 2 + index * span + gap / 2;
      paint.color = AppTheme.meterTrack;
      canvas.drawArc(rect, start, span - gap, false, paint);
      final fill = (lit - index).clamp(0.0, 1.0);
      if (fill > 0) {
        paint.color = AppTheme.accent;
        canvas.drawArc(rect, start, (span - gap) * fill, false, paint);
      }
    }
  }

  @override
  bool shouldRepaint(BurstRingPainter old) =>
      old.segments != segments || old.lit != lit;
}
