# FrameGuard — build prompt for OpenCode

**How to use this file.** Save it in the repo root as `AGENTS.md` (OpenCode loads it automatically from the workspace and every directory above it), or paste it as the first message of a new session. Start in **plan mode** first: let the agent read this, print the file tree and the phase list back, and confirm nothing is ambiguous. Then switch to build mode and let it work through the phases. Do not let it skip the verification gates: the value of this prompt is that every phase ends with `flutter analyze` and `flutter test` passing.

---

## 1. Mission

Build **FrameGuard**, a single-screen Flutter app for photographing carved and embossed surfaces (coins, plaques, engraved stone) in a museum. The user points the phone at the surface; the app watches the live camera feed and tells them, in real time, what is wrong with the current frame: too dark, too bright, washed out, glare, blurred, or tilted. The shutter unlocks only when the frame has been good for a few consecutive frames.

The app must run on a real Android or iOS phone, not only an emulator, and be tested on at least one real carved or embossed object.

The hard part is not the camera preview. It is measuring the frame cheaply enough to run live, and being honest when a measurement cannot judge (for example, a surface with no visible edges cannot support an alignment reading).

## 2. Non-negotiables

- Flutter and Dart only. **No native code** (no Kotlin, Swift, platform channels).
- **One package:** `camera: ^0.11.0`. No paid packages, no ML packages, no image-processing packages, no state-management packages. `cupertino_icons` and `flutter_lints` are fine. Everything else is Dart you write.
- Dart SDK `>=3.4.0 <4.0.0`. `flutter create` default platforms are fine.
- Portrait only, dark theme, one screen.
- All thresholds live in exactly one file (`lib/config/quality_config.dart`) as named constants with units and a comment saying what moving them does. No magic numbers anywhere else.
- The measurement layer must be a pure function over pixel data so it can be unit-tested on a laptop with no phone.
- The app must never block the preview: a slow or failed analysis must not freeze or crash the stream.

## 3. Target file tree

Create exactly this structure:

```
frame_guard/
  pubspec.yaml
  analysis_options.yaml          # flutter_lints, no custom rules needed
  README.md                      # what it is, how to run, the checks, known limits
  LOG.md                         # build log, see section 10
  docs/ai-prompts.md             # the prompts you were given, in order
  lib/
    main.dart                    # entry point, portrait lock
    app.dart                     # MaterialApp, dark theme
    config/quality_config.dart   # every threshold, with units and effect
    models/luma_frame.dart       # width, height, Uint8List luma pixels
    models/frame_metrics.dart    # the numbers one frame produced
    models/quality_issue.dart    # issue kinds, one issue, the report
    vision/luma_extractor.dart   # CameraImage -> LumaFrame
    vision/metrics_calculator.dart  # the maths, pure, isolate-safe
    vision/quality_evaluator.dart   # metrics -> issues, plus the stability gate
    services/frame_analysis_service.dart  # throttle, skip, isolate, report
    ui/camera_screen.dart        # lifecycle, stream, capture, errors
    ui/widgets/quality_banner.dart   # the one sentence to fix first
    ui/widgets/issue_chips.dart      # one chip per check
    ui/widgets/metrics_panel.dart    # live numbers, for tuning
    ui/widgets/capture_button.dart
    ui/widgets/framing_guide.dart    # corner marks
  test/frame_quality_test.dart   # 15 unit tests, no phone needed
  tool/analyse_demo.dart         # prints measurements for synthetic frames
```

## 4. Contracts — implement these exactly

### 4.1 `QualityConfig` (fields, defaults, units)

| Field | Default | Unit | Meaning |
|---|---|---|---|
| `minMeanLuma` | 55.0 | 0–255 | below this the frame is too dark |
| `maxMeanLuma` | 205.0 | 0–255 | above this it is too bright |
| `minP05Luma` | 25.0 | 0–255 | 5th percentile; below this the shadows are crushed |
| `maxClippedFraction` | 0.02 | share of pixels | share of pixels at or above 250 before it counts as washed out |
| `glareHotCellFraction` | 0.40 | share inside one cell | a grid cell is "hot" when this share of it is clipped |
| `minGlareHotCells` | 2 | cells | this many hot cells is glare |
| `minBlurScore` | 90.0 | variance of Laplacian | below this the frame is blurred |
| `maxTiltDegrees` | 3.0 | degrees | above this the surface is tilted |
| `minTiltConfidence` | 0.25 | 0–1 | below this, alignment cannot be judged |
| `gradientThreshold` | 12.0 | Sobel magnitude | ignore weaker gradients as noise |
| `glareGridColumns` | 8 | cells | glare grid width |
| `glareGridRows` | 6 | cells | glare grid height |
| `analysisSampleStep` | 2 | pixels | sample every 2nd pixel, so 1280x720 is measured at 640x360 |
| `minAnalysisIntervalMs` | 150 | ms | at most one analysis per this interval |
| `requiredConsecutiveGoodFrames` | 3 | frames | good frames needed before the shutter unlocks |

`QualityConfig` needs a `const` constructor with these as defaults, a `static const QualityConfig standard = QualityConfig();` and a `copyWith`. Clipped pixels are counted at luma >= 250. Make that a named constant (`clippedLuma`, default 250) on the metrics request, so no literal 250 appears in the maths.

### 4.2 `FrameMetrics`

Immutable, isolate-sendable (no Flutter objects inside):

```
double meanLuma, p05Luma, p95Luma, clippedFraction;
int glareHotCells;
double blurScore, tiltDegrees, tiltConfidence;
int pixelCount, analysisMillis;
```

### 4.3 `QualityIssueKind` and messages

Seven kinds, with these exact user-facing sentences:

- `tooDark` — "Too dark - move closer to the light" (mean below `minMeanLuma`)
- `tooDark` — "Shadows are crushed - add light from the side" (p05 below `minP05Luma`, only when not already too dark)
- `tooBright` — "Too bright - step back from the light"
- `washedOut` — "Washed out - reduce the light or shade the surface" (`clippedFraction` above the limit)
- `glare` — "Glare - tilt the phone a few degrees to move the hotspot" (hot cells at or above the limit, only when not already washed out)
- `blurred` — "Blurred - hold still or tap to focus"
- `tilted` — "Tilted - line the edge of the surface up with the frame"
- `tiltUnknown` — "Cannot judge alignment - fill the frame with the surface" (confidence below the limit)

Each issue carries a `severity` from 0 (just outside the limit) to 1 (badly outside), computed as `(measured - limit) / (range)` with a sane range per check; for tilt use `(degrees - maxTiltDegrees) / (45 - maxTiltDegrees)`.

`FrameQualityReport` carries the metrics, the issues, `goodRun`, `requiredGoodRun`, plus `hasMetrics`, `isGood`, `canCapture`, and `worstIssue` (highest severity, so the banner shows one sentence, not seven).

### 4.4 The four measurements

All four run on the luma plane only, in one pass where possible.

1. **Exposure.** Build a 256-bin histogram. `mean = sum(v * h[v]) / n`. `p05` and `p95` by walking the cumulative sum with linear interpolation inside the bin. `clippedFraction = count(v >= clippedLuma) / n`.
2. **Focus.** Variance of the 4-neighbour Laplacian over interior pixels: `L = 4*c - (n + s + e + w)`, then the variance of all `L`. Use the one-pass form `(sumSq / n) - (sum / n)^2`. Do not use the mean of `L`: it cancels to near zero even on sharp frames.
3. **Alignment.** Sobel `gx`, `gy` on a sampled interior grid; skip pixels whose magnitude is below `gradientThreshold`; `angle = atan2(gy, gx)` in degrees, `+180` when negative, so the range is `[0, 180)`. Fill a 90-bin histogram (2 degrees per bin). The dominant bin gives the dominant edge direction; fold it onto the nearest axis (0, 90, 180) to get a signed `tiltDegrees` in `[-45, 45]`. `tiltConfidence` is the share of gradient energy within one bin of the peak, clamped to `[0, 1]`. Fold because a line and the same line turned 180 degrees are the same line: tilt has no direction.
4. **Glare.** Split the frame into `glareGridColumns x glareGridRows` cells; a cell is hot when at least `glareHotCellFraction` of its pixels are at or above `clippedLuma`. `glareHotCells` is the count. The grid is what separates glare from a bright background: a bright wall clips a little in many cells, glare blows out one or two cells completely.

### 4.5 The gate

`QualityGate.update(metrics)` returns a report. `goodRun` increments when the issue list is empty, resets to 0 otherwise. `canCapture = issues.isEmpty && goodRun >= requiredConsecutiveGoodFrames`. `reset()` after every capture, so the next photo has to earn the unlock again. The run requirement is what stops the button strobing while the hand is still moving.

## 5. Pipeline rules

- `LumaExtractor.extract(CameraImage, {int step})` returns a `LumaFrame`. Android delivers `ImageFormatGroup.yuv420`: plane 0 **is** luma, use it directly. iOS delivers `bgra8888`: convert with the standard luma weights. Throw a clear error on any other format instead of guessing.
- `MetricsCalculator.compute(MetricsRequest)` is a **pure top-level function** so it can be passed to `compute()`. `MetricsRequest` holds the frame plus the few config values the maths needs (gradient threshold, grid size, cell fraction, clipped luma). Never pass `QualityConfig` itself into the isolate if it pulls in anything non-sendable.
- `FrameAnalyzer.analyse(image, onReport)` must, in this order: return immediately if disposed or busy; return if less than `minAnalysisIntervalMs` has passed since the last run; extract luma; `await compute(...)`; update the gate on the UI isolate; call `onReport`. Wrap the body in try/catch and log failures with `debugPrint` so one bad frame cannot kill the preview. `_busy` is cleared in `finally`.
- Camera controller: `ResolutionPreset.high`, `enableAudio: false`, `imageFormatGroup: yuv420` on Android and `bgra8888` on iOS, `lockCaptureOrientation(DeviceOrientation.portraitUp)`, `startImageStream`.
- Capture: stop the image stream, `takePicture()`, write to the app documents directory with a timestamped name, restart the stream, reset the gate, show the file name. Handle `CameraException` with a human sentence, and offer a retry.
- Lifecycle: dispose the controller and the analyzer, and re-initialise on resume.

## 6. UI

- `QualityBanner`: the worst issue's sentence, red on dark; when the frame is clean and the run is building, a neutral "hold still" style message; when `canCapture`, a clear green "ready".
- `IssueChips`: four chips — Light, Focus, Align, Glare. Each is green when that check passes, red when it fails, and a grey dash when it cannot judge (no metrics yet). A dash never blocks the shutter.
- `MetricsPanel`: two rows of live numbers, Luma / p05 / Blur, then Align (degrees) / Clip (%), plus one line with pixel count, analysis milliseconds, frames analysed and analyses per second. This panel is the tuning tool: it is how the thresholds get calibrated on a real device.
- `CaptureButton`: disabled and visibly dimmed until `canCapture`; a light haptic the moment it unlocks; busy state while capturing.
- `FramingGuide`: four corner marks, non-interactive, so the user knows what to fill.

## 7. Tests — 15 unit tests, no phone

`test/frame_quality_test.dart` generates its own frames (`Uint8List` luma buffers, 240x240) and asserts the maths and the verdicts. Cover:

1. brightness: a mid-grey frame reports its own mean luma.
2. brightness: a dark frame is measured as dark, not as flat grey.
3. focus: a sharp pattern scores far above the same pattern blurred.
4. focus: a uniform frame has no Laplacian energy at all.
5. tilt: horizontal stripes read as level.
6. tilt: stripes turned 7 degrees read as about 7 degrees.
7. tilt: a frame with no edges cannot support a tilt reading (confidence below the limit).
8. glare: a blown-out spot on a darker frame makes hot cells.
9. glare: a slightly bright but even frame has no hot cells.
10. evaluator: a dark frame is blocked for exposure.
11. evaluator: a flat frame is blocked for focus and for unknown tilt.
12. evaluator: a sharp, level, well-lit frame passes every check.
13. evaluator: a frame seven degrees off is blocked for tilt.
14. gate: capture unlocks only after a run of good frames.
15. gate: a capture resets the run.

Use smooth gradients and sine patterns for the tilt tests, never hard black/white stripes: a hard stripe pattern aliases into axis-aligned steps and the gradient histogram then reads the staircase, not the rotation. That failure looks like a bug in the maths when it is a bug in the test.

## 8. Verification gates

Run these, in this order, at the end of every phase:

```
flutter pub get
dart format lib test tool
flutter analyze          # must be clean, no warnings
flutter test             # must be 15 passed, 0 failed
```

Then, on a real phone, once the UI exists:

```
flutter run --release
```

and check: preview is smooth; the banner changes as you move; chips turn green one by one; the shutter unlocks after a steady frame and dims again when you shake; a photo is saved and its name is shown; killing and resuming the app does not break the stream.

## 9. Task breakdown — work in this order

**Phase 1 — scaffold.** `flutter create` the project, set `pubspec.yaml` to the single `camera` dependency, portrait lock in `main.dart`, dark theme in `app.dart`, the folder structure above, an empty `AGENTS.md`. Gate: `flutter pub get` and `flutter analyze` clean.

**Phase 2 — models and config.** `LumaFrame`, `FrameMetrics`, `QualityIssue`/`FrameQualityReport`, `QualityConfig` with every field, unit and comment. Gate: analyze clean.

**Phase 3 — measurement.** `LumaExtractor` for yuv420 and bgra8888; `MetricsCalculator` as a pure function with `MetricsRequest`; `tool/analyse_demo.dart` that prints the numbers for a flat grey frame, a dark frame, a sharp checkerboard, a blurred copy, stripes at 0/3/7 degrees and a blown-out spot. Gate: the demo prints plausible numbers (sharp checkerboard blur score in the thousands, blurred copy under 100, stripes reading 0/3/7 degrees).

**Phase 4 — evaluation and gate.** `QualityEvaluator` with the seven kinds and the exact messages, `QualityGate`. Gate: analyze clean.

**Phase 5 — tests.** All 15, written against the pure layers only. Gate: `flutter test` green. If a test fails, decide whether the test or the code is wrong, and say which in `LOG.md`.

**Phase 6 — pipeline.** `FrameAnalyzer` with throttle, skip-while-busy, isolate, error containment, `resetGate`, `dispose`. Gate: analyze clean, tests still green.

**Phase 7 — UI and capture.** Camera screen, the five widgets, permission and camera errors, capture flow with stream stop/restart, haptic on unlock, file name display. Gate: `flutter run` on a real phone, the on-device checklist above.

**Phase 8 — docs.** `README.md` (what it is, the four checks and their thresholds, how to run, how to tune, known limits), `LOG.md` (section 10), `docs/ai-prompts.md` (the prompts you were given, in order, including the ones that led nowhere). Gate: everything in section 8 green, and the README's numbers match the config file.

Commit after each phase, with a message that names the phase. Never leave the repo in a state where `flutter analyze` or `flutter test` fails.

## 10. LOG.md — write it as you go, not at the end

The log is read before the code. Keep it plain and honest:

- **What I tried, in order, and what happened.** Including the dead ends.
- **Where a suggestion from the AI or the docs was wrong, and how I found out.** One real example beats five invented ones.
- **What I measured:** device and OS, preview resolution, analyses per second, analysis time per frame, blur score for a sharp frame and for a shaky one, false rejections, false accepts. Leave a blank line where a number still has to be measured on the device; do not fill it with a guess.
- **Decisions and what each cost.**
- **What still does not work, and what I would try next.**
- **Reused code, if any.**

## 11. Working rules

- Do not invent package APIs. Before using a `camera` API, check the docs for the pinned version on pub.dev. If an API does not exist, say so and choose the documented alternative.
- If `flutter analyze` or `flutter test` fails, fix it before starting the next phase. Do not accumulate broken state.
- Do not add a package to make a test pass.
- Do not add features outside this spec: no gallery browser, no filters, no settings screen, no accounts, no network.
- Keep every number that affects the verdict in `QualityConfig`, and keep the maths free of Flutter imports so it stays testable.
- When something is genuinely ambiguous, ask one question and keep working on the rest; do not stop the whole build for it.
- Prefer deleting code to adding flags.

## 12. Definition of done

- The app runs on a real phone and the shutter unlocks only on a clean, steady frame.
- All four checks work and each one can be seen failing and passing on a real object.
- `flutter analyze` clean, `flutter test` 15 passed, 0 failed.
- Every threshold is a named constant in one file, with units and a comment.
- `README.md`, `LOG.md` and `docs/ai-prompts.md` are written and consistent with the code.
- The log names at least one place where the AI or the docs were wrong, and how it was caught.
