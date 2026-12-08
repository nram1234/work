import 'dart:typed_data';

/// One analysed frame reduced to its luma (brightness) plane.
///
/// Pixels are row-major, one byte per pixel, values 0-255, with
/// `pixels.length == width * height`. This is the only input the measurement
/// layer ever sees, which is what lets the maths be tested on a laptop with
/// hand-made buffers instead of a camera.
///
/// Immutable by convention and isolate-sendable: `Uint8List` and ints cross
/// `compute()` boundaries without copying anything Flutter-specific.
class LumaFrame {
  const LumaFrame({
    required this.width,
    required this.height,
    required this.pixels,
  });

  final int width;
  final int height;
  final Uint8List pixels;

  /// Number of pixels in the frame.
  int get pixelCount => width * height;
}
