# FrameGuard build log

Written as the build goes, not at the end. Read this before the code.

## What I have, before writing code

- Workspace: `G:\work`, Windows 10, Flutter 3.44.8 stable, Dart 3.12.2.
- The directory already held a default `flutter create` template (package
  `work`, counter demo). Decision: reuse it in place, rename the package to
  `frame_guard`, delete the demo code. Alternative was a nested
  `frame_guard/` project; rejected because it would leave two Flutter
  projects in one repo root.
- `camera: ^0.11.0` resolves to 0.11.4 (the caret excludes 0.12.x). Checked
  the pub.dev version table and the 0.11.x API docs: `startImageStream`,
  `CameraImage.planes/width/height/format`, `lockCaptureOrientation`,
  `takePicture` all exist.
- No phone connected yet. Device-side numbers below stay blank until one is.

## Decisions and what each cost

- Single package (`camera` only): every measurement is hand-written Dart.
  Cost: I own the maths and its bugs. Benefit: testable on a laptop, no
  black boxes.
- Git initialised with the untouched template as the first commit, so each
  phase is a reviewable diff.

## What I tried, in order, and what happened

- Phase 1 - scaffold: `git init` with the untouched template as commit 1,
  renamed the package to `frame_guard`, set the SDK to `>=3.4.0 <4.0.0`
  (the template ships `^3.12.2`, the spec wants the wider range), pinned
  `camera: ^0.11.0` - resolved to 0.11.4 as the pub.dev version table
  predicted. Deleted the counter demo and its widget test. Added the Android
  `CAMERA` permission and the iOS `NSCameraUsageDescription` - these are
  manifest/plist config, not native code, and without them the plugin throws
  on the first frame. Also stripped landscape from the iOS orientation list so
  the portrait lock is enforced by the OS, not just by `SystemChrome`.
  Gate: `flutter pub get` ok, `dart format` 0 changed, `flutter analyze`
  clean.
- Phase 2 - models and config: `QualityConfig` with the 15 tabled fields
  plus `clippedLuma = 250`. Interpretation note: the spec says the 250 is
  "on the metrics request" but also that all thresholds live in one file;
  I put the constant in `quality_config.dart` (the non-negotiable wins) and
  `MetricsRequest` will default from it, so no literal 250 exists anywhere
  else. Added `tiltSeverityFullScaleDegrees = 45.0` for the same reason -
  it encodes the spec's fixed `45` in the tilt severity formula as a named,
  commented constant. Models: `LumaFrame`, `FrameMetrics`, `QualityIssue` /
  `FrameQualityReport` (7 kinds, 8 sentences - `tooDark` carries two
  messages). Gate: `dart format` 1 file re-wrapped, `flutter analyze` clean.

## Measurements

Device and OS:
Preview resolution:
Analyses per second:
Analysis time per frame (ms):
Blur score, sharp frame:
Blur score, shaky frame:
False rejections (good frame refused):
False accepts (bad frame allowed):

## Where a suggestion or the docs was wrong

(Empty until it happens. One real example beats five invented ones.)

## What still does not work

(To be filled as it becomes true.)
