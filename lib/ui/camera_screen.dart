import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/frame_metrics.dart';
import '../models/quality_issue.dart';
import '../services/camera_start_guard.dart';
import '../services/frame_analysis_service.dart';
import '../vision/preview_geometry.dart';
import 'widgets/capture_button.dart';
import 'widgets/framing_guide.dart';
import 'widgets/issue_chips.dart';
import 'widgets/metrics_panel.dart';
import 'widgets/quality_banner.dart';

/// The one screen: preview, verdict, shutter.
///
/// Everything the spec calls the pipeline hangs off here - camera lifecycle,
/// the image stream, the analysis throttle, capture. Two rules shape the
/// code:
///  * the preview must never block: analysis is fire-and-forget from this
///    widget's point of view, and every failure shows a sentence with a
///    retry instead of a stack trace;
///  * the shutter must never strobe: the unlock haptic fires only on the
///    false -> true edge of `canCapture`.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _streaming = false;

  /// Serialises [_startCamera]: overlapping starts are ignored, and a
  /// start superseded by teardown/dispose disposes its controller on
  /// arrival instead of leaking it (see `CameraStartGuard`).
  final CameraStartGuard _startGuard = CameraStartGuard();

  /// The image stream's own dimensions (sensor orientation), recorded
  /// from the first [CameraImage]. Null until that frame arrives, and
  /// reset on every (re)start: before it is known the preview falls back
  /// to the controller's aspect ratio and the framing guide draws nothing.
  Size2D? _streamSize;

  FrameAnalyzer _analyzer = FrameAnalyzer();

  bool _initializing = true;
  bool _capturing = false;

  /// Human sentence for the last camera failure, or null when healthy.
  /// This is the *start* failure class only: it replaces the whole screen
  /// (see [_errorPanel]). Capture failures use [_captureError] instead and
  /// leave the live preview in place.
  String? _cameraError;

  /// Inline, dismissible sentence for the last *capture* failure
  /// (takePicture / store / gallery), or null. The camera session and the
  /// image stream stay alive; the next capture attempt clears it.
  String? _captureError;

  FrameQualityReport? _report;
  bool _unlocked = false;
  int _framesAnalysed = 0;
  final Stopwatch _sessionClock = Stopwatch()..start();

  String? _savedFileName;

  /// Whether the last capture also reached the platform gallery. When the
  /// gallery write was denied or failed, the app-directory copy above is
  /// still the saved photo, and the caption says so in one sentence.
  bool _savedInGallery = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _report = _analyzer.report;
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _analyzer.dispose();
    _teardownCamera();
    super.dispose();
  }

  /// Lifecycle policy, per state:
  ///  * `inactive` - a transient interruption (notification shade,
  ///    control centre, a system dialog). The camera STAYS UP: tearing
  ///    the session down here made every shade-pull rebuild the camera.
  ///    The stream keeps delivering (or pauses itself) and the gate run
  ///    is left alone.
  ///  * `paused` / `hidden` / `detached` - the app is really going away:
  ///    tear the camera down and reset the analyser, so a stale gate run
  ///    can never describe a frame nobody is seeing on return.
  ///  * `resumed` - start the camera (a no-op overlap is ignored by
  ///    [_startGuard] if a start is already in flight).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _teardownCamera();
        _analyzer.dispose();
        _analyzer = FrameAnalyzer();
        if (mounted) {
          setState(() {
            _report = _analyzer.report;
            _unlocked = false;
          });
        }
      case AppLifecycleState.resumed:
        _startCamera();
    }
  }

  // ------------------------------------------------------------- camera

  Future<void> _startCamera() async {
    // Re-entry guard: a resumed event (or a retry tap) arriving while a
    // start is in flight must not build a second controller and leak the
    // first. The in-flight start publishes its own result, so ignoring
    // the overlap loses nothing.
    final int? token = _startGuard.begin();
    if (token == null) {
      return;
    }
    setState(() {
      _initializing = true;
      _cameraError = null;
      _captureError = null;
      _streamSize = null;
    });
    try {
      final List<CameraDescription> cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('noCamera', 'No camera on this device');
      }
      final CameraDescription camera = cameras.firstWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final CameraController controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
        // The extractor reads luma; pick the format each platform delivers.
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      _controller = controller;
      await controller.initialize();
      if (!mounted || !_startGuard.isCurrent(token)) {
        // The screen is gone, or teardown/a newer start superseded this
        // one while it was initialising. Dispose the controller just
        // built - unless teardown already took ownership of it (it
        // nulls _controller before disposing), to avoid a double dispose.
        if (identical(_controller, controller)) {
          _controller = null;
          await controller.dispose();
        }
        return;
      }
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      await controller.startImageStream(_onFrame);
      _streaming = true;
      debugPrint(
        'FrameGuard: camera up - ${controller.description.name}, '
        'preview ${controller.value.previewSize?.width}x'
        '${controller.value.previewSize?.height}, '
        'image ${controller.imageFormatGroup}, '
        'streaming ${controller.value.isStreamingImages}',
      );
      if (mounted) {
        setState(() => _initializing = false);
      }
    } on CameraException catch (e) {
      // A superseded start failing late must not overwrite the newer
      // start's state with its error panel.
      if (_startGuard.isCurrent(token)) {
        _fail(_humanMessage(e));
      }
    } catch (e) {
      if (_startGuard.isCurrent(token)) {
        _fail('The camera could not be started - $e');
      }
    } finally {
      _startGuard.finish(token);
    }
  }

  void _fail(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _initializing = false;
      _cameraError = message;
    });
  }

  /// Camera failures as sentences a museum visitor can act on.
  String _humanMessage(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
      case 'CameraAccessRestricted':
        return 'Camera permission is needed - allow camera access for '
            'FrameGuard in Settings, then tap Try again.';
      case 'noCamera':
        return 'No camera was found on this device.';
      case 'cameraHasBeenReleased':
      case 'cancelledCameraCapture':
        return 'The camera stopped unexpectedly - tap Try again to reopen it.';
      default:
        return 'The camera failed to start (${e.code}) - make sure no other '
            'app is using it, then tap Try again.';
    }
  }

  Future<void> _teardownCamera() async {
    // Any start still in flight is superseded now: when its controller
    // arrives, _startCamera disposes it instead of publishing it.
    _startGuard.invalidate();
    final CameraController? controller = _controller;
    _controller = null;
    _streaming = false;
    _streamSize = null;
    if (controller == null) {
      return;
    }
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } on CameraException catch (e) {
      debugPrint('FrameGuard: stream stop failed: $e');
    }
    await controller.dispose();
  }

  // ------------------------------------------------------------ analysis

  void _onFrame(CameraImage image) {
    // Record the stream's own size once: it is the only honest dimensions
    // for the measured frame, and both the preview layout and the framing
    // guide are driven from the rectangle it produces.
    if (_streamSize == null && mounted) {
      final Size2D size = Size2D(
        image.width.toDouble(),
        image.height.toDouble(),
      );
      setState(() => _streamSize = size);
    }
    // Deliberately not awaited: FrameAnalyzer throttles, skips while busy,
    // and contains its own errors, so a slow frame costs a reading, not the
    // preview.
    _analyzer.analyse(image, _onReport);
  }

  void _onReport(FrameQualityReport report) {
    if (!mounted) {
      return;
    }
    final bool unlocked = report.canCapture;
    final bool justUnlocked = unlocked && !_unlocked;
    setState(() {
      _report = report;
      _unlocked = unlocked;
      _framesAnalysed += 1;
    });
    if (justUnlocked) {
      HapticFeedback.lightImpact();
    }
    _logPerf(report);
  }

  // --------------------------------------------------------- device log

  DateTime _lastPerfLog = DateTime.fromMillisecondsSinceEpoch(0);

  /// One line every few seconds: the numbers `LOG.md` asks for, read off a
  /// real device with `flutter run --release`. Throttled so logging never
  /// becomes the thing that costs frames.
  void _logPerf(FrameQualityReport report) {
    final DateTime now = DateTime.now();
    if (now.difference(_lastPerfLog) < const Duration(seconds: 3)) {
      return;
    }
    _lastPerfLog = now;
    final FrameMetrics? m = report.metrics;
    if (m == null) {
      return;
    }
    debugPrint(
      'FrameGuard perf: ${_analysesPerSecond().toStringAsFixed(1)}/s over '
      '$_framesAnalysed frames, analysis ${report.analysisMillis ?? 0}ms, '
      'blur ${m.blurScore.toStringAsFixed(0)}, '
      'tilt ${m.tiltDegrees.toStringAsFixed(1)}deg '
      'conf ${m.tiltConfidence.toStringAsFixed(2)}, '
      'luma ${m.meanLuma.toStringAsFixed(0)} '
      'p05 ${m.p05Luma.toStringAsFixed(0)}, '
      'clip ${(m.clippedFraction * 100).toStringAsFixed(2)}% '
      'hot ${m.glareHotCells}, issues ${report.issues.length}, '
      'run ${report.goodRun}/${report.requiredGoodRun}',
    );
  }

  // ------------------------------------------------------------- capture

  Future<void> _capture() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() {
      _capturing = true;
      _captureError = null;
    });
    // The stream is stopped before takePicture below, so any failure from
    // here on means no photo was saved; the inline message says so. These
    // failures must not tear down the screen: the camera session is still
    // alive, so the preview, banner, chips and shutter stay put.
    bool captureFailed = false;
    try {
      // Spec order: stop the stream, shoot, store, restart, reset the gate.
      if (_streaming) {
        await controller.stopImageStream();
        _streaming = false;
      }
      final XFile shot = await controller.takePicture();
      final ({String name, String path}) stored = await _store(shot);
      // The app-directory copy is the durable save; the gallery write is a
      // second, best-effort copy. Its failure (denied permission included)
      // must never fail the capture - the user is told instead.
      final bool inGallery = await _saveToGallery(stored.path);
      debugPrint(
        'FrameGuard: captured -> ${stored.name} (gallery: $inGallery)',
      );
      _analyzer.resetGate();
      if (!mounted) {
        return;
      }
      setState(() {
        _savedFileName = stored.name;
        _savedInGallery = inGallery;
        _captureError = null;
        _report = _analyzer.report;
        _unlocked = false;
      });
    } on CameraException catch (e) {
      captureFailed = true;
      debugPrint('FrameGuard: capture failed: $e');
      _showCaptureError(
        'The photo was not saved - the camera reported a problem. '
        'Tap the shutter to try again.',
      );
    } catch (e) {
      captureFailed = true;
      debugPrint('FrameGuard: capture failed: $e');
      _showCaptureError(
        'The photo was not saved - tap the shutter to try again.',
      );
    } finally {
      // Always bring the preview back, even after a failure. If the
      // stream itself cannot restart, the camera session really is gone -
      // that is a start-class failure (full panel, Try again), unlike the
      // capture failure above which leaves the session alive.
      Object? restartError;
      try {
        if (mounted &&
            _controller != null &&
            _controller!.value.isInitialized &&
            !_streaming) {
          await _controller!.startImageStream(_onFrame);
          _streaming = true;
        }
      } catch (e) {
        restartError = e;
        debugPrint('FrameGuard: stream restart failed: $e');
      }
      if (restartError != null) {
        _fail(
          'The camera preview could not be restarted - tap Try again to '
          'reopen it.',
        );
      } else if (captureFailed) {
        debugPrint('FrameGuard: preview restored after failed capture');
      }
      if (mounted) {
        setState(() => _capturing = false);
      }
    }
  }

  /// Shows a capture failure inline, without touching the camera session,
  /// the controller or the image stream. No exception text reaches the
  /// screen - the details go to the device log in the catch blocks above.
  void _showCaptureError(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _captureError = message);
  }

  /// Copies the plugin's temporary capture into the app documents directory
  /// under a timestamped name, so the photo survives a cache clear. Returns
  /// the file name (for the caption) and the full path (for the gallery
  /// write that follows).
  Future<({String name, String path})> _store(XFile shot) async {
    final Directory dir = await getApplicationDocumentsDirectory();
    final String name = 'frameguard_${_timestamp(DateTime.now())}.jpg';
    final String target = '${dir.path}${Platform.pathSeparator}$name';
    await File(shot.path).copy(target);
    return (name: name, path: target);
  }

  /// Best-effort second copy, into the platform gallery (MediaStore on
  /// Android, the photo library on iOS), via the `gal` plugin. No album is
  /// used, which is what keeps the permission surface minimal (see the
  /// Android manifest and `pubspec.yaml`). `putImage` asks for permission
  /// itself when the platform needs one, so there is no pre-request here;
  /// a denial surfaces as [GalExceptionType.permissionDenied].
  ///
  /// Returns false on any failure - denied permission included - so the
  /// caller can tell the user the photo is in the app but not the Gallery.
  /// This method never throws: the capture has already succeeded by the
  /// time it runs.
  Future<bool> _saveToGallery(String path) async {
    try {
      await Gal.putImage(path);
      return true;
    } on GalException catch (e) {
      debugPrint('FrameGuard: gallery write failed (${e.type}): $e');
      return false;
    } catch (e) {
      debugPrint('FrameGuard: gallery write failed: $e');
      return false;
    }
  }

  static String _timestamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    final String ms = t.millisecond.toString().padLeft(3, '0');
    return '${t.year}${two(t.month)}${two(t.day)}'
        '_${two(t.hour)}${two(t.minute)}${two(t.second)}_$ms';
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    final String? error = _cameraError;
    if (error != null) {
      return _errorPanel(error);
    }
    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white54),
      );
    }
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: Text(
          'Starting the camera...',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }
    final FrameQualityReport report = _report!;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _preview(controller),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // No marks until the stream size is known: wrong marks are
              // worse than none. The rect itself comes from the same
              // computation that lays out the preview.
              final Rect? guideRect = _streamSize == null
                  ? null
                  : _toRect(
                      _sharedFrameRect(
                        controller,
                        Size2D(constraints.maxWidth, constraints.maxHeight),
                      ),
                    );
              return FramingGuide(measuredRect: guideRect);
            },
          ),
        ),
        Column(
          children: <Widget>[
            QualityBanner(report: report),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: IssueChips(report: report),
            ),
            const Spacer(),
            if (_captureError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: QualityBanner.colorBad.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _captureError!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Dismiss',
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white70,
                          size: 18,
                        ),
                        onPressed: () => setState(() => _captureError = null),
                      ),
                    ],
                  ),
                ),
              ),
            if (_savedFileName != null) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _savedInGallery
                      ? 'Saved $_savedFileName'
                      : 'Saved $_savedFileName in the app, but not in the '
                            'Gallery.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: MetricsPanel(
                  report: report,
                  framesAnalysed: _framesAnalysed,
                  analysesPerSecond: _analysesPerSecond(),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: CaptureButton(
                enabled: report.canCapture,
                busy: _capturing,
                onPressed: _capture,
              ),
            ),
            const SizedBox(height: 14),
          ],
        ),
      ],
    );
  }

  /// The one shared rectangle: the part of the screen the image stream
  /// covers, fitted the way this preview has always fitted (contain:
  /// whole frame visible, centred, bars on the long axis - never squeezed,
  /// which on a framing tool would lie about the object).
  ///
  /// Once the first streamed frame has told us [_streamSize], the rect is
  /// computed from the stream's own dimensions; until then it falls back
  /// to the controller's preview aspect ratio, as [_preview] did before.
  /// Both the preview layout and the framing guide consume this, so the
  /// marks sit on the boundary of what is measured - correct after
  /// rotation (recomputed from fresh constraints on every layout) and
  /// after resume ([_streamSize] is reset by [_startCamera]).
  Rect2D _sharedFrameRect(CameraController controller, Size2D screen) {
    final Size2D? stream = _streamSize;
    if (stream != null) {
      return measuredFrameRect(
        streamSize: stream,
        screenSize: screen,
        fit: PreviewFit.contain,
      );
    }
    final double aspectRatio = controller.value.aspectRatio;
    if (aspectRatio <= 0) {
      return const Rect2D(left: 0, top: 0, width: 0, height: 0);
    }
    // Fallback only: express the preview aspect as a synthetic sensor
    // size (width / height == aspectRatio) so the same swap applies.
    return measuredFrameRect(
      streamSize: Size2D(aspectRatio * 1000, 1000),
      screenSize: screen,
      fit: PreviewFit.contain,
    );
  }

  static Rect? _toRect(Rect2D rect) {
    if (rect.isEmpty) {
      return null;
    }
    return Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height);
  }

  /// Preview laid out from [_sharedFrameRect]: the texture is centred in
  /// the measured rectangle, not stretched to the screen. In portrait the
  /// `CameraPreview` widget lays out at `1 / aspectRatio` internally, and
  /// we force portrait by locking the capture orientation in
  /// [_startCamera].
  Widget _preview(CameraController controller) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) {
          return const SizedBox.shrink();
        }
        final Rect2D rect = _sharedFrameRect(
          controller,
          Size2D(constraints.maxWidth, constraints.maxHeight),
        );
        if (rect.isEmpty) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: Stack(
            children: <Widget>[
              Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: CameraPreview(controller),
              ),
            ],
          ),
        );
      },
    );
  }

  double _analysesPerSecond() {
    final double seconds = _sessionClock.elapsedMilliseconds / 1000.0;
    if (seconds <= 0 || _framesAnalysed == 0) {
      return 0.0;
    }
    return _framesAnalysed / seconds;
  }

  Widget _errorPanel(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.no_photography, color: Colors.white38, size: 44),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _startCamera,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
