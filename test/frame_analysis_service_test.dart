// FrameAnalyzer: throttle, skip-while-busy, dispose silence, and bad
// frame containment - all through the real extract+compute path, no
// device (synthetic CameraImages at the shipped sample step).
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/config/quality_config.dart';
import 'package:frame_guard/models/quality_issue.dart';
import 'package:frame_guard/services/frame_analysis_service.dart';

import 'support/synthetic_camera.dart';

CameraImage flatImage(int value, {int size = 64}) {
  return syntheticYuv420(
    bytes: Uint8List.fromList(List<int>.filled(size * size, value)),
    width: size,
    height: size,
  );
}

void main() {
  group('FrameAnalyzer', () {
    test('delivers a report for a good frame', () async {
      final FrameAnalyzer analyzer = FrameAnalyzer();
      final List<FrameQualityReport> reports = <FrameQualityReport>[];

      await analyzer.analyse(flatImage(128), reports.add);

      expect(reports, hasLength(1));
      expect(reports.single.metrics?.meanLuma, closeTo(128, 0.01));
      // Timing is carried on the report now, never on the metrics.
      expect(reports.single.analysisMillis, isNotNull);
      analyzer.dispose();
    });

    test('throttles frames inside the analysis interval', () async {
      final FrameAnalyzer analyzer = FrameAnalyzer(
        config: QualityConfig.standard.copyWith(minAnalysisIntervalMs: 100000),
      );
      final List<FrameQualityReport> reports = <FrameQualityReport>[];

      await analyzer.analyse(flatImage(128), reports.add);
      await analyzer.analyse(flatImage(200), reports.add);

      expect(reports, hasLength(1));
      expect(reports.single.metrics?.meanLuma, closeTo(128, 0.01));
      analyzer.dispose();
    });

    test('skips a frame that arrives while busy', () async {
      final FrameAnalyzer analyzer = FrameAnalyzer(
        config: QualityConfig.standard.copyWith(minAnalysisIntervalMs: 0),
      );
      final List<FrameQualityReport> reports = <FrameQualityReport>[];

      // Not awaited: the first analysis is in flight (busy) when the
      // second arrives, so the second must be dropped, not queued.
      final Future<void> first = analyzer.analyse(flatImage(128), reports.add);
      await analyzer.analyse(flatImage(200), reports.add);
      await first;

      expect(reports, hasLength(1));
      expect(reports.single.metrics?.meanLuma, closeTo(128, 0.01));
      analyzer.dispose();
    });

    test('stays silent after dispose, before and during analysis', () async {
      final FrameAnalyzer analyzer = FrameAnalyzer(
        config: QualityConfig.standard.copyWith(minAnalysisIntervalMs: 0),
      );
      final List<FrameQualityReport> reports = <FrameQualityReport>[];

      // Disposed before the call.
      analyzer.dispose();
      await analyzer.analyse(flatImage(128), reports.add);
      expect(reports, isEmpty);

      // Disposed while a frame is in flight: no report may arrive.
      final FrameAnalyzer midFlight = FrameAnalyzer(
        config: QualityConfig.standard.copyWith(minAnalysisIntervalMs: 0),
      );
      final Future<void> pending = midFlight.analyse(
        flatImage(128),
        reports.add,
      );
      midFlight.dispose();
      await pending;
      expect(reports, isEmpty);
    });

    test('a bad frame costs a reading, not the stream', () async {
      final FrameAnalyzer analyzer = FrameAnalyzer(
        config: QualityConfig.standard.copyWith(minAnalysisIntervalMs: 0),
      );
      final List<FrameQualityReport> reports = <FrameQualityReport>[];

      // Unsupported format: extract throws inside analyse; the caller
      // must see no throw and no report.
      await analyzer.analyse(
        syntheticImage(
          group: ImageFormatGroup.nv21,
          raw: 17,
          bytes: Uint8List(64 * 64),
          width: 64,
          height: 64,
        ),
        reports.add,
      );
      expect(reports, isEmpty);

      // And the analyser is not wedged: the next good frame reports.
      await analyzer.analyse(flatImage(128), reports.add);
      expect(reports, hasLength(1));
      analyzer.dispose();
    });
  });
}
