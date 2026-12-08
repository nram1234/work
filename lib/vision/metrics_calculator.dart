import 'dart:math' as math;
import 'dart:typed_data';

import '../config/quality_config.dart';
import '../models/frame_metrics.dart';
import '../models/luma_frame.dart';

/// The frame plus the few config values the maths needs - deliberately NOT
/// the whole `QualityConfig`, so the isolate boundary carries only primitives
/// plus the pixel buffer. Values are copied out of the config at construction
/// time (see [MetricsRequest.fromConfig]), so every number still has exactly
/// one home: `QualityConfig`.
class MetricsRequest {
  const MetricsRequest({
    required this.frame,
    required this.gradientThreshold,
    required this.glareGridColumns,
    required this.glareGridRows,
    required this.glareHotCellFraction,
    required this.clippedLuma,
  });

  /// Builds a request carrying the five values the maths reads from
  /// [config]. (Cannot be a default value: Dart constant expressions cannot
  /// read a field off a const object, so defaults would have to re-state the
  /// numbers here - exactly what the single-config rule forbids.)
  factory MetricsRequest.fromConfig(LumaFrame frame, QualityConfig config) {
    return MetricsRequest(
      frame: frame,
      gradientThreshold: config.gradientThreshold,
      glareGridColumns: config.glareGridColumns,
      glareGridRows: config.glareGridRows,
      glareHotCellFraction: config.glareHotCellFraction,
      clippedLuma: config.clippedLuma,
    );
  }

  final LumaFrame frame;

  /// See [QualityConfig.gradientThreshold]: Sobel magnitudes below this are
  /// noise and do not vote on alignment.
  final double gradientThreshold;

  /// See [QualityConfig.glareGridColumns].
  final int glareGridColumns;

  /// See [QualityConfig.glareGridRows].
  final int glareGridRows;

  /// See [QualityConfig.glareHotCellFraction].
  final double glareHotCellFraction;

  /// See [QualityConfig.clippedLuma]: a pixel at or above this is clipped.
  final int clippedLuma;
}

/// The four measurements (exposure, focus, alignment, glare), all over the
/// luma plane only.
///
/// [MetricsCalculator.compute] is a pure function of its request - no I/O, no
/// Flutter types, nothing read but the pixels - and is a static method so it
/// can be passed straight to Flutter's `compute()` and run on a background
/// isolate.
class MetricsCalculator {
  const MetricsCalculator._();

  /// One bin per 8-bit luma value; the histogram IS the 0-255 luma scale.
  static const int lumaBinCount = 256;

  /// Edge orientations are folded to [0, 180) degrees and binned into 90
  /// bins of 2 degrees: a line and the same line turned 180 degrees are the
  /// same line, so tilt has no direction.
  static const int angleBinCount = 90;

  static const double _angleBinWidthDegrees = 180.0 / angleBinCount;

  /// Bins either side of an orientation that still count as part of the same
  /// axis: 3 either side is 7 bins, about +/-7 degrees. Wide enough to hold
  /// the scatter of a real edge, narrow enough that a texture with no
  /// preferred direction stays directionless.
  static const int windowHalfBins = 3;

  static FrameMetrics compute(MetricsRequest request) {
    final Stopwatch stopwatch = Stopwatch()..start();
    final LumaFrame frame = request.frame;
    final Uint8List px = frame.pixels;
    final int w = frame.width;
    final int h = frame.height;
    final int n = w * h;
    if (n <= 0 || px.length < n) {
      throw ArgumentError(
        'LumaFrame ${w}x$h has ${px.length} pixels, expected $n',
      );
    }

    final int cols = request.glareGridColumns;
    final int rows = request.glareGridRows;
    if (cols < 1 || rows < 1) {
      throw ArgumentError(
        'Glare grid must be at least 1x1, got ${cols}x$rows',
      );
    }
    final int clippedLuma = request.clippedLuma;

    // --- Exposure and glare state (per-pixel) -----------------------------
    final Uint32List histogram = Uint32List(lumaBinCount);
    final Uint32List cellClipped = Uint32List(cols * rows);
    final Uint32List cellTotal = Uint32List(cols * rows);
    int sum = 0;
    int clippedCount = 0;

    // --- Focus state: variance of the 4-neighbour Laplacian --------------
    // One-pass form: variance = sumSq/n - (sum/n)^2. The MEAN of L must not
    // be used: it cancels to near zero even on sharp frames.
    double lapSum = 0;
    double lapSumSq = 0;
    int lapCount = 0;

    // --- Alignment state: orientation histogram over [0, 180) -----------
    // Each bin carries its gradient energy (for the peak and confidence)
    // and the energy-weighted direction vector at DOUBLE the angle, so the
    // reported direction is a circular mean (no 0/180 wrap artefacts) with
    // sub-bin precision: a pure sine pattern reads back its exact angle
    // instead of a bin edge.
    final List<double> binEnergy = List<double>.filled(angleBinCount, 0);
    final List<double> binVecX = List<double>.filled(angleBinCount, 0);
    final List<double> binVecY = List<double>.filled(angleBinCount, 0);
    final double thresholdSq =
        request.gradientThreshold * request.gradientThreshold;

    for (int y = 0; y < h; y++) {
      final int rowOffset = y * w;
      final bool interiorRow = y > 0 && y < h - 1;
      for (int x = 0; x < w; x++) {
        final int i = rowOffset + x;
        final int v = px[i];

        // Exposure + glare: every pixel counts.
        sum += v;
        histogram[v] += 1;
        final bool isClipped = v >= clippedLuma;
        if (isClipped) {
          clippedCount += 1;
        }
        final int cell = ((y * rows) ~/ h) * cols + (x * cols) ~/ w;
        cellTotal[cell] += 1;
        if (isClipped) {
          cellClipped[cell] += 1;
        }

        // Focus + alignment: interior pixels only (neighbourhood ops).
        if (interiorRow && x > 0 && x < w - 1) {
          final int north = px[i - w];
          final int south = px[i + w];
          final int west = px[i - 1];
          final int east = px[i + 1];

          final int lap = 4 * v - (north + south + west + east);
          lapSum += lap;
          lapSumSq += lap * lap;
          lapCount += 1;

          // Sobel 3x3 on the sampled grid.
          final int nw = px[i - w - 1];
          final int ne = px[i - w + 1];
          final int sw = px[i + w - 1];
          final int se = px[i + w + 1];
          final int gx = (ne + 2 * east + se) - (nw + 2 * west + sw);
          final int gy = (sw + 2 * south + se) - (nw + 2 * north + ne);
          final int magSq = gx * gx + gy * gy;
          if (magSq >= thresholdSq) {
            final double mag = math.sqrt(magSq.toDouble());
            double angle = math.atan2(gy, gx) * (180.0 / math.pi);
            if (angle < 0) {
              angle += 180.0; // range [0, 180)
            }
            if (angle >= 180.0) {
              angle -= 180.0; // atan2(0, -x) is exactly 180
            }
            int bin = angle ~/ _angleBinWidthDegrees;
            if (bin >= angleBinCount) {
              bin = angleBinCount - 1;
            }
            final double angle2 = angle * 2.0 * (math.pi / 180.0);
            binEnergy[bin] += mag;
            binVecX[bin] += mag * math.cos(angle2);
            binVecY[bin] += mag * math.sin(angle2);
          }
        }
      }
    }

    // --- Exposure ---------------------------------------------------------
    final double meanLuma = sum / n;
    final double p05Luma = _percentile(histogram, 0.05, n);
    final double p95Luma = _percentile(histogram, 0.95, n);
    final double clippedFraction = clippedCount / n;

    // --- Focus ------------------------------------------------------------
    double blurScore = 0;
    if (lapCount > 0) {
      final double meanL = lapSum / lapCount;
      final double variance = lapSumSq / lapCount - meanL * meanL;
      blurScore = variance > 0 ? variance : 0;
    }

    // --- Glare ------------------------------------------------------------
    final double cellFraction = request.glareHotCellFraction;
    int glareHotCells = 0;
    for (int c = 0; c < cellTotal.length; c++) {
      final int total = cellTotal[c];
      if (total > 0 && cellClipped[c] / total >= cellFraction) {
        glareHotCells += 1;
      }
    }

    // --- Alignment --------------------------------------------------------
    double tiltDegrees = 0;
    double tiltConfidence = 0;
    double totalEnergy = 0;
    int peakBin = -1;
    double peakEnergy = -1;
    for (int b = 0; b < angleBinCount; b++) {
      final double e = binEnergy[b];
      totalEnergy += e;
      if (e > peakEnergy) {
        peakEnergy = e;
        peakBin = b;
      }
    }
    if (totalEnergy > 0 && peakBin >= 0) {
      // Window around the peak: energy for the confidence, direction vectors
      // for the reading.
      double windowEnergy = 0;
      double wx = 0;
      double wy = 0;
      for (int d = -windowHalfBins; d <= windowHalfBins; d++) {
        final int b = (peakBin + d + angleBinCount) % angleBinCount;
        windowEnergy += binEnergy[b];
        wx += binVecX[b];
        wy += binVecY[b];
      }

      // Confidence counts BOTH directions of the axis: the peak plus the
      // window turned a half turn (45 bins in this histogram). A rectilinear
      // surface - joints running one way, mortar lines the other - is one
      // confident axis, not two perpendicular families that each look like
      // only part of the energy. The mirror is added to the confidence only,
      // never to wx/wy: at double angle the mirror points the other way and
      // would cancel the reading it is meant to support.
      double axisEnergy = windowEnergy;
      final int mirrorBin = peakBin + angleBinCount ~/ 2;
      for (int d = -windowHalfBins; d <= windowHalfBins; d++) {
        final int b = (mirrorBin + d + angleBinCount) % angleBinCount;
        axisEnergy += binEnergy[b];
      }
      tiltConfidence = (axisEnergy / totalEnergy).clamp(0.0, 1.0).toDouble();

      // Circular mean direction over the peak window, at double angle, then
      // halved back: atan2 gives (-180, 180], halved into (-90, 90]. This
      // reads the angles INSIDE the bins, weighted by energy, so a level
      // pattern reads 0.00 rather than the 1.0 that the centre of the bin it
      // happens to land in would claim.
      double meanAngle = math.atan2(wy, wx) * 0.5 * (180.0 / math.pi);
      if (meanAngle < 0) {
        meanAngle += 180.0;
      }
      tiltDegrees = _foldToNearestAxis(meanAngle);
    }

    stopwatch.stop();
    return FrameMetrics(
      meanLuma: meanLuma,
      p05Luma: p05Luma,
      p95Luma: p95Luma,
      clippedFraction: clippedFraction,
      glareHotCells: glareHotCells,
      blurScore: blurScore,
      tiltDegrees: tiltDegrees,
      tiltConfidence: tiltConfidence,
      pixelCount: n,
      analysisMillis: stopwatch.elapsedMicroseconds ~/ 1000,
    );
  }

  /// Percentile by walking the cumulative histogram with linear interpolation
  /// inside the bin the target lands in. Returns a value in [0, 255].
  static double _percentile(Uint32List histogram, double p, int n) {
    final double target = p * n;
    int cumulative = 0;
    for (int v = 0; v < lumaBinCount; v++) {
      final int count = histogram[v];
      if (count > 0 && cumulative + count >= target) {
        final double fraction = (target - cumulative) / count;
        return (v + fraction).clamp(0.0, 255.0).toDouble();
      }
      cumulative += count;
    }
    return 255.0;
  }

  /// Folds a line orientation in [0, 180) onto the nearest frame axis
  /// (0, 90 or 180 degrees) as a signed tilt in [-45, 45]. Tilt has no
  /// direction: a line and the same line turned 180 degrees are the same
  /// line.
  static double _foldToNearestAxis(double angleDegrees) {
    if (angleDegrees >= 135.0) {
      return angleDegrees - 180.0;
    }
    if (angleDegrees >= 45.0) {
      return angleDegrees - 90.0;
    }
    return angleDegrees;
  }
}
