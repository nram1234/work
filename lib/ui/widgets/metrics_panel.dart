import 'package:flutter/material.dart';

import '../../models/frame_metrics.dart';
import '../../models/quality_issue.dart';

/// Live numbers, for tuning.
///
/// This panel exists so the thresholds in `QualityConfig` can be calibrated
/// on a real device: it shows exactly what the evaluator looks at, in the
/// same units the limits are written in.
class MetricsPanel extends StatelessWidget {
  const MetricsPanel({
    super.key,
    required this.report,
    required this.framesAnalysed,
    required this.analysesPerSecond,
  });

  final FrameQualityReport report;

  /// Total analyses delivered since the screen opened.
  final int framesAnalysed;

  /// Analyses per second over the session - the number that says whether the
  /// device keeps up with the stream.
  final double analysesPerSecond;

  static const String _dash = '-';

  @override
  Widget build(BuildContext context) {
    final FrameMetrics? m = report.metrics;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _value('Luma', _fixed(m?.meanLuma, 1))),
              Expanded(child: _value('p05', _fixed(m?.p05Luma, 1))),
              Expanded(child: _value('Blur', _fixed(m?.blurScore, 0))),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(child: _value('Align', _align(m))),
              Expanded(child: _value('Clip', _clip(m))),
              // Keeps Align and Clip in the same columns as Luma and p05.
              const Expanded(child: SizedBox.shrink()),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _statsLine(m),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _value(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label,
            style: const TextStyle(color: Colors.white54, fontSize: 10)),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  /// `pixel count, analysis milliseconds, frames analysed, analyses/second`.
  String _statsLine(FrameMetrics? m) {
    if (m == null) {
      return '$_dash px  $_dash ms  0 frames  0.0/s';
    }
    return '${m.pixelCount} px  ${m.analysisMillis} ms  '
        '$framesAnalysed frames  ${analysesPerSecond.toStringAsFixed(1)}/s';
  }

  String _fixed(double? value, int decimals) {
    return value == null ? _dash : value.toStringAsFixed(decimals);
  }

  String _align(FrameMetrics? m) {
    if (m == null) {
      return _dash;
    }
    return '${m.tiltDegrees.toStringAsFixed(1)}°';
  }

  String _clip(FrameMetrics? m) {
    if (m == null) {
      return _dash;
    }
    return '${(m.clippedFraction * 100).toStringAsFixed(2)}%';
  }
}
