// Widget logic for the banner, chips and shutter - pure pumping, no
// device. Reports are constructed directly; the displayed (stabilised)
// issue set is what these widgets read.
//
// The material import carries the same pre-existing deprecation info as
// every lib/ file on this SDK (material.dart deprecated in favour of
// package:material_ui); the project does not migrate Material, so the
// info is suppressed here exactly as it is tolerated in lib/.
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/models/frame_metrics.dart';
import 'package:frame_guard/models/quality_issue.dart';
import 'package:frame_guard/ui/widgets/capture_button.dart';
import 'package:frame_guard/ui/widgets/issue_chips.dart';
import 'package:frame_guard/ui/widgets/quality_banner.dart';
import 'package:frame_guard/vision/quality_evaluator.dart';

FrameMetrics metrics() {
  return const FrameMetrics(
    meanLuma: 128,
    p05Luma: 60,
    p95Luma: 200,
    clippedFraction: 0,
    glareHotCells: 0,
    blurScore: 500,
    tiltDegrees: 0,
    tiltConfidence: 0.9,
    pixelCount: 120 * 120,
  );
}

FrameQualityReport reportWith({
  bool withMetrics = true,
  List<QualityIssue> displayedIssues = const <QualityIssue>[],
  int goodRun = 0,
}) {
  return FrameQualityReport(
    metrics: withMetrics ? metrics() : null,
    issues: const <QualityIssue>[],
    displayedIssues: displayedIssues,
    goodRun: goodRun,
    requiredGoodRun: 3,
  );
}

Future<void> pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void main() {
  group('QualityBanner', () {
    testWidgets('shows the worst displayed issue', (WidgetTester tester) async {
      await pump(
        tester,
        QualityBanner(
          report: reportWith(
            displayedIssues: <QualityIssue>[
              const QualityIssue(
                kind: QualityIssueKind.blurred,
                message: QualityEvaluator.msgBlurred,
                severity: 0.4,
              ),
              const QualityIssue(
                kind: QualityIssueKind.tooDark,
                message: QualityEvaluator.msgTooDark,
                severity: 0.9,
              ),
            ],
          ),
        ),
      );
      expect(find.text(QualityEvaluator.msgTooDark), findsOneWidget);
      expect(find.text(QualityEvaluator.msgBlurred), findsNothing);
    });

    testWidgets('shows Ready when the shutter is open', (
      WidgetTester tester,
    ) async {
      await pump(tester, QualityBanner(report: reportWith(goodRun: 3)));
      expect(find.text(QualityBanner.msgReady), findsOneWidget);
    });

    testWidgets('shows Hold still n of 3 while the run builds', (
      WidgetTester tester,
    ) async {
      await pump(tester, QualityBanner(report: reportWith(goodRun: 1)));
      expect(
        find.text('${QualityBanner.msgHoldStillPrefix}1 of 3'),
        findsOneWidget,
      );
    });
  });

  group('IssueChips', () {
    testWidgets('dashes before the first metrics', (WidgetTester tester) async {
      await pump(tester, IssueChips(report: reportWith(withMetrics: false)));
      expect(find.text('–'), findsNWidgets(4));
      expect(find.text('✓'), findsNothing);
    });

    testWidgets('fails only the chip whose kind is displayed', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        IssueChips(
          report: reportWith(
            displayedIssues: <QualityIssue>[
              const QualityIssue(
                kind: QualityIssueKind.tooDark,
                message: QualityEvaluator.msgTooDark,
                severity: 0.5,
              ),
            ],
          ),
        ),
      );
      expect(find.text('!'), findsOneWidget); // Light
      expect(find.text('✓'), findsNWidgets(3));
    });

    testWidgets('passes every chip when nothing is displayed', (
      WidgetTester tester,
    ) async {
      await pump(tester, IssueChips(report: reportWith()));
      expect(find.text('✓'), findsNWidgets(4));
      expect(find.text('!'), findsNothing);
    });
  });

  group('CaptureButton', () {
    testWidgets('is inert and dimmed until canCapture', (
      WidgetTester tester,
    ) async {
      int taps = 0;
      await pump(
        tester,
        Center(
          child: CaptureButton(
            enabled: false,
            busy: false,
            onPressed: () => taps++,
          ),
        ),
      );

      await tester.tap(find.byType(CaptureButton));
      await tester.pump();
      expect(taps, 0);
      final AnimatedOpacity opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(opacity.opacity, 0.35);
    });

    testWidgets('taps through when enabled', (WidgetTester tester) async {
      int taps = 0;
      await pump(
        tester,
        Center(
          child: CaptureButton(
            enabled: true,
            busy: false,
            onPressed: () => taps++,
          ),
        ),
      );

      await tester.tap(find.byType(CaptureButton));
      await tester.pump();
      expect(taps, 1);
      final AnimatedOpacity opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(opacity.opacity, 1.0);
    });
  });
}
