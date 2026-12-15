import 'package:flutter/material.dart';

/// Four corner marks on the boundary of the *measured* stream frame.
///
/// The marks take the measured rectangle as input (computed in
/// `preview_geometry.dart` from the stream's own dimensions) rather than
/// sitting at a fixed inset from the screen edges: on a 4:3 stream in a
/// 9:16 window the measured frame is wider than the preview box, and the
/// marks must describe what is actually measured. A null or empty rect
/// (stream size not known yet) draws no marks at all - wrong marks are
/// worse than none.
///
/// Deliberately non-interactive: it draws over the preview and swallows no
/// gestures, so tapping anywhere else still reaches the rest of the screen.
class FramingGuide extends StatelessWidget {
  const FramingGuide({
    super.key,
    required this.measuredRect,
    this.armLength = 28,
    this.thickness = 3,
    this.color = Colors.white70,
  });

  /// The screen-space rectangle the image stream covers, or null before
  /// the first streamed frame has told us the stream's size.
  final Rect? measuredRect;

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
          rect: measuredRect,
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
    required this.rect,
    required this.armLength,
    required this.thickness,
    required this.color,
  });

  final Rect? rect;
  final double armLength;
  final double thickness;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect? rect = this.rect;
    if (rect == null || rect.isEmpty) {
      return; // Stream size unknown yet: no marks rather than wrong ones.
    }
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final double left = rect.left;
    final double top = rect.top;
    final double right = rect.right;
    final double bottom = rect.bottom;
    final double a = armLength;

    // Top-left: down the left edge, then right along the top edge.
    canvas.drawLine(Offset(left, top), Offset(left, top + a), paint);
    canvas.drawLine(Offset(left, top), Offset(left + a, top), paint);
    // Top-right.
    canvas.drawLine(Offset(right, top), Offset(right, top + a), paint);
    canvas.drawLine(Offset(right, top), Offset(right - a, top), paint);
    // Bottom-left.
    canvas.drawLine(Offset(left, bottom), Offset(left, bottom - a), paint);
    canvas.drawLine(Offset(left, bottom), Offset(left + a, bottom), paint);
    // Bottom-right.
    canvas.drawLine(Offset(right, bottom), Offset(right, bottom - a), paint);
    canvas.drawLine(Offset(right, bottom), Offset(right - a, bottom), paint);
  }

  @override
  bool shouldRepaint(_CornerMarksPainter oldDelegate) =>
      oldDelegate.rect != rect ||
      oldDelegate.armLength != armLength ||
      oldDelegate.thickness != thickness ||
      oldDelegate.color != color;
}
