/// Every number that can change a pass/fail verdict in FrameGuard lives in
/// this file, as a named constant with its unit and what moving it does.
/// Nothing else in the project hard-codes a threshold: the measurement layer
/// receives the few values it needs through `MetricsRequest`, and the
/// evaluator reads the rest from a `QualityConfig`.
library;

/// Top of the 8-bit luma range (unit: 0-255 luma).
///
/// Not a tunable - 8-bit luma stops at 255 by definition. It is named here so
/// the "too bright" severity has an obvious upper end: a frame at 255 mean
/// luma is as bright as the scale gets.
const int lumaMaxValue = 255;

class QualityConfig {
  const QualityConfig({
    this.minMeanLuma = 55.0,
    this.maxMeanLuma = 205.0,
    this.minP05Luma = 25.0,
    this.maxClippedFraction = 0.02,
    this.glareHotCellFraction = 0.40,
    this.minGlareHotCells = 2,
    this.minBlurScore = 90.0,
    this.maxTiltDegrees = 3.0,
    this.minTiltConfidence = 0.25,
    this.gradientThreshold = 12.0,
    this.glareGridColumns = 8,
    this.glareGridRows = 6,
    this.analysisSampleStep = 2,
    this.blurCalibrationSampleStep = 2,
    this.minAnalysisIntervalMs = 150,
    this.requiredConsecutiveGoodFrames = 3,
    this.displayedIssueAppearFrames = 3,
    this.displayedIssueClearFrames = 3,
    this.clippedLuma = 250,
    this.tiltSeverityFullScaleDegrees = 45.0,
  }) : assert(
         analysisSampleStep == blurCalibrationSampleStep,
         'analysisSampleStep must equal blurCalibrationSampleStep: the '
         'blur threshold is only meaningful at the step it was quoted '
         'for, and scores at different steps are not comparable',
       );

  /// The configuration the app ships with; identical to `QualityConfig()`.
  static const QualityConfig standard = QualityConfig();

  /// Unit: 0-255 luma. Below this mean the frame is reported "too dark".
  /// Raise it to demand more light (more frames rejected); lower it to accept
  /// dim museum corners.
  final double minMeanLuma;

  /// Unit: 0-255 luma. Above this mean the frame is reported "too bright".
  /// Lower it to reject hot lighting sooner; raise it to tolerate it.
  final double maxMeanLuma;

  /// Unit: 0-255 luma. 5th percentile of the luma histogram; below this the
  /// shadows are crushed and the carving's relief disappears. Raise it to
  /// demand visible shadow detail, lower it to accept deep blacks.
  final double minP05Luma;

  /// Unit: share of pixels (0-1). Share of pixels at or above [clippedLuma]
  /// before the frame counts as washed out. Lower it to call washed out
  /// sooner; raise it to accept a slightly blown frame.
  final double maxClippedFraction;

  /// Unit: share of one cell (0-1). A glare grid cell is "hot" when at least
  /// this share of its pixels are at or above [clippedLuma]. Lower it to
  /// flag glare with less clipping; raise it to demand a fully blown cell.
  final double glareHotCellFraction;

  /// Unit: cells. This many hot cells in the glare grid means glare.
  /// Lower it to flag a smaller hotspot; raise it to require a bigger one.
  final int minGlareHotCells;

  /// Unit: variance of the 4-neighbour Laplacian, measured at sample step
  /// [blurCalibrationSampleStep]. Below this the frame is blurred. Raise
  /// it to demand a sharper frame (the shutter unlocks more slowly while
  /// the hand moves); lower it to accept softer frames.
  ///
  /// PROVISIONAL - not calibrated on a device. The value was never
  /// measured against a real camera at the step the app ships, and at
  /// that step a synthetic blurred frame scores ~128, above this
  /// threshold: the focus gate as shipped does NOT reject that frame.
  /// The procedure that sets it: run the app on a phone at the shipped
  /// step, point it at a sharp carved or printed surface and read Blur
  /// in the metrics panel, then at the same surface defocused and read
  /// Blur again, and set this threshold between the two readings, well
  /// clear of both.
  final double minBlurScore;

  /// Unit: degrees. Above this tilt from a frame axis the surface is called
  /// tilted. Lower it to demand a straighter hold; raise it to allow more.
  final double maxTiltDegrees;

  /// Unit: 0-1, share of gradient energy. Below this the edge histogram has
  /// no clear direction and alignment cannot be judged (the app says so
  /// instead of guessing).
  ///
  /// The share counts BOTH directions of the dominant axis - the peak and
  /// the perpendicular, 3 bins (about 7 degrees) either side of each - so a
  /// rectilinear surface (joints one way, mortar lines the other) reads as
  /// one confident axis instead of two families that each hold only part of
  /// the energy. 14 of the 90 bins is what a directionless distribution can
  /// claim, so uniform noise sits near 0.16 and a real carved wall measures
  /// near 0.9; 0.25 keeps the two well apart, which is why this number stays
  /// where it is rather than being lowered to let a noisy reading through.
  /// Raise it to demand stronger edges before trusting a tilt reading; lower
  /// it to let faint textures produce a verdict.
  final double minTiltConfidence;

  /// Unit: Sobel gradient magnitude. Gradients weaker than this are ignored
  /// as noise by the alignment check. Raise it to keep sensor noise and fine
  /// texture out of the vote; lower it to let faint edges count.
  final double gradientThreshold;

  /// Unit: cells. Glare grid width. More columns make a finer grid, so small
  /// hotspots stand out as very hot cells instead of diluting across a wide
  /// one; fewer columns are cheaper and blur small glares into neighbours.
  final int glareGridColumns;

  /// Unit: cells. Glare grid height; same trade-off as
  /// [glareGridColumns], vertically. The grid is what separates glare (one
  /// or two cells blown out) from a bright background (many cells clipping a
  /// little).
  final int glareGridRows;

  /// Unit: pixels. Sample every Nth pixel in each direction while measuring,
  /// so 2 measures a 1280x720 frame at 640x360. Raise it for speed on slow
  /// devices (coarser measurement); lower it for finer measurement.
  ///
  /// This is THE measurement step: the app reads it here, and tests must
  /// use this same value (via `LumaExtractor.extract`) rather than
  /// quietly measuring at a different step.
  final int analysisSampleStep;

  /// Unit: pixels. The sample step at which [minBlurScore] is quoted.
  /// Laplacian variance changes character with the step (on the test
  /// patterns: a blurred frame scores ~18 at step 1 but ~128 at step 2),
  /// so a threshold quoted at one step is meaningless at another. The
  /// constructor asserts this equals [analysisSampleStep]: if the app's
  /// step changes, the blur threshold must be re-quoted (see the device
  /// procedure on [minBlurScore]) instead of silently changing meaning.
  /// The shipped value matches the shipped step; the threshold itself
  /// remains provisional until measured on a device at that step.
  final int blurCalibrationSampleStep;

  /// Unit: milliseconds. At most one analysis runs per this interval, so the
  /// stream is never flooded. Raise it to save CPU (readings get staler);
  /// lower it for faster feedback.
  final int minAnalysisIntervalMs;

  /// Unit: frames. Consecutive clean frames required before the shutter
  /// unlocks. Raise it to demand a steadier hold; lower it to unlock sooner.
  /// This is what stops the button strobing while the hand is still moving.
  final int requiredConsecutiveGoodFrames;

  /// Unit: consecutive readings. An issue kind joins the set the banner and
  /// chips display only after appearing in this many readings in a row, so
  /// a one-frame glitch never reaches the screen. Raise it for a calmer
  /// display (slower to accuse); lower it to react sooner. This count
  /// protects the text only - the shutter gate still reacts to the
  /// instantaneous frame.
  final int displayedIssueAppearFrames;

  /// Unit: consecutive readings. A displayed issue kind leaves the set
  /// after being absent for this many readings in a row, so the sentence
  /// does not strobe off again on the very next frame. Raise it to hold a
  /// complaint longer; lower it to clear sooner.
  final int displayedIssueClearFrames;

  /// Unit: 0-255 luma. A pixel at or above this is counted as clipped
  /// (blown-out) by the exposure and glare checks. The default of 250 leaves
  /// a little room below pure white, where detail is already gone. Raise it
  /// only if the camera clips its whites unusually early.
  final int clippedLuma;

  /// Unit: degrees. The full scale of the tilt severity ramp: a frame at
  /// [maxTiltDegrees] is severity 0, a frame at this tilt is severity 1.
  /// It matches the spec's formula `(tilt - maxTiltDegrees) / (45 -
  /// maxTiltDegrees)`; beyond 45 degrees of tilt the frame is beyond any
  /// sensible framing, so severity saturates.
  final double tiltSeverityFullScaleDegrees;

  QualityConfig copyWith({
    double? minMeanLuma,
    double? maxMeanLuma,
    double? minP05Luma,
    double? maxClippedFraction,
    double? glareHotCellFraction,
    int? minGlareHotCells,
    double? minBlurScore,
    double? maxTiltDegrees,
    double? minTiltConfidence,
    double? gradientThreshold,
    int? glareGridColumns,
    int? glareGridRows,
    int? analysisSampleStep,
    int? blurCalibrationSampleStep,
    int? minAnalysisIntervalMs,
    int? requiredConsecutiveGoodFrames,
    int? displayedIssueAppearFrames,
    int? displayedIssueClearFrames,
    int? clippedLuma,
    double? tiltSeverityFullScaleDegrees,
  }) {
    return QualityConfig(
      minMeanLuma: minMeanLuma ?? this.minMeanLuma,
      maxMeanLuma: maxMeanLuma ?? this.maxMeanLuma,
      minP05Luma: minP05Luma ?? this.minP05Luma,
      maxClippedFraction: maxClippedFraction ?? this.maxClippedFraction,
      glareHotCellFraction: glareHotCellFraction ?? this.glareHotCellFraction,
      minGlareHotCells: minGlareHotCells ?? this.minGlareHotCells,
      minBlurScore: minBlurScore ?? this.minBlurScore,
      maxTiltDegrees: maxTiltDegrees ?? this.maxTiltDegrees,
      minTiltConfidence: minTiltConfidence ?? this.minTiltConfidence,
      gradientThreshold: gradientThreshold ?? this.gradientThreshold,
      glareGridColumns: glareGridColumns ?? this.glareGridColumns,
      glareGridRows: glareGridRows ?? this.glareGridRows,
      analysisSampleStep: analysisSampleStep ?? this.analysisSampleStep,
      blurCalibrationSampleStep:
          blurCalibrationSampleStep ?? this.blurCalibrationSampleStep,
      minAnalysisIntervalMs:
          minAnalysisIntervalMs ?? this.minAnalysisIntervalMs,
      requiredConsecutiveGoodFrames:
          requiredConsecutiveGoodFrames ?? this.requiredConsecutiveGoodFrames,
      displayedIssueAppearFrames:
          displayedIssueAppearFrames ?? this.displayedIssueAppearFrames,
      displayedIssueClearFrames:
          displayedIssueClearFrames ?? this.displayedIssueClearFrames,
      clippedLuma: clippedLuma ?? this.clippedLuma,
      tiltSeverityFullScaleDegrees:
          tiltSeverityFullScaleDegrees ?? this.tiltSeverityFullScaleDegrees,
    );
  }
}
