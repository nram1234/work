import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../config/quality_config.dart';
import '../models/frame_metrics.dart';
import '../models/luma_frame.dart';
import '../models/quality_issue.dart';
import '../vision/luma_extractor.dart';
import '../vision/metrics_calculator.dart';
import '../vision/quality_evaluator.dart';

/// Sits between the camera's image stream and the UI.
///
/// Contract of [analyse], in order:
///  1. return immediately if disposed or already analysing (`_busy`);
///  2. return if less than `minAnalysisIntervalMs` since the last run - the
///     stream is faster than we need, and a slow analysis must never queue
///     up behind itself;
///  3. extract the luma plane synchronously, before any `await`, so the
///     camera buffer cannot be interleaved with another frame;
///  4. `await compute(...)` - the maths runs on a background isolate;
///  5. update the gate back on the UI isolate;
///  6. hand the report to the caller.
///
/// The body is wrapped in a catch that `debugPrint`s: one bad frame may
/// cost a reading, but it can never freeze or kill the preview stream.
/// `_busy` is cleared in `finally`.
class FrameAnalyzer {
  FrameAnalyzer({this.config = QualityConfig.standard})
    : _gate = QualityGate(config: config),
      // Negative so the very first frame passes the interval check: the
      // clock starts at 0 and 0 - (-interval) >= interval.
      _lastRunMs = -config.minAnalysisIntervalMs;

  final QualityConfig config;
  final QualityGate _gate;

  bool _disposed = false;
  bool _busy = false;

  int _lastRunMs;
  final Stopwatch _clock = Stopwatch()..start();

  /// The most recent report, including the initial "no metrics yet" one.
  FrameQualityReport get report => _gate.report;

  /// Clears the consecutive-good run - called after every capture so the
  /// next photo has to earn the unlock again.
  void resetGate() => _gate.reset();

  /// Stops all further work. A frame already in flight re-checks this on
  /// return and stays silent, so no report arrives after disposal.
  void dispose() {
    _disposed = true;
  }

  /// Analyses one streamed frame and delivers the resulting report.
  Future<void> analyse(
    CameraImage image,
    void Function(FrameQualityReport report) onReport,
  ) async {
    if (_disposed || _busy) {
      return;
    }
    final int nowMs = _clock.elapsedMilliseconds;
    if (nowMs - _lastRunMs < config.minAnalysisIntervalMs) {
      return;
    }
    _lastRunMs = nowMs;
    _busy = true;
    try {
      final LumaFrame frame = LumaExtractor.extract(
        image,
        step: config.analysisSampleStep,
      );
      // Timing lives here, around the compute call, not inside the
      // measurement: wall-clock cost is a property of the run, not of
      // the frame, so FrameMetrics stays a pure measurement.
      final Stopwatch stopwatch = Stopwatch()..start();
      final FrameMetrics metrics = await compute<MetricsRequest, FrameMetrics>(
        MetricsCalculator.compute,
        MetricsRequest.fromConfig(frame, config),
      );
      stopwatch.stop();
      if (_disposed) {
        return;
      }
      final FrameQualityReport report = _gate.update(
        metrics,
        analysisMillis: stopwatch.elapsedMilliseconds,
      );
      onReport(report);
    } catch (error, stackTrace) {
      debugPrint('FrameGuard: frame analysis failed: $error\n$stackTrace');
    } finally {
      _busy = false;
    }
  }
}
