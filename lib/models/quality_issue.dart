import 'frame_metrics.dart';

/// The seven things that can be wrong with a frame.
///
/// There are eight user-facing sentences because [QualityIssueKind.tooDark]
/// covers two distinct complaints (overall darkness and crushed shadows);
/// the message on the issue says which one was found.
enum QualityIssueKind {
  tooDark,
  tooBright,
  washedOut,
  glare,
  blurred,
  tilted,
  tiltUnknown,
}

/// One problem with the current frame, with the sentence the banner shows
/// and how badly the frame is outside the limit.
class QualityIssue {
  const QualityIssue({
    required this.kind,
    required this.message,
    required this.severity,
  });

  final QualityIssueKind kind;

  /// The exact user-facing sentence for this problem.
  final String message;

  /// Unit: 0-1. 0 means just outside the limit, 1 means as far outside as
  /// the check's scale goes. Always clamped to [0, 1].
  final double severity;
}

/// What one analysis produced: the numbers, the problems, and where the
/// stability run currently stands.
class FrameQualityReport {
  const FrameQualityReport({
    this.metrics,
    this.issues = const [],
    this.displayedIssues = const [],
    this.analysisMillis,
    this.goodRun = 0,
    required this.requiredGoodRun,
  });

  /// The measured numbers, or null before the first successful analysis.
  final FrameMetrics? metrics;

  /// Every problem found in this frame, worst-agnostic; use [worstIssue]
  /// for the single sentence the banner shows.
  final List<QualityIssue> issues;

  /// The stabilised set the banner and chips display: an issue kind is
  /// here only after appearing in several consecutive readings, and stays
  /// for several readings after it last appeared (see
  /// `QualityConfig.displayedIssueAppearFrames` /
  /// `displayedIssueClearFrames`). [issues] stays the instantaneous set,
  /// and the shutter gate decides on that one - a held (displayed) issue
  /// may keep the shutter locked, but a displayed-empty frame with a
  /// current issue never unlocks it.
  final List<QualityIssue> displayedIssues;

  /// Unit: milliseconds. Wall time the measurement that produced
  /// [metrics] took, timed by the service around the compute call - not
  /// a property of the frame (which is why it does not live on
  /// `FrameMetrics`). Null before the first analysis.
  final int? analysisMillis;

  /// Consecutive frames with no issues so far (resets to 0 on any issue and
  /// after every capture).
  final int goodRun;

  /// [goodRun] needed before the shutter unlocks.
  final int requiredGoodRun;

  /// False until a frame has actually been measured; a chip showing a dash
  /// ("cannot judge") keys off this.
  bool get hasMetrics => metrics != null;

  /// The frame passed every check.
  bool get isGood => hasMetrics && issues.isEmpty;

  /// The shutter is open: clean frame, and clean for long enough.
  /// [isGood] carries both halves of "clean" (measured, and no issues),
  /// so an unmeasured report can never unlock the shutter.
  bool get canCapture => isGood && goodRun >= requiredGoodRun;

  /// The single worst problem (highest [QualityIssue.severity]), or null
  /// when the frame is clean. The banner shows this one sentence, not seven.
  QualityIssue? get worstIssue => _worstOf(issues);

  /// The worst of the stabilised [displayedIssues] - the sentence the
  /// banner actually shows, so a one-frame issue never flickers on screen.
  QualityIssue? get worstDisplayedIssue => _worstOf(displayedIssues);

  static QualityIssue? _worstOf(List<QualityIssue> source) {
    QualityIssue? worst;
    for (final QualityIssue issue in source) {
      if (worst == null || issue.severity > worst.severity) {
        worst = issue;
      }
    }
    return worst;
  }
}
