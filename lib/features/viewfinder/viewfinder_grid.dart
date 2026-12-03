import 'package:flutter/widgets.dart';

import '../../theme/app_theme.dart';

/// The rule-of-thirds grid that helps to frame the picture.
///
/// It is a plain overlay of the screen: it sits above the preview, below the
/// controls, takes no touch and is never part of the picture that is saved,
/// because the still comes from the camera and not from the screen.
class ViewfinderGrid extends StatelessWidget {
  const ViewfinderGrid({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey('vf-grid-paint'),
          painter: ThirdsGridPainter(),
          size: Size.infinite,
        ),
      ),
    ),
  );
}

/// Draws two vertical and two horizontal lines at the thirds of its box.
///
/// The positions are fractions of the box, so the grid follows any aspect.
class ThirdsGridPainter extends CustomPainter {
  const ThirdsGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final shadow = Paint()
      ..color = AppTheme.gridShadow
      ..strokeWidth = AppTheme.borderWidth;
    final line = Paint()
      ..color = AppTheme.gridLine
      ..strokeWidth = AppTheme.borderWidth;
    for (var i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      // The dark line sits one pixel beside the light one.
      canvas.drawLine(
        Offset(x + AppTheme.borderWidth, 0),
        Offset(x + AppTheme.borderWidth, size.height),
        shadow,
      );
      canvas.drawLine(
        Offset(0, y + AppTheme.borderWidth),
        Offset(size.width, y + AppTheme.borderWidth),
        shadow,
      );
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(ThirdsGridPainter oldDelegate) => false;
}
