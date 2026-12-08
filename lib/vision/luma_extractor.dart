import 'dart:typed_data';

import 'package:camera/camera.dart';

import '../models/luma_frame.dart';

/// Turns a camera frame into the luma (brightness) plane the maths measures.
///
/// Verified against the `camera` 0.11.4 / `camera_android_camerax` 0.6.30 /
/// `camera_avfoundation` 0.9.23+2 sources:
///
/// * Android (yuv420): plane 0 is the Y plane. Its `bytesPerRow` is the
///   row stride from CameraX, which can be wider than the image (padding), so
///   rows are indexed by stride, never by width. `bytesPerPixel` is the Y
///   plane's pixel stride (1 in practice, read from the plane anyway).
/// * iOS (bgra8888): one non-planar plane, bytes in B,G,R,A order with a
///   possibly padded `bytesPerRow`. Luma uses the Rec. 601 integer weights.
/// * Any other format throws a clear error instead of guessing.
class LumaExtractor {
  const LumaExtractor._();

  /// Extracts a sampled luma frame from [image].
  ///
  /// [step] is the sample step in pixels: every `step`-th pixel in each
  /// direction is copied, so `step: 2` measures a 1280x720 image as 640x360.
  static LumaFrame extract(CameraImage image, {int step = 1}) {
    if (step < 1) {
      throw ArgumentError.value(step, 'step', 'sample step must be >= 1');
    }
    final int width = image.width;
    final int height = image.height;
    if (width <= 0 || height <= 0) {
      throw FormatException(
        'Camera image has empty dimensions ${width}x$height',
      );
    }
    // Pixel count of the sampled frame: indices 0, step, 2*step, ... < width.
    final int outWidth = (width - 1) ~/ step + 1;
    final int outHeight = (height - 1) ~/ step + 1;
    final Uint8List out = Uint8List(outWidth * outHeight);

    switch (image.format.group) {
      case ImageFormatGroup.yuv420:
        _extractYuv420(image, out, step, outWidth, outHeight);
      case ImageFormatGroup.bgra8888:
        _extractBgra8888(image, out, step, outWidth, outHeight);
      default:
        throw FormatException(
          'Unsupported camera image format "${image.format.group}" '
          '(raw ${image.format.raw}). FrameGuard measures yuv420 (Android) '
          'and bgra8888 (iOS) frames only.',
        );
    }
    return LumaFrame(width: outWidth, height: outHeight, pixels: out);
  }

  static void _extractYuv420(
    CameraImage image,
    Uint8List out,
    int step,
    int outWidth,
    int outHeight,
  ) {
    if (image.planes.isEmpty) {
      throw const FormatException('yuv420 camera image has no planes');
    }
    final Plane yPlane = image.planes.first;
    final Uint8List bytes = yPlane.bytes;
    final int stride = yPlane.bytesPerRow;
    final int bpp = yPlane.bytesPerPixel ?? 1;
    if (stride <= 0 || bpp <= 0) {
      throw FormatException(
        'Y plane reports invalid stride $stride / bytesPerPixel $bpp',
      );
    }
    // Last byte the sampling pattern can touch, to fail loudly on a buffer
    // shorter than the stride claims instead of throwing RangeError mid-loop.
    final int lastRow = (outHeight - 1) * step;
    final int lastCol = (outWidth - 1) * step;
    final int required = lastRow * stride + lastCol * bpp + 1;
    if (bytes.length < required) {
      throw FormatException(
        'Y plane too short for its row stride: ${bytes.length} bytes, '
        'need $required (stride $stride, ${image.width}x${image.height})',
      );
    }
    int i = 0;
    for (int oy = 0, sy = 0; oy < outHeight; oy++, sy += step) {
      final int rowOffset = sy * stride;
      for (int ox = 0, sx = 0; ox < outWidth; ox++, sx += step) {
        out[i++] = bytes[rowOffset + sx * bpp];
      }
    }
  }

  static void _extractBgra8888(
    CameraImage image,
    Uint8List out,
    int step,
    int outWidth,
    int outHeight,
  ) {
    if (image.planes.isEmpty) {
      throw const FormatException('bgra8888 camera image has no planes');
    }
    // BGRA is non-planar: one plane, four bytes per pixel, order B,G,R,A.
    final Plane plane = image.planes.first;
    final Uint8List bytes = plane.bytes;
    final int stride = plane.bytesPerRow;
    if (stride <= 0) {
      throw FormatException('BGRA plane reports invalid stride $stride');
    }
    const int bytesPerPixel = 4;
    final int lastRow = (outHeight - 1) * step;
    final int lastCol = (outWidth - 1) * step;
    final int required = lastRow * stride + lastCol * bytesPerPixel + 3;
    if (bytes.length < required) {
      throw FormatException(
        'BGRA plane too short for its row stride: ${bytes.length} bytes, '
        'need $required (stride $stride, ${image.width}x${image.height})',
      );
    }
    int i = 0;
    for (int oy = 0, sy = 0; oy < outHeight; oy++, sy += step) {
      final int rowOffset = sy * stride;
      for (int ox = 0, sx = 0; ox < outWidth; ox++, sx += step) {
        final int p = rowOffset + sx * bytesPerPixel;
        final int b = bytes[p];
        final int g = bytes[p + 1];
        final int r = bytes[p + 2];
        // Rec. 601 luma, integer weights (77 + 150 + 29 = 256), matching
        // 0.299*R + 0.587*G + 0.114*B to within one luma step.
        out[i++] = (77 * r + 150 * g + 29 * b) >> 8;
      }
    }
  }
}
