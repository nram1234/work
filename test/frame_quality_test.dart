// Unit tests for FrameGuard's measurement, evaluation and gating.
// No phone, no camera: every frame here is a 240x240 Uint8List this file
// makes itself, measured through the real path (synthetic CameraImage ->
// LumaExtractor at the app's sample step -> MetricsCalculator).
//
// Tilt patterns are smooth sine gradients on purpose. Hard black/white
// stripes alias into axis-aligned staircase edges, and the gradient
// histogram would then read the staircase (0 or 90 degrees) instead of the
// rotation - a test bug that looks like a maths bug.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/config/quality_config.dart';
import 'package:frame_guard/models/frame_metrics.dart';
import 'package:frame_guard/models/luma_frame.dart';
import 'package:frame_guard/models/quality_issue.dart';
import 'package:frame_guard/vision/luma_extractor.dart';
import 'package:frame_guard/vision/metrics_calculator.dart';
import 'package:frame_guard/vision/quality_evaluator.dart';

import 'support/synthetic_camera.dart';

void main() {
  final QualityConfig config = QualityConfig.standard;

  // ---------------------------------------------------------------- 1, 2
  group('brightness', () {
    test('a mid-grey frame reports its own mean luma', () {
      final FrameMetrics m = measure(flat(128));
      expect(m.meanLuma, closeTo(128.0, 0.01));
    });

    test('a dark frame is measured as dark, not as flat grey', () {
      final FrameMetrics m = measure(flat(18));
      expect(m.meanLuma, closeTo(18.0, 0.01));
      expect(m.meanLuma, lessThan(config.minMeanLuma));
      expect(m.p05Luma, closeTo(18.0, 0.5));
    });
  });

  // ------------------------------------------------------------- 3, 4
  group('focus', () {
    test('at the shipped sample step the separation is real - and the '
        'provisional threshold sits below the blurred score', () {
      // Measured through the real path at the app's own step
      // (extract at QualityConfig.analysisSampleStep, then compute):
      // sharp checkerboard ~28738, box-blurred (radius 5) copy ~128.2.
      // At step 1 the same blurred frame scored ~17.7 - which is how a
      // threshold of 90 looked safe in tests that never ran at step 2.
      final FrameMetrics sharp = measure(checkerboard(8, 60, 200));
      final FrameMetrics blurred = measure(
        boxBlur(checkerboard(8, 60, 200), 5),
      );

      expect(config.analysisSampleStep, config.blurCalibrationSampleStep);
      expect(sharp.blurScore, greaterThan(10000)); // tens of thousands
      expect(blurred.blurScore, closeTo(128.2, 1.0));
      expect(sharp.blurScore, greaterThan(blurred.blurScore * 10));

      // The honest relationship: the provisional minBlurScore (90) does
      // NOT reject a step-2 blurred frame (128.2 > 90). The threshold is
      // uncalibrated until the device procedure in quality_config.dart
      // is run; this test must not be "fixed" by moving the threshold.
      expect(config.minBlurScore, lessThan(blurred.blurScore));
      expect(
        QualityEvaluator(
          config: config,
        ).evaluate(blurred).map((QualityIssue i) => i.kind),
        isNot(contains(QualityIssueKind.blurred)),
        reason: 'provisional threshold passes the synthetic blurred frame',
      );
    });

    test('a config whose steps disagree is refused', () {
      expect(
        () =>
            QualityConfig(analysisSampleStep: 1, blurCalibrationSampleStep: 2),
        throwsAssertionError,
      );
    });

    test('a uniform frame has no Laplacian energy at all', () {
      final FrameMetrics m = measure(flat(128));
      expect(m.blurScore, 0);
    });
  });

  // ------------------------------------------------------------- 5, 6, 7
  group('tilt', () {
    test('horizontal stripes read as level', () {
      final FrameMetrics m = measure(sineStripes(90));
      expect(m.tiltDegrees.abs(), lessThan(1.0));
      expect(m.tiltConfidence, greaterThanOrEqualTo(config.minTiltConfidence));
    });

    test('stripes turned 7 degrees read as about 7 degrees', () {
      final FrameMetrics m = measure(sineStripes(7));
      expect(m.tiltDegrees, closeTo(7.0, 1.0));
      expect(m.tiltConfidence, greaterThanOrEqualTo(config.minTiltConfidence));
    });

    test('a frame with no edges cannot support a tilt reading', () {
      final FrameMetrics m = measure(flat(128));
      expect(m.tiltConfidence, lessThan(config.minTiltConfidence));
    });
  });

  // ------------------------------------------------------------- 8, 9
  group('glare', () {
    test('a blown-out spot on a darker frame makes hot cells', () {
      final FrameMetrics m = measure(hotSpots());
      expect(m.glareHotCells, greaterThanOrEqualTo(config.minGlareHotCells));
      // Stays under the washed-out budget, so this is really glare and not
      // an all-over blown frame.
      expect(m.clippedFraction, lessThan(config.maxClippedFraction));
      final List<QualityIssue> issues = evaluate(m);
      expect(
        issues.any((QualityIssue i) => i.kind == QualityIssueKind.glare),
        isTrue,
      );
    });

    test('a slightly bright but even frame has no hot cells', () {
      final FrameMetrics m = measure(flat(235));
      expect(m.glareHotCells, 0);
      expect(m.clippedFraction, 0);
    });
  });

  // ---------------------------------------------------------- 10, 11, 12, 13
  group('evaluator', () {
    test('a dark frame is blocked for exposure', () {
      final List<QualityIssue> issues = evaluate(
        goodMetrics(meanLuma: 20, p05Luma: 10),
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, QualityIssueKind.tooDark);
      expect(issues.single.message, 'Too dark - move closer to the light');
      expect(issues.single.severity, greaterThan(0));
    });

    test('a flat frame is blocked for focus and for unknown tilt', () {
      final List<QualityIssue> issues = evaluate(measure(flat(128)));
      final List<QualityIssueKind> kinds = issues
          .map((QualityIssue i) => i.kind)
          .toList();
      expect(kinds, contains(QualityIssueKind.blurred));
      expect(kinds, contains(QualityIssueKind.tiltUnknown));
    });

    test('a sharp, level, well-lit frame passes every check', () {
      final List<QualityIssue> issues = evaluate(
        measure(checkerboard(8, 60, 200)),
      );
      expect(issues, isEmpty);
    });

    test('a frame seven degrees off is blocked for tilt', () {
      final List<QualityIssue> issues = evaluate(
        goodMetrics(tiltDegrees: 7.0, tiltConfidence: 0.9),
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, QualityIssueKind.tilted);
      expect(
        issues.single.message,
        'Tilted - line the edge of the surface up with the frame',
      );
    });

    test('crushed shadows are suppressed when the frame is overall too '
        'dark, and appear when it is not', () {
      // Overall too dark: the darkness sentence is the fix-first advice,
      // the shadow complaint must not also appear (same kind, other
      // message - the message is what distinguishes them).
      final List<QualityIssue> dark = evaluate(
        goodMetrics(meanLuma: 20, p05Luma: 5),
      );
      expect(
        dark.any(
          (QualityIssue i) => i.message == QualityEvaluator.msgShadowsCrushed,
        ),
        isFalse,
      );
      expect(
        dark.any((QualityIssue i) => i.message == QualityEvaluator.msgTooDark),
        isTrue,
      );

      // Well-lit overall, crushed p05: the shadows complaint appears.
      final List<QualityIssue> shadowsOnly = evaluate(
        goodMetrics(meanLuma: 128, p05Luma: 5),
      );
      expect(shadowsOnly, hasLength(1));
      expect(shadowsOnly.single.message, QualityEvaluator.msgShadowsCrushed);
    });

    test('glare is suppressed when the frame is washed out, and appears '
        'when it is not', () {
      // Washed out + hot cells: only washedOut may be reported.
      final List<QualityIssue> washed = evaluate(
        goodMetrics(clippedFraction: 0.5, glareHotCells: 10),
      );
      expect(
        washed.any((QualityIssue i) => i.kind == QualityIssueKind.washedOut),
        isTrue,
      );
      expect(
        washed.any((QualityIssue i) => i.kind == QualityIssueKind.glare),
        isFalse,
      );

      // Hot cells without washing out: glare appears.
      final List<QualityIssue> glare = evaluate(
        goodMetrics(clippedFraction: 0.001, glareHotCells: 10),
      );
      expect(
        glare.any((QualityIssue i) => i.kind == QualityIssueKind.glare),
        isTrue,
      );
      expect(
        glare.any((QualityIssue i) => i.kind == QualityIssueKind.washedOut),
        isFalse,
      );
    });
  });

  // ------------------------------------------------------------- 14, 15
  group('gate', () {
    test('capture unlocks only after a run of good frames', () {
      final QualityGate gate = QualityGate(config: config);
      final FrameMetrics good = goodMetrics();

      gate.update(good);
      expect(gate.goodRun, 1);
      expect(gate.report.canCapture, isFalse);

      gate.update(good);
      expect(gate.goodRun, 2);
      expect(gate.report.canCapture, isFalse);

      gate.update(good);
      expect(gate.goodRun, 3);
      expect(gate.report.canCapture, isTrue);

      // One bad frame anywhere in the run breaks it.
      gate.update(goodMetrics(meanLuma: 10));
      expect(gate.goodRun, 0);
      expect(gate.report.canCapture, isFalse);
    });

    test('a capture resets the run', () {
      final QualityGate gate = QualityGate(config: config);
      final FrameMetrics good = goodMetrics();

      gate.update(good);
      gate.update(good);
      gate.update(good);
      expect(gate.report.canCapture, isTrue);

      gate.reset(); // what happens after every capture
      expect(gate.goodRun, 0);
      expect(gate.report.canCapture, isFalse);

      // The next photo has to earn the unlock again.
      gate.update(good);
      expect(gate.report.canCapture, isFalse);
    });
  });

  // ------------------------------------------------- displayed stabiliser
  group('displayed issues', () {
    final FrameMetrics good = goodMetrics();
    final FrameMetrics dark = goodMetrics(meanLuma: 10, p05Luma: 10);

    test('an issue is displayed only after the appear count', () {
      final QualityGate gate = QualityGate(config: config);

      gate.update(dark);
      expect(gate.report.displayedIssues, isEmpty);
      expect(gate.report.worstDisplayedIssue, isNull);
      // The gate is instantaneous even while the display holds back.
      expect(gate.report.canCapture, isFalse);

      gate.update(dark);
      expect(gate.report.displayedIssues, isEmpty);

      gate.update(dark);
      expect(
        gate.report.displayedIssues.map((QualityIssue i) => i.kind),
        contains(QualityIssueKind.tooDark),
      );
      expect(gate.report.worstDisplayedIssue!.kind, QualityIssueKind.tooDark);
    });

    test('a displayed issue clears only after the clear count', () {
      final QualityGate gate = QualityGate(config: config);
      gate.update(dark);
      gate.update(dark);
      gate.update(dark);
      expect(gate.report.displayedIssues, isNotEmpty);

      gate.update(good);
      expect(gate.report.displayedIssues, isNotEmpty);
      gate.update(good);
      expect(gate.report.displayedIssues, isNotEmpty);

      gate.update(good);
      expect(gate.report.displayedIssues, isEmpty);
    });

    test('the worst of the held set is the displayed one', () {
      final QualityGate gate = QualityGate(config: config);
      // tooDark severity (55-10)/55 ~ 0.82 beats tilted at 20 degrees
      // (20-3)/(45-3) ~ 0.40 while both are held.
      final FrameMetrics both = goodMetrics(
        meanLuma: 10,
        tiltDegrees: 20,
        tiltConfidence: 0.9,
      );
      gate.update(both);
      gate.update(both);
      gate.update(both);
      expect(gate.report.displayedIssues, hasLength(2));
      expect(gate.report.worstDisplayedIssue!.kind, QualityIssueKind.tooDark);

      // A later, worse tilt takes the banner over while tooDark is still
      // being held through its clear streak.
      final FrameMetrics worseTilt = goodMetrics(
        tiltDegrees: 44,
        tiltConfidence: 0.9,
      );
      gate.update(worseTilt);
      expect(gate.report.worstDisplayedIssue!.kind, QualityIssueKind.tilted);
    });

    test('one bad frame among good ones never shows', () {
      final QualityGate gate = QualityGate(config: config);
      gate.update(good);
      gate.update(good);
      gate.update(dark);
      expect(gate.report.displayedIssues, isEmpty);
      gate.update(good);
      expect(gate.report.displayedIssues, isEmpty);
      gate.update(good);
      expect(gate.report.displayedIssues, isEmpty);
      // ... but the bad frame still broke the instantaneous run.
      expect(gate.goodRun, 2);
      expect(gate.report.canCapture, isFalse);
    });

    test('reset forgets the displayed set', () {
      final QualityGate gate = QualityGate(config: config);
      gate.update(dark);
      gate.update(dark);
      gate.update(dark);
      expect(gate.report.displayedIssues, isNotEmpty);

      gate.reset();
      expect(gate.report.displayedIssues, isEmpty);
      expect(gate.report.worstDisplayedIssue, isNull);
    });
  });
}

// ---------------------------------------------------------------- helpers

/// Measures a full-resolution synthetic frame through the real app path:
/// wrap it as a yuv420 camera image, extract at the ONE shared step
/// (`QualityConfig.analysisSampleStep` - the same value the service
/// uses, so a test cannot quietly measure at a different step), then run
/// the maths. Calling `MetricsCalculator.compute` directly on a
/// hand-made [LumaFrame] is no longer done anywhere in this file.
FrameMetrics measure(LumaFrame fullResolutionFrame) {
  final QualityConfig config = QualityConfig.standard;
  final LumaFrame sampled = LumaExtractor.extract(
    syntheticYuv420(
      bytes: fullResolutionFrame.pixels,
      width: fullResolutionFrame.width,
      height: fullResolutionFrame.height,
    ),
    step: config.analysisSampleStep,
  );
  return MetricsCalculator.compute(MetricsRequest.fromConfig(sampled, config));
}

List<QualityIssue> evaluate(FrameMetrics metrics) {
  return QualityEvaluator(config: QualityConfig.standard).evaluate(metrics);
}

/// Metrics that pass every check, with any single field overridable so the
/// evaluator tests can move exactly one thing out of range.
FrameMetrics goodMetrics({
  double meanLuma = 128,
  double p05Luma = 60,
  double clippedFraction = 0,
  int glareHotCells = 0,
  double tiltDegrees = 0,
  double tiltConfidence = 0.9,
}) {
  return FrameMetrics(
    meanLuma: meanLuma,
    p05Luma: p05Luma,
    p95Luma: 200,
    clippedFraction: clippedFraction,
    glareHotCells: glareHotCells,
    blurScore: 500,
    tiltDegrees: tiltDegrees,
    tiltConfidence: tiltConfidence,
    pixelCount: 240 * 240,
  );
}

const int width = 240;
const int height = 240;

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

/// Uniform box blur with clamped edges: sharp steps become linear ramps,
/// which is what a defocused or moving camera produces.
LumaFrame boxBlur(LumaFrame src, int radius) {
  final int w = src.width;
  final int h = src.height;
  final Uint8List tmp = Uint8List(w * h);
  final Uint8List out = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      for (int d = -radius; d <= radius; d++) {
        final int sx = (x + d).clamp(0, w - 1).toInt();
        sum += src.pixels[y * w + sx];
      }
      tmp[y * w + x] = (sum / (2 * radius + 1)).round();
    }
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      for (int d = -radius; d <= radius; d++) {
        final int sy = (y + d).clamp(0, h - 1).toInt();
        sum += tmp[sy * w + x];
      }
      out[y * w + x] = (sum / (2 * radius + 1)).round();
    }
  }
  return LumaFrame(width: w, height: h, pixels: out);
}

/// Smooth sine stripes with gradient direction [degrees] from the x axis.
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

/// A slightly bright frame with two fully clipped discs, each inside one
/// glare-grid cell: about 44% of two cells hot, about 1.8% of the frame
/// clipped - enough for glare, below the 2% washed-out budget.
LumaFrame hotSpots() {
  final Uint8List px = Uint8List(width * height);
  for (int i = 0; i < px.length; i++) {
    px[i] = 100;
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
