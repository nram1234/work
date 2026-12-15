// Prints the measurements FrameGuard's maths produces for synthetic frames.
//
// Run from the project root:
//   dart run tool/analyse_demo.dart
//
// The frame recipes here are deliberately the same shape as the unit tests:
// smooth sine patterns for tilt (hard stripes alias into axis-aligned steps
// and would report the staircase, not the rotation), a box-blurred copy for
// focus, and a disc clipped to below the washed-out budget for glare.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:frame_guard/config/quality_config.dart';
import 'package:frame_guard/models/frame_metrics.dart';
import 'package:frame_guard/models/luma_frame.dart';
import 'package:frame_guard/vision/metrics_calculator.dart';

const int width = 240;
const int height = 240;

void main() {
  final Map<String, LumaFrame> frames = <String, LumaFrame>{
    'flat grey 128': flat(128),
    'dark 18': flat(18),
    'checkerboard 8px 60/200': checkerboard(8, 60, 200),
    'same, box-blurred r=5': boxBlur(checkerboard(8, 60, 200), 5),
    'sine stripes 0 deg': sineStripes(0),
    'sine stripes 3 deg': sineStripes(3),
    'sine stripes 7 deg': sineStripes(7),
    'two clipped discs (glare?)': hotSpots(),
  };

  stdout.writeln(
    '${'frame'.padRight(26)}'
    '${'mean'.padLeft(6)}${'p05'.padLeft(6)}${'p95'.padLeft(6)}'
    '${'clip%'.padLeft(7)}${'hot'.padLeft(5)}${'blur'.padLeft(9)}'
    '${'tilt'.padLeft(7)}${'conf'.padLeft(6)}${'ms'.padLeft(5)}',
  );
  for (final MapEntry<String, LumaFrame> entry in frames.entries) {
    // Timed here, by the caller: wall-clock cost is not a measurement,
    // so it no longer rides inside FrameMetrics.
    final Stopwatch stopwatch = Stopwatch()..start();
    final FrameMetrics m = MetricsCalculator.compute(
      MetricsRequest.fromConfig(entry.value, QualityConfig.standard),
    );
    stopwatch.stop();
    stdout.writeln(
      '${entry.key.padRight(26)}'
      '${m.meanLuma.toStringAsFixed(1).padLeft(6)}'
      '${m.p05Luma.toStringAsFixed(1).padLeft(6)}'
      '${m.p95Luma.toStringAsFixed(1).padLeft(6)}'
      '${(m.clippedFraction * 100).toStringAsFixed(2).padLeft(7)}'
      '${m.glareHotCells.toString().padLeft(5)}'
      '${m.blurScore.toStringAsFixed(0).padLeft(9)}'
      '${m.tiltDegrees.toStringAsFixed(1).padLeft(7)}'
      '${m.tiltConfidence.toStringAsFixed(2).padLeft(6)}'
      '${stopwatch.elapsedMilliseconds.toString().padLeft(5)}',
    );
  }
  stdout.writeln(
    '\npixelCount of every frame: ${width}x$height; blur is the variance '
    'of the 4-neighbour Laplacian; tilt is degrees off the nearest frame '
    'axis; conf is the share of gradient energy on the dominant axis - the '
    'peak window plus the same window turned 90 degrees.',
  );
}

LumaFrame flat(int value) {
  return LumaFrame(
    width: width,
    height: height,
    pixels: Uint8List.fromList(List<int>.filled(width * height, value)),
  );
}

LumaFrame checkerboard(int cell, int dark, int bright) {
  final Uint8List px = Uint8List(width * height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final bool on = ((x ~/ cell) + (y ~/ cell)).isOdd;
      px[y * width + x] = on ? bright : dark;
    }
  }
  return LumaFrame(width: width, height: height, pixels: px);
}

/// Uniform box blur with clamped edges: turns sharp steps into linear ramps,
/// which is exactly what a defocused (or moving) camera produces.
LumaFrame boxBlur(LumaFrame src, int radius) {
  final int w = src.width;
  final int h = src.height;
  final Uint8List tmp = Uint8List(w * h);
  final Uint8List out = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      int count = 0;
      for (int d = -radius; d <= radius; d++) {
        final int sx = (x + d).clamp(0, w - 1).toInt();
        sum += src.pixels[y * w + sx];
        count++;
      }
      tmp[y * w + x] = (sum / count).round();
    }
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      int count = 0;
      for (int d = -radius; d <= radius; d++) {
        final int sy = (y + d).clamp(0, h - 1).toInt();
        sum += tmp[sy * w + x];
        count++;
      }
      out[y * w + x] = (sum / count).round();
    }
  }
  return LumaFrame(width: w, height: h, pixels: out);
}

/// Smooth sine stripes whose gradient direction is [degrees] from the x axis.
/// Smooth on purpose: hard black/white stripes alias into axis-aligned
/// staircase edges, and the gradient histogram would then read the
/// staircase instead of the rotation.
LumaFrame sineStripes(
  double degrees, {
  double period = 40,
  double mean = 110,
  double amplitude = 60,
}) {
  final double rad = degrees * (math.pi / 180);
  final double dirX = math.cos(rad);
  final double dirY = math.sin(rad);
  final double k = 2 * math.pi / period;
  final Uint8List px = Uint8List(width * height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final double v = mean + amplitude * math.sin(k * (x * dirX + y * dirY));
      px[y * width + x] = v.round().clamp(0, 255).toInt();
    }
  }
  return LumaFrame(width: width, height: height, pixels: px);
}

/// A slightly bright frame with two fully clipped discs, each fitted inside
/// one glare-grid cell: about 44% of two cells hot, about 1.8% of the frame
/// clipped - hot enough for glare, under the washed-out budget of 2%.
LumaFrame hotSpots() {
  final Uint8List px = Uint8List(width * height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      px[y * width + x] = 100;
    }
  }
  // 8x6 grid on 240x240: cells are 30 wide, 40 tall.
  stampDisc(px, 45, 20, 13);
  stampDisc(px, 75, 20, 13);
  return LumaFrame(width: width, height: height, pixels: px);
}

void stampDisc(Uint8List px, int cx, int cy, int radius) {
  final int r2 = radius * radius;
  for (int y = cy - radius; y <= cy + radius; y++) {
    for (int x = cx - radius; x <= cx + radius; x++) {
      final int dx = x - cx;
      final int dy = y - cy;
      if (dx * dx + dy * dy <= r2) {
        px[y * width + x] = 255;
      }
    }
  }
}
