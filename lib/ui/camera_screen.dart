import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/frame_metrics.dart';
import '../models/quality_issue.dart';
import '../services/frame_analysis_service.dart';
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // The spec's lifecycle rule: tear the stream down and start over on
      // resume. A stale gate run would describe a frame nobody is seeing.
      _teardownCamera();
      _analyzer.dispose();
      _analyzer = FrameAnalyzer();
      if (mounted) {
        setState(() {
          _report = _analyzer.report;
          _unlocked = false;
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      _startCamera();
    }
  }

  // ------------------------------------------------------------- camera

  Future<void> _startCamera() async {
    setState(() {
      _initializing = true;
      _cameraError = null;
      _captureError = null;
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
      if (!mounted) {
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
      _fail(_humanMessage(e));
    } catch (e) {
      _fail('The camera could not be started - $e');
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
    final CameraController? controller = _controller;
    _controller = null;
    _streaming = false;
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
      '$_framesAnalysed frames, analysis ${m.analysisMillis}ms, '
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
          'FrameGuard: captured -> ${stored.name} (gallery: $inGallery)');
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
        const Center(child: FramingGuide()),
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

  /// Full-bleed preview: the texture covers the screen and the overflow is
  /// cropped, rather than being squeezed into the screen's aspect ratio -
  /// a squeezed texture visibly stretches the subject, which on a framing
  /// tool is a lie about the object.
  ///
  /// The aspect calculation mirrors `CameraPreview`'s own: in a portrait
  /// orientation it lays out at `1 / aspectRatio`, and we force portrait by
  /// locking the capture orientation in [_startCamera], so this box and the
  /// widget's internal one always agree.
  Widget _preview(CameraController controller) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double aspectRatio = controller.value.aspectRatio;
        if (aspectRatio <= 0 ||
            !constraints.hasBoundedWidth ||
            !constraints.hasBoundedHeight) {
          return const SizedBox.shrink();
        }
        final double previewAspect = 1 / aspectRatio;
        final double screenAspect =
            constraints.maxWidth / constraints.maxHeight;
        final double width;
        final double height;
        if (screenAspect > previewAspect) {
          height = constraints.maxHeight;
          width = height * previewAspect;
        } else {
          width = constraints.maxWidth;
          height = width / previewAspect;
        }
        return ClipRect(
          child: Stack(
            children: <Widget>[
              Positioned(
                left: (constraints.maxWidth - width) / 2,
                top: (constraints.maxHeight - height) / 2,
                width: width,
                height: height,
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
