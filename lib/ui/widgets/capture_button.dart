import 'package:flutter/material.dart';

import 'quality_banner.dart';

/// The shutter. Disabled and visibly dimmed until the gate reports
/// `canCapture`, busy while a capture is in flight.
///
/// The unlock haptic does NOT live here: this widget cannot see when the
/// state changed (it only sees the current value). The screen plays it, on
/// the false -> true edge, so it fires exactly once per unlock.
class CaptureButton extends StatelessWidget {
  const CaptureButton({
    super.key,
    required this.enabled,
    required this.busy,
    required this.onPressed,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback? onPressed;

  /// Diameter of the shutter (device-independent pixels).
  static const double size = 72;

  @override
  Widget build(BuildContext context) {
    final bool active = enabled && !busy;
    final Color color =
        active ? QualityBanner.colorGood : QualityBanner.colorNeutral;
    return Semantics(
      button: true,
      enabled: active,
      label: 'Capture photo',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: active ? onPressed : null,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: enabled ? 1.0 : 0.35,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.16),
                border: Border.all(color: color, width: 3),
              ),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : Icon(Icons.camera_alt, color: color, size: 30),
            ),
          ),
        ),
      ),
    );
  }
}
