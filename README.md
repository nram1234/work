# FrameGuard

A single-screen Flutter app for photographing carved and embossed surfaces
(coins, plaques, engraved stone). It watches the live camera feed and tells
you, in real time, what is wrong with the current frame — too dark, too
bright, washed out, glare, blurred, or tilted. The shutter only unlocks after
the frame has been good for several consecutive frames, so the photo you take
is the frame you were told was good.

Everything is hand-written Dart: `camera` for capture, `gal` only to write
captures into the platform gallery, no ML, no image libraries, no native
code of our own.

## The four checks

All four measurements run on the luma (brightness) plane only, in one pass,
on a background isolate so the preview never blocks.

### 1. Exposure — *is there light, and not too much?*

| Threshold | Default | Unit | What moving it does |
|---|---|---|---|
| `minMeanLuma` | 55.0 | 0–255 luma | raise to demand more light; lower to accept dim corners |
| `maxMeanLuma` | 205.0 | 0–255 luma | lower to reject hot lighting sooner |
| `minP05Luma` | 25.0 | 0–255 luma | raise to demand shadow detail; lower to accept deep blacks |
| `maxClippedFraction` | 0.02 | share of pixels (0–1) | lower to call washed out sooner |
| `clippedLuma` | 250 | 0–255 luma | raise only if the camera clips whites unusually early |

From the histogram: mean luma, 5th percentile (crushed shadows), and the
share of pixels at or above `clippedLuma` (washed out).

### 2. Focus — *is it sharp enough to show the carving?*

| Threshold | Default | Unit | What moving it does |
|---|---|---|---|
| `minBlurScore` | 90.0 (**provisional**, see below) | variance of the 4-neighbour Laplacian, at sample step `blurCalibrationSampleStep` (= 2, the shipped `analysisSampleStep`) | raise to demand a sharper frame; lower to accept softer ones |

Variance of the Laplacian over interior pixels: high on sharp steps, low on
ramps. A uniform (featureless) frame has no Laplacian energy at all and is
therefore reported as blurred — correct, a flat frame carries no detail.

> **`minBlurScore` is not calibrated on a device.** It is quoted at sample
> step 2 (`blurCalibrationSampleStep`, asserted equal to the shipped
> `analysisSampleStep`): Laplacian variance is step-dependent — the test
> patterns score a blurred frame at ~18 at step 1 but ~128 at step 2
> (sharp: ~11881 vs ~28738), so the provisional 90 does **not** reject that
> step-2 blurred frame today, and the focus gate must not be described as
> working until this is measured. Procedure that sets it: run the app on a
> phone at the shipped step, point it at a sharp carved/printed surface and
> read Blur in the metrics panel, then at the same surface defocused and
> read Blur again, and set the threshold between the two readings, well
> clear of both.

### 3. Alignment — *is the surface square to the frame?*

| Threshold | Default | Unit | What moving it does |
|---|---|---|---|
| `maxTiltDegrees` | 3.0 | degrees | lower to demand a straighter hold |
| `minTiltConfidence` | 0.25 | share of gradient energy (0–1) | raise to demand clearer edges before judging; the share counts **both directions of the axis** (peak + perpendicular, 7 bins each), so directionless noise sits near 0.16 and a real carved wall near 0.9 |
| `gradientThreshold` | 12.0 | Sobel magnitude | raise to keep sensor noise out of the vote |
| `tiltSeverityFullScaleDegrees` | 45.0 | degrees | the fixed end of the severity ramp (not a knob) |

Sobel gradients feed a 90-bin orientation histogram (2° per bin); the tilt is
the dominant edge direction folded onto the nearest frame axis, averaged
over the angles *inside* the bins rather than the bin centres (so a square
frame reads 0.0°, not the 1.0° of the bin it lands in). Confidence is the
share of gradient energy in the ±3-bin window around that direction **and**
around its perpendicular — both directions of the axis — which is what lets a
wall whose structure runs two ways clear the gate. When it stays below
`minTiltConfidence` the app says
**"Cannot judge alignment - fill the frame with the surface"** instead of
guessing — a surface with no visible edges cannot support a reading.

### 4. Glare — *is a hotspot destroying the relief?*

| Threshold | Default | Unit | What moving it does |
|---|---|---|---|
| `glareHotCellFraction` | 0.40 | share of one cell (0–1) | lower to flag glare with less clipping |
| `minGlareHotCells` | 2 | cells | lower to flag a smaller hotspot |
| `glareGridColumns` × `glareGridRows` | 8 × 6 | cells | more columns = finer grid, small hotspots stand out |

The frame is split into an 8×6 grid; a cell whose clipped share reaches
`glareHotCellFraction` is "hot". A bright wall clips a little in many cells;
glare blows out one or two cells completely — the grid is what tells them
apart. Glare is suppressed when the frame is already washed out (that
complaint is louder and more useful).

### The gate

| Threshold | Default | Unit | What moving it does |
|---|---|---|---|
| `requiredConsecutiveGoodFrames` | 3 | frames | raise to demand a steadier hold |
| `displayedIssueAppearFrames` | 3 | consecutive readings | raise to show complaints more slowly (calmer banner/chips) |
| `displayedIssueClearFrames` | 3 | consecutive readings | raise to hold a complaint longer before clearing it |
| `minAnalysisIntervalMs` | 150 | milliseconds | raise to save CPU; lower for faster feedback |
| `analysisSampleStep` | 2 | pixels | raise for speed (coarser measurement) |

A frame earns a point only when it has no issues at all; any issue resets the
run to zero. `canCapture = no issues && goodRun >= 3`. The run requirement is
what stops the shutter strobing while your hand is still moving. Every
capture resets the run, so the next photo has to earn the unlock again.

The banner and chips show a *stabilised* set, not the instantaneous frame:
an issue kind joins the displayed set after `displayedIssueAppearFrames`
consecutive readings and leaves it after `displayedIssueClearFrames`
consecutive absences, and the banner sentence is the worst of the held set
(so `tiltUnknown`/`tilted` alternating on consecutive readings no longer
strobes the Align chip). Display lag never reaches the shutter: the gate
keeps deciding the unlock on the instantaneous frame, so a held issue may
keep the shutter locked, and a frame with any issue never unlocks it even
before that issue is displayed.

## How to run

```bash
flutter pub get
flutter run --release        # on a connected Android or iOS phone
```

The first launch asks for camera permission; deny it and you get a sentence
explaining what to do plus a **Try again** button. A failure to *start* the
camera is the only full-screen error: a failure while capturing (the shot,
the app-directory save, or the gallery write) leaves the preview, banner,
chips and shutter in place, restarts the image stream, and shows an inline
dismissible message saying the photo was not saved. (If the stream itself
cannot restart after a capture, that is a dead session and the full-screen
Try again panel returns.)

Checks that need no phone:

```bash
dart format lib test tool    # formatting
flutter analyze              # must be clean
flutter test                 # 53 tests, synthetic frames, no phone needed
dart run tool/analyse_demo.dart   # prints measurements for known patterns
```

## How to tune

Every number that can change a pass/fail verdict lives in exactly one file:
[`lib/config/quality_config.dart`](lib/config/quality_config.dart), each field
with its unit and a comment saying what moving it does. Nothing else in the
project hard-codes a threshold.

To tune on a real device, use the **metrics panel** in the app: it shows the
live values in the same units as the limits — Luma / p05 / p95, then Blur /
Align / Clip, then the hot-cell count and the tilt confidence, plus pixel
count, analysis time, frames analysed and analyses per second. Align shows
a dash while the tilt confidence is below `minTiltConfidence` (the reading
the evaluator refuses to judge; the Conf value says why). Put a known-good
frame in front of the camera, read the numbers, and move the limit so it
sits comfortably on the right side of them. Re-run `flutter test`
afterwards; the tests read the limits from the config, so a threshold
change can flip a test — that is the point.

## Known limits

- **Alignment needs edges.** A smooth, untextured surface is honestly
  reported as "cannot judge", and that state does not unlock the shutter.
- **Tilt is judged against the frame axes**, not against the object's own
  idea of straight: a deliberately diagonal composition is reported as tilt.
- **Glare needs `minGlareHotCells` hot cells.** A single very small
  hotspot in a large cell can slip through if it does not fill its share.
- **Luma only.** Colour casts and white-balance problems are outside what is
  measured; exposure is judged on brightness alone.
- **The measurements run on a sampled frame** (`analysisSampleStep` = 2 halves
  each dimension), so detail finer than the sample grid does not contribute.
- **The framing guide marks the measured frame, computed from the stream.**
  The dimensions of the first streamed `CameraImage` are recorded and one
  shared rectangle (pure maths in `lib/vision/preview_geometry.dart`) drives
  both the preview layout and the guide's corner marks; before the first
  frame the guide draws nothing. The `camera` plugin (0.11.4) takes a single
  `ResolutionPreset` — there is no API to request a stream size matching
  the preview — so when the plugin picks different preview and stream
  sizes, the measured area can be wider than the visible preview texture
  (e.g. a 4:3 stream behind a 16:9 preview): the guide then describes what
  is *measured*, which is wider than the box you see. **Unverified on a
  device** — the on-screen agreement between marks, texture and measured
  frame needs a physical phone to confirm.
- **Rate cap:** at most one analysis per `minAnalysisIntervalMs`, so feedback
  is at most ~6.7 readings per second by design.
- **`minBlurScore` is uncalibrated on a device** until the procedure in
  *Focus* above is run at the shipped sample step; at step 2 the synthetic
  blurred frame scores ~128 against the provisional threshold of 90, so
  blurred frames are not yet reliably rejected by the focus gate.
- **Tap to focus is not implemented.** The blur sentence only ever promised
  holding still, and the preview has no tap handler. Implementing it would
  take: a tap handler over the preview; conversion of the tap position
  into the preview's normalised coordinate space (the plugin wants the
  point mapped onto the entire un-altered preview surface, which is not
  the same rectangle as the screen once the preview is fitted/cropped);
  a call to `CameraController.setFocusPoint(Offset?)` (normalised
  `(0,0)`–`(1,1)`, `null` resets — verified in `camera` 0.11.4) and
  `setFocusMode(FocusMode.auto/locked)`; a visible focus indicator at the
  tapped point; and a return to auto-focus after a delay (`setFocusPoint`
  with `null` / `setFocusMode(FocusMode.auto)`). Platform caveats in the
  pinned plugin versions: Android (`camera_android_camerax` 0.6.30)
  implements both calls through CameraX metering points (focus point is
  AF metering only), and iOS (`camera_avfoundation` 0.9.23+2) exposes
  `setFocusPoint`/`setFocusMode` on `AVCaptureDevice`, where its
  "locked" mode maps onto one-shot `AutoFocus` rather than a true lock —
  all verified at source level only; neither platform has been exercised
  with a tap handler here, and iOS has never run on a device in this
  project.
- **Platform support:** built and verified on Android. iOS uses the
  `bgra8888` path in the extractor (converted with the standard luma
  weights), but no iOS device was available to verify it on.
- **Photos are stored twice.** The durable copy is in the app documents
  directory as `frameguard_YYYYMMDD_HHMMSS_mmm.jpg` (copied there from the
  plugin's temporary file — see `LOG.md` for why `path_provider` was
  added). After that copy succeeds, the same file is written to the
  platform gallery (MediaStore on Android, the photo library on iOS) with
  `Gal.putImage`, with no album. Permission surface, verified against
  `gal` 3.0.1's own sources: Android needs `WRITE_EXTERNAL_STORAGE` only up
  to API 28 (declared with `maxSdkVersion="28"`; from API 29 MediaStore
  inserts need no permission when no album is used), and iOS needs
  `NSPhotoLibraryAddUsageDescription` plus its add-only authorization,
  which the plugin requests itself on the first save. If the gallery write
  is denied or fails, the capture still succeeds into the app directory
  and the caption says the photo was saved in the app but not in the
  Gallery. **Unverified on a device** — the permission prompts and the
  gallery appearance need a physical phone (and, for iOS, a Mac-built
  binary); nothing here has been exercised against a real gallery yet.

## Layout of the code

```
lib/config/quality_config.dart      every threshold, one file
lib/models/                         LumaFrame, FrameMetrics, QualityIssue/report
lib/vision/luma_extractor.dart       CameraImage -> luma plane (yuv420 / bgra8888)
lib/vision/metrics_calculator.dart   the maths: pure, isolate-safe
lib/vision/quality_evaluator.dart    metrics -> issues, plus the stability gate
lib/services/frame_analysis_service.dart  throttle, skip-while-busy, isolate, errors
lib/ui/                              the one screen and its five widgets
test/                              53 tests: measurement/evaluator/gate over
                                   synthetic frames through the real extract
                                   path, LumaExtractor, FrameAnalyzer,
                                   preview geometry, start guard, widgets
tool/analyse_demo.dart               prints measurements for known patterns
```

The build log — including the dead ends and the numbers still to be measured
on a device — is in [`LOG.md`](LOG.md).
