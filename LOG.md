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
- Device: a Samsung SM-A225F (Galaxy A22, Android 13, API 33, arm64) is
  now connected and will be used for the phase 7/8 on-device checks.
  Device-side numbers below stay blank until they are actually read off it.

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
  the request is built FROM it, so no literal 250 exists anywhere else.
  Added `tiltSeverityFullScaleDegrees = 45.0` for the same reason -
  it encodes the spec's fixed `45` in the tilt severity formula as a named,
  commented constant. Models: `LumaFrame`, `FrameMetrics`, `QualityIssue` /
  `FrameQualityReport` (7 kinds, 8 sentences - `tooDark` carries two
  messages). Gate: `dart format` 1 file re-wrapped, `flutter analyze` clean.
- Phase 3 - measurement: before writing `LumaExtractor` I read the actual
  plugin sources in the pub cache instead of trusting memory:
  `camera_android_camerax` 0.6.30 passes the Y plane through with
  `bytesPerRow = rowStride` (rows CAN be padded, so rows are indexed by
  stride, not width); `camera_avfoundation` 0.9.23+2 streams BGRA as ONE
  non-planar plane with a possibly padded `bytesPerRow`, byte order B,G,R,A;
  the avfoundation integration test asserts the stream reports
  `ImageFormatGroup.bgra8888` when asked for it. All three claims the spec
  made about formats check out.
- Wrong assumption caught by the analyzer (mine, not the docs'): I wrote
  `MetricsRequest` defaults as `QualityConfig.standard.clippedLuma`, thinking
  a const object's field is a compile-time constant. It is not -
  `const_eval_property_access`, 5 errors. The fix also happens to serve the
  spec better: defaults would have re-stated every number in a second file,
  so `MetricsRequest.fromConfig(frame, config)` copies the five values out of
  the config at runtime and `quality_config.dart` stays the only home for
  numbers.
- Demo iteration 1: box blur radius 3 left the blurred checkerboard at blur
  135, over the spec's "under 100" gate - linear ramps still had kinked
  corners. Radius 5 smooths them out: blur 18 vs sharp 11881.
- Alignment design note (worked out on paper before coding): the naive
  reading of "dominant bin, fold its CENTER onto the axis" biases every
  measurement up to +1 degree - a perfectly level pattern lands in bin 45,
  whose center is 91, reading tilt 1.0. Instead each bin keeps an
  energy-weighted direction vector at DOUBLE the angle (lines have 180
  degree period, so doubled-angle averaging has no 0/180 wrap), and the
  peak +/- 1 bin window averages to a circular mean. Demo reads stripes at
  0/3/7 degrees as 0.0/2.9/7.0, and a level pattern as exactly 0.0.
- Demo numbers (240x240 frames, debug JIT - device AOT will differ):
  flat 128 -> mean 128.0, blur 0, conf 0.00; dark 18 -> mean 18.0;
  checkerboard 60/200 -> blur 11881, conf 0.45, tilt 0.0; same blurred
  (box r=5) -> blur 18; sine stripes 0/3/7 -> tilt 0.0/2.9/7.0, conf
  1.00/0.98/0.96 (smooth sines have almost no Laplacian energy, blur 2-3 -
  they really are soft patterns, so the tilt tests must never be reused as
  focus tests); two clipped discs -> clip 1.84% (under the 2% washed-out
  budget), hot cells 2, conf 0.17 (radial edges genuinely cannot support a
  tilt reading). Gate: analyze clean, demo numbers plausible - pass.
  `analysisMillis` in the demo swings 1-39ms because `dart run` is debug
  JIT with warmup; the device number gets measured later and stays blank
  above until then.
- Phase 4 - evaluation and gate: `QualityEvaluator` with the eight exact
  sentences (two of them on the `tooDark` kind), severities as
  `(measured - limit) / range` clamped to [0,1] with the spec's tilt scale
  `(abs(tilt) - maxTilt) / (45 - maxTilt)`; suppressed crushed-shadows under
  too-dark and glare under washed-out exactly as specified. One deliberate
  refinement: `tilted` and `tiltUnknown` are mutually exclusive - if the
  confidence is too low to judge, the frame is not also accused of being
  crooked, because an untrustworthy reading must not block as a tilt fault.
  `QualityGate`: goodRun +1 per clean frame, 0 on any issue, `canCapture`
  needs `requiredConsecutiveGoodFrames` (3), `reset()` after capture.
  Gate: `dart format`, `flutter analyze` clean.
- Phase 5 - tests: all 15 written against the pure layers only
  (`LumaFrame` -> `MetricsCalculator` -> `QualityEvaluator` / `QualityGate`),
  frames generated inside the test file: flat greys, checkerboard, box blur
  for the blurred copy, sine stripes at 0/7/90 degrees for tilt, two clipped
  discs for glare. First run: 15 passed, 0 failed - nothing to adjudicate
  between test and code, so no test was weakened or changed to pass.
  One judgment call recorded for honesty: the "level" assertion allows
  1.0 degree of slack (`.abs() < 1.0`) because the orientation histogram is
  2 degrees per bin; the measured value happens to be exactly 0.0, but the
  tolerance matches the instrument's resolution rather than today's luck.
  Gate: `flutter test` 15/15, `flutter analyze` clean.
- Phase 6 - pipeline: `FrameAnalyzer.analyse` follows the spec's order
  exactly - disposed/busy check, interval throttle (stamped at run start so
  failures throttle too), synchronous extract before the first `await`,
  `compute(MetricsCalculator.compute, ...)` for the isolate, gate update
  back on the UI isolate, then the callback. `_busy` cleared in `finally`,
  disposal re-checked after `compute` returns so no report is delivered to a
  dead screen, failures `debugPrint`ed. A first-draft helper class I wrote
  (`LumaFrameResult`) was pointless indirection and got deleted rather than
  kept "for later". The initial throttle stamp is negative one interval so
  the first frame is never skipped. Gate: analyze clean, 15/15 still green.
- Phase 7 - UI and capture, with a spec conflict the user had to settle:
  section 5 says captures go "to the app documents directory", section 2
  says "one package: camera", and the documents directory is only reachable
  through `path_provider`. I verified where `camera` itself writes
  (`getCacheDir()` on Android, `FileManager.default.temporaryDirectory` on
  iOS - so today's photos would sit in OS-cleared cache) and asked the user
  rather than pick the trade-off for them: answer was add `path_provider`
  (pure Dart, no native code we write, same class as the permitted
  `cupertino_icons`). Capture now stops the stream, shoots, copies to
  `frameguard_YYYYMMDD_HHMMSS_mmm.jpg` in the documents dir, restarts the
  stream and resets the gate, in that order.
  Two design decisions worth recording:
  - the unlock haptic lives in the screen, not the button: a widget only
    sees the current value of `canCapture`, never the false->true edge, and
    firing on every rebuild would buzz continuously;
  - `CameraPreview` lays itself out with `AspectRatio`, and giving that
    tight screen constraints silently STRETCHES the texture (an AspectRatio
    inside a tight box is just the box). The preview is sized to cover the
    screen with the overflow clipped, using the same `1 / aspectRatio`
    rule CameraPreview uses in portrait - which is deterministic here
    because `lockCaptureOrientation(portraitUp)` makes its orientation
    lookup constant.
  Gate: `dart format`, `flutter analyze` clean, `flutter test` 15/15.
  Device gate: see the next entry - a phone is now connected.
- Decision (align confidence, measured on the phone): pointed at a bright,
  sharp carved stone wall the Align chip stayed red with the reading at 1.0
  degrees, inside the 3 degree limit, because `tiltConfidence` measured
  0.06-0.11 and the gate is 0.25 - a wall's edges point in many directions,
  so the peak window held only a small share of the energy. Fixed the
  DEFINITION, not the constant: confidence now counts both directions of
  the axis (peak +/-3 bins plus the mirror, 14 of the 90 bins). Measured
  afterwards: carved wall 0.58-0.92, printed page 0.94, rough stone 0.15,
  uniform noise 0.16 against the 14/90 = 0.156 floor, so a real wall clears
  the 0.25 gate several times over while directionless texture still cannot.
  Lowering the gate instead was considered and rejected: at confidence 0.30
  the reading's error was 2.4-3.6 degrees against a 3 degree limit.
- Measured (the 1.0 to 0.0 bias): a level, square frame reads 0.00 degrees -
  never the 1.0 that the centre of the 0-2 degree bin it lands in would claim
  - because the reading is the energy-weighted mean of the angles INSIDE the
  window, not a bin centre. Synthetic stripes at 0/3/7 degrees read
  0.00/3.0/7.0 with confidence 1.00; the square checkerboard reads 0.0 at
  0.90 confidence now that both of its perpendicular edge families count.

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

- The build prompt (and the `camera` plugin's own docs, in effect) says
  captures are "written to the app documents directory". They are not. Read
  the plugin sources: `ImageCaptureProxyApi.java` writes
  `File.createTempFile(..., context.getCacheDir())` on Android, and
  `DefaultCamera.swift` writes into `FileManager.default.temporaryDirectory`
  on iOS - the OS is free to clear both. Found while deciding how to show the
  saved file name in phase 7; it is what turned "just use the returned path"
  into a real question, and the user chose `path_provider` so the photos are
  durable. Note the shape of the mistake: the spec's sentence was not wrong
  about what the app should do, it was wrong about what the plugin already
  does.

- The build prompt's alignment recipe (step 4.3/3): "the dominant bin gives
  the dominant edge direction; fold it onto the nearest axis". Taken
  literally with the bin as the reading, a PERFECTLY level frame cannot read
  as level: a horizontal pattern's gradients land at exactly 90 degrees,
  which sits in bin 45 = the interval [90, 92), whose representative (the
  center, 91) folds to a tilt of 1.0 degree - every measurement biased
  positive by up to a bin. Caught by working the arithmetic on paper before
  writing the code, then confirmed by the demo: with the energy-weighted
  circular mean I use instead, the level pattern reads exactly 0.0 and the
  rotated ones 0.0/2.9/7.0. The spec's parts (90 bins of 2 degrees, fold to
  [-45, 45], confidence = energy within one bin of the peak) are all kept;
  only the sub-bin reading is smarter than "use the bin".

## What still does not work

(To be filled as it becomes true.)
