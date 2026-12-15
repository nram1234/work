import 'package:flutter/material.dart';

import '../../models/quality_issue.dart';
import 'quality_banner.dart';

/// Four chips - Light, Focus, Align, Glare - one per check.
///
/// Green when that check passes, red when it fails, grey dash when there is
/// nothing to judge yet (no metrics). A dash is not a failure: it never
/// blocks the shutter, it only says "not measured".
///
/// Fail is read from the stabilised `displayedIssues`, not the
/// instantaneous frame, so a chip does not strobe on consecutive readings
/// (the shutter gate still locks on the instantaneous frame).
class IssueChips extends StatelessWidget {
  const IssueChips({super.key, required this.report});

  final FrameQualityReport report;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: _chip('Light', _groupKinds(_ChipGroup.light))),
        Expanded(child: _chip('Focus', _groupKinds(_ChipGroup.focus))),
        Expanded(child: _chip('Align', _groupKinds(_ChipGroup.align))),
        Expanded(child: _chip('Glare', _groupKinds(_ChipGroup.glare))),
      ],
    );
  }

  /// Which of the seven issue kinds belong to this chip's check.
  static Set<QualityIssueKind> _groupKinds(_ChipGroup group) {
    switch (group) {
      case _ChipGroup.light:
        // Exposure as a whole: overall level, brightness, and an all-over
        // blown frame. Localised hotspots belong to the Glare chip.
        return <QualityIssueKind>{
          QualityIssueKind.tooDark,
          QualityIssueKind.tooBright,
          QualityIssueKind.washedOut,
        };
      case _ChipGroup.focus:
        return <QualityIssueKind>{QualityIssueKind.blurred};
      case _ChipGroup.align:
        // Both verdicts, in favour and against: "cannot judge" is still the
        // alignment check reporting.
        return <QualityIssueKind>{
          QualityIssueKind.tilted,
          QualityIssueKind.tiltUnknown,
        };
      case _ChipGroup.glare:
        return <QualityIssueKind>{QualityIssueKind.glare};
    }
  }

  Widget _chip(String label, Set<QualityIssueKind> kinds) {
    final _ChipState state = _stateFor(kinds);
    final Color color = switch (state) {
      _ChipState.pass => QualityBanner.colorGood,
      _ChipState.fail => QualityBanner.colorBad,
      _ChipState.unknown => QualityBanner.colorNeutral,
    };
    final String symbol = switch (state) {
      _ChipState.pass => '✓',
      _ChipState.fail => '!',
      _ChipState.unknown => '–',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              symbol,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.bold,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  _ChipState _stateFor(Set<QualityIssueKind> kinds) {
    if (!report.hasMetrics) {
      return _ChipState.unknown;
    }
    for (final QualityIssue issue in report.displayedIssues) {
      if (kinds.contains(issue.kind)) {
        return _ChipState.fail;
      }
    }
    return _ChipState.pass;
  }
}

enum _ChipGroup { light, focus, align, glare }

enum _ChipState { pass, fail, unknown }
