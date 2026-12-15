/// The numbers one frame produced, before any verdict is applied.
///
/// Immutable and isolate-sendable: only doubles and ints, no Flutter objects,
/// so it can travel back from `compute()` unchanged.
class FrameMetrics {
  const FrameMetrics({
    required this.meanLuma,
    required this.p05Luma,
    required this.p95Luma,
    required this.clippedFraction,
    required this.glareHotCells,
    required this.blurScore,
    required this.tiltDegrees,
    required this.tiltConfidence,
    required this.pixelCount,
  });

  /// Unit: 0-255 luma. Mean of all pixels.
  final double meanLuma;

  /// Unit: 0-255 luma. 5th percentile, by cumulative histogram with
  /// interpolation inside the bin.
  final double p05Luma;

  /// Unit: 0-255 luma. 95th percentile, same method as [p05Luma].
  final double p95Luma;

  /// Unit: share of pixels (0-1). Share of pixels at or above the clipped
  /// luma level.
  final double clippedFraction;

  /// Unit: cells. Glare grid cells whose clipped share is at or above the
  /// hot-cell limit.
  final int glareHotCells;

  /// Unit: variance of the 4-neighbour Laplacian. Higher is sharper; ~0 is
  /// featureless.
  final double blurScore;

  /// Unit: degrees, signed, [-45, 45]. Distance of the dominant edge
  /// direction from the nearest frame axis. Meaningless when
  /// [tiltConfidence] is low.
  final double tiltDegrees;

  /// Unit: 0-1, share of gradient energy within one histogram bin of the
  /// peak. Below the config limit, [tiltDegrees] cannot be trusted.
  final double tiltConfidence;

  /// Unit: pixels. How many pixels were measured (after sample step).
  final int pixelCount;

  // No analysisMillis here by design: wall-clock timing of the
  // measurement is not a property of the frame, and no evaluator should
  // ever compare it. The service times the compute call and carries the
  // number on the report instead (see `FrameQualityReport.analysisMillis`).
}
