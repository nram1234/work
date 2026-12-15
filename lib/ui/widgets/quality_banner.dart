import 'package:flutter/material.dart';

import '../../models/quality_issue.dart';

/// The one sentence to fix first.
///
/// Three states, in priority order:
///  * worst displayed issue -> red on dark, the exact spec sentence;
///  * shutter open  -> green "ready";
///  * clean but the run still building -> neutral, with how far along it is.
///
/// "Displayed" is the stabilised set (`report.displayedIssues`): an issue
/// reaches the banner only after several consecutive readings, so the
/// sentence does not flicker every frame. The "Ready" and "Hold still"
/// states keep their instantaneous rules via `canCapture`/`goodRun` - a
/// frame with a fresh issue locks the shutter (and resets the run) even
/// before that issue is displayed.
class QualityBanner extends StatelessWidget {
  const QualityBanner({super.key, required this.report});

  final FrameQualityReport report;

  /// Neutral copy while the frame is clean but the run has not reached the
  /// required count yet. Deliberately an instruction, not a verdict: nothing
  /// is wrong, the app just needs the hold to continue.
  static const String msgMeasuring = 'Point the camera at the surface';
  static const String msgHoldStillPrefix = 'Hold still - ';
  static const String msgReady = 'Ready - the shutter is open';

  @override
  Widget build(BuildContext context) {
    final Color background = Theme.of(context).colorScheme.surface;
    final _BannerContent content = _resolve(background);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: background,
      alignment: Alignment.center,
      child: Text(
        content.text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: content.color,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      ),
    );
  }

  _BannerContent _resolve(Color background) {
    if (!report.hasMetrics) {
      return const _BannerContent(msgMeasuring, colorNeutral);
    }
    final QualityIssue? worst = report.worstDisplayedIssue;
    if (worst != null) {
      return _BannerContent(worst.message, colorBad);
    }
    if (report.canCapture) {
      return const _BannerContent(msgReady, colorGood);
    }
    return _BannerContent(
      '$msgHoldStillPrefix${report.goodRun} of ${report.requiredGoodRun}',
      colorNeutral,
    );
  }

  /// The status palette. It lives here because the banner is the face of
  /// every status in the app; the chips and the shutter reuse these exact
  /// three colours so "red" always means the same thing on screen.
  static const Color colorBad = Color(0xFFFF6B6B);
  static const Color colorGood = Color(0xFF5AD48A);
  static const Color colorNeutral = Color(0xFFB9C0C7);
}

class _BannerContent {
  const _BannerContent(this.text, this.color);

  final String text;
  final Color color;
}
