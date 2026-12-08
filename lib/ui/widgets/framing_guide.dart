import 'package:flutter/material.dart';

/// Four corner marks showing what to fill with the surface.
///
/// Deliberately non-interactive: it draws over the preview and swallows no
/// gestures, so tapping anywhere else still reaches the rest of the screen.
class FramingGuide extends StatelessWidget {
  const FramingGuide({
    super.key,
    this.inset = 24,
    this.armLength = 28,
    this.thickness = 3,
    this.color = Colors.white70,
  });

  /// Distance from each screen edge to the corner mark (device pixels).
  final double inset;

  /// Length of each mark's two arms.
  final double armLength;

  /// Stroke width of a mark.
  final double thickness;

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _CornerMarksPainter(
          inset: inset,
          armLength: armLength,
          thickness: thickness,
          color: color,
        ),
      ),
    );
  }
}

class _CornerMarksPainter extends CustomPainter {
  const _CornerMarksPainter({
    required this.inset,
    required this.armLength,
    required this.thickness,
    required this.color,
  });

  final double inset;
  final double armLength;
  final double thickness;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final double right = size.width - inset;
    final double bottom = size.height - inset;
    final double a = armLength;

    // Top-left: down the left edge, then right along the top edge.
    canvas.drawLine(Offset(inset, inset), Offset(inset, inset + a), paint);
    canvas.drawLine(Offset(inset, inset), Offset(inset + a, inset), paint);
    // Top-right.
    canvas.drawLine(Offset(right, inset), Offset(right, inset + a), paint);
    canvas.drawLine(Offset(right, inset), Offset(right - a, inset), paint);
    // Bottom-left.
    canvas.drawLine(Offset(inset, bottom), Offset(inset, bottom - a), paint);
    canvas.drawLine(Offset(inset, bottom), Offset(inset + a, bottom), paint);
    // Bottom-right.
    canvas.drawLine(Offset(right, bottom), Offset(right, bottom - a), paint);
    canvas.drawLine(Offset(right, bottom), Offset(right - a, bottom), paint);
  }

  @override
  bool shouldRepaint(_CornerMarksPainter oldDelegate) =>
      oldDelegate.inset != inset ||
      oldDelegate.armLength != armLength ||
      oldDelegate.thickness != thickness ||
      oldDelegate.color != color;
}
