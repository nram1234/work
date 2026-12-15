import '../config/quality_config.dart';
import '../models/frame_metrics.dart';
import '../models/quality_issue.dart';

/// Turns measured numbers into user-facing issues.
///
/// Severity for every check is `(measured - limit) / range`, clamped to
/// [0, 1]: 0 means just outside the limit, 1 means as far outside as the
/// check's scale goes. Two checks are suppressed when a louder problem already
/// explains the frame - crushed shadows only when the frame is not overall
/// too dark, glare only when the frame is not washed out - so the banner
/// never shows a symptom twice.
class QualityEvaluator {
  QualityEvaluator({this.config = QualityConfig.standard});

  final QualityConfig config;

  /// The eight user-facing sentences, verbatim. `tooDark` has two: one for
  /// overall darkness, one for crushed shadows.
  static const String msgTooDark = 'Too dark - move closer to the light';
  static const String msgShadowsCrushed =
      'Shadows are crushed - add light from the side';
  static const String msgTooBright = 'Too bright - step back from the light';
  static const String msgWashedOut =
      'Washed out - reduce the light or shade the surface';
  static const String msgGlare =
      'Glare - tilt the phone a few degrees to move the hotspot';
  static const String msgBlurred =
      'Blurred - hold still and let the camera settle';
  static const String msgTilted =
      'Tilted - line the edge of the surface up with the frame';
  static const String msgTiltUnknown =
      'Cannot judge alignment - fill the frame with the surface';

  /// All problems with [metrics], worst-agnostic (use
  /// `FrameQualityReport.worstIssue` for the single sentence to show).
  List<QualityIssue> evaluate(FrameMetrics metrics) {
    final QualityConfig c = config;
    final List<QualityIssue> issues = <QualityIssue>[];

    // Exposure: overall darkness and brightness.
    final bool meanTooDark = metrics.meanLuma < c.minMeanLuma;
    if (meanTooDark) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.tooDark,
          message: msgTooDark,
          severity: _belowSeverity(
            metrics.meanLuma,
            c.minMeanLuma,
            c.minMeanLuma,
          ),
        ),
      );
    }
    if (metrics.meanLuma > c.maxMeanLuma) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.tooBright,
          message: msgTooBright,
          severity: _aboveSeverity(
            metrics.meanLuma,
            c.maxMeanLuma,
            lumaMaxValue - c.maxMeanLuma,
          ),
        ),
      );
    }

    // Shadow detail: only worth mentioning when the frame is not, as a
    // whole, too dark (then darkness is already the sentence to fix first).
    if (!meanTooDark && metrics.p05Luma < c.minP05Luma) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.tooDark,
          message: msgShadowsCrushed,
          severity: _belowSeverity(metrics.p05Luma, c.minP05Luma, c.minP05Luma),
        ),
      );
    }

    // Washed out: too much of the frame clipped.
    final bool washedOut = metrics.clippedFraction > c.maxClippedFraction;
    if (washedOut) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.washedOut,
          message: msgWashedOut,
          severity: _aboveSeverity(
            metrics.clippedFraction,
            c.maxClippedFraction,
            1.0 - c.maxClippedFraction,
          ),
        ),
      );
    }

    // Glare: whole grid cells blown out. Suppressed when already washed
    // out - a blown-out background already says so, and glare would be the
    // same complaint in fancier words.
    final int totalCells = c.glareGridColumns * c.glareGridRows;
    if (!washedOut && metrics.glareHotCells >= c.minGlareHotCells) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.glare,
          message: msgGlare,
          severity: _aboveSeverity(
            metrics.glareHotCells.toDouble(),
            c.minGlareHotCells.toDouble(),
            (totalCells - c.minGlareHotCells).toDouble(),
          ),
        ),
      );
    }

    // Focus.
    if (metrics.blurScore < c.minBlurScore) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.blurred,
          message: msgBlurred,
          severity: _belowSeverity(
            metrics.blurScore,
            c.minBlurScore,
            c.minBlurScore,
          ),
        ),
      );
    }

    // Alignment: honest about not knowing when there are no edges to judge,
    // and then never also claims the frame is tilted - a reading nobody can
    // trust must not accuse the user of being crooked.
    if (metrics.tiltConfidence < c.minTiltConfidence) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.tiltUnknown,
          message: msgTiltUnknown,
          severity: _belowSeverity(
            metrics.tiltConfidence,
            c.minTiltConfidence,
            c.minTiltConfidence,
          ),
        ),
      );
    } else if (metrics.tiltDegrees.abs() > c.maxTiltDegrees) {
      issues.add(
        QualityIssue(
          kind: QualityIssueKind.tilted,
          message: msgTilted,
          severity: _aboveSeverity(
            metrics.tiltDegrees.abs(),
            c.maxTiltDegrees,
            c.tiltSeverityFullScaleDegrees - c.maxTiltDegrees,
          ),
        ),
      );
    }

    return issues;
  }
}

/// `(limit - measured) / range` for checks where being below the limit is
/// the failure (dark, crushed, blurred, low confidence). `range <= 0` is a
/// degenerate config; treat the frame as maximally bad rather than divide
/// by zero.
double _belowSeverity(double measured, double limit, double range) {
  if (range <= 0) {
    return 1.0;
  }
  return ((limit - measured) / range).clamp(0.0, 1.0).toDouble();
}

/// `(measured - limit) / range` for checks where being above the limit is
/// the failure (bright, washed out, glare, tilt).
double _aboveSeverity(double measured, double limit, double range) {
  if (range <= 0) {
    return 1.0;
  }
  return ((measured - limit) / range).clamp(0.0, 1.0).toDouble();
}

/// A reading-counted stabiliser for the *displayed* issues.
///
/// The banner and the chips are rebuilt from every reading (up to ~6.7 per
/// second), so showing the instantaneous issue set makes the sentence and
/// the chips change on almost every frame - and `tiltUnknown`/`tilted` are
/// mutually exclusive per frame, so the Align chip can alternate on
/// consecutive readings. This stabiliser damps that: an issue kind joins
/// the displayed set after appearing in
/// [QualityConfig.displayedIssueAppearFrames] consecutive readings, and
/// leaves it after being absent for [QualityConfig.displayedIssueClearFrames]
/// consecutive readings.
///
/// It is pure and reading-driven - no Timer, no clock, no widget binding -
/// so a test can push frames through it. It protects only the text: the
/// gate below keeps deciding `canCapture` on the instantaneous frame, so a
/// held issue may keep the shutter locked and a fresh issue locks it
/// immediately even before it is displayed.
class IssueStabiliser {
  IssueStabiliser({this.config = QualityConfig.standard});

  final QualityConfig config;

  final Map<QualityIssueKind, int> _appearStreak = <QualityIssueKind, int>{
    for (final QualityIssueKind kind in QualityIssueKind.values) kind: 0,
  };
  final Map<QualityIssueKind, int> _clearStreak = <QualityIssueKind, int>{
    for (final QualityIssueKind kind in QualityIssueKind.values) kind: 0,
  };

  /// The most recent issue seen for each kind, so a held kind keeps its
  /// last sentence and severity while it is absent but not yet cleared.
  final Map<QualityIssueKind, QualityIssue> _latest =
      <QualityIssueKind, QualityIssue>{};
  final Set<QualityIssueKind> _held = <QualityIssueKind>{};

  /// The currently displayed set, in enum order (stable for tests and for
  /// the chips, which only test membership anyway).
  List<QualityIssue> get heldIssues => <QualityIssue>[
    for (final QualityIssueKind kind in QualityIssueKind.values)
      if (_held.contains(kind)) _latest[kind]!,
  ];

  /// Feeds one reading's instantaneous issues; returns the displayed set.
  List<QualityIssue> update(List<QualityIssue> issues) {
    final Map<QualityIssueKind, QualityIssue> present =
        <QualityIssueKind, QualityIssue>{
          for (final QualityIssue issue in issues) issue.kind: issue,
        };
    for (final QualityIssueKind kind in QualityIssueKind.values) {
      final QualityIssue? issue = present[kind];
      if (issue != null) {
        _latest[kind] = issue;
        _appearStreak[kind] = _appearStreak[kind]! + 1;
        _clearStreak[kind] = 0;
        if (_appearStreak[kind]! >= config.displayedIssueAppearFrames) {
          _held.add(kind);
        }
      } else {
        _appearStreak[kind] = 0;
        if (_held.contains(kind)) {
          _clearStreak[kind] = _clearStreak[kind]! + 1;
          if (_clearStreak[kind]! >= config.displayedIssueClearFrames) {
            _held.remove(kind);
            _clearStreak[kind] = 0;
            _latest.remove(kind);
          }
        }
      }
    }
    return heldIssues;
  }

  /// Forgets every streak and held kind - called with the gate's reset,
  /// after a capture, so the next photo starts from an empty display.
  void reset() {
    for (final QualityIssueKind kind in QualityIssueKind.values) {
      _appearStreak[kind] = 0;
      _clearStreak[kind] = 0;
    }
    _latest.clear();
    _held.clear();
  }
}

/// The stability gate in front of the shutter.
///
/// A frame earns a point on `goodRun` only when it has no issues at all; any
/// issue resets the run to zero. `canCapture` needs the run to reach
/// `requiredConsecutiveGoodFrames`, which is what stops the button strobing
/// while the hand is still moving. `reset()` runs after every capture, so the
/// next photo has to earn the unlock again.
class QualityGate {
  QualityGate({this.config = QualityConfig.standard})
    : _evaluator = QualityEvaluator(config: config),
      _stabiliser = IssueStabiliser(config: config),
      _report = FrameQualityReport(
        requiredGoodRun: config.requiredConsecutiveGoodFrames,
      );

  final QualityConfig config;
  final QualityEvaluator _evaluator;
  final IssueStabiliser _stabiliser;

  int _goodRun = 0;
  FrameQualityReport _report;

  /// The most recent report (initially: no metrics, no issues, run of 0).
  FrameQualityReport get report => _report;

  /// Consecutive clean frames so far.
  int get goodRun => _goodRun;

  /// Measures one frame against the checks and advances the run.
  ///
  /// The run - and therefore `canCapture` - is decided on the
  /// instantaneous [issues]; the stabiliser only decides what the report
  /// displays. A frame with an issue therefore never unlocks the shutter,
  /// even while that issue is still being held back from the display.
  FrameQualityReport update(FrameMetrics metrics, {int? analysisMillis}) {
    final List<QualityIssue> issues = _evaluator.evaluate(metrics);
    final int goodRun = issues.isEmpty ? _goodRun + 1 : 0;
    _goodRun = goodRun;
    _report = FrameQualityReport(
      metrics: metrics,
      issues: issues,
      displayedIssues: _stabiliser.update(issues),
      analysisMillis: analysisMillis,
      goodRun: goodRun,
      requiredGoodRun: config.requiredConsecutiveGoodFrames,
    );
    return _report;
  }

  /// Called after every capture: the run starts over, and so does the
  /// displayed set (the capture itself was made on a clean frame, so
  /// nothing is being hidden by clearing it here).
  void reset() {
    _goodRun = 0;
    _stabiliser.reset();
    _report = FrameQualityReport(
      metrics: _report.metrics,
      issues: _report.issues,
      analysisMillis: _report.analysisMillis,
      goodRun: 0,
      requiredGoodRun: config.requiredConsecutiveGoodFrames,
    );
  }
}
