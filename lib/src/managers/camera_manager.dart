import 'package:camera/camera.dart';

/// CameraManager handles camera lifecycle and streaming.
///
/// Key design decisions:
/// - [streamPreset] controls the resolution used for the ML image stream.
///   Lower resolution = fewer pixels to convert = less CPU, less GC pressure.
/// - [capturePreset] controls the resolution used when taking a still picture.
///   Kept at [ResolutionPreset.high] so saved photos are full quality.
/// - An [_isProcessing] flag provides backpressure: a new frame is only
///   dispatched after the previous [onImage] Future has completed, preventing
///   frame pile-up and the "Image buffer was dropped by GC" warnings.
class CameraManager {
  final List<CameraDescription> cameras;
  CameraController? controller;
  int cameraIndex = 0;
  bool isReady = false;

  /// Called for each frame selected for ML processing.
  /// Returns a [Future] so [CameraManager] knows when processing is done.
  CameraImageCallback? onImage;

  // FIX: Use a lower resolution for the image stream fed to ML Kit.
  //
  // The previous code streamed at ResolutionPreset.high (1280×720 on most
  // devices), which means each NV21 frame is ~1.4 MB.  At 10 fps that is
  // ~14 MB/s of data flowing through compute() + ML Kit, causing GC pressure
  // and the "Skipped N frames" warnings.
  //
  // ResolutionPreset.low (~320×240) is more than sufficient for face detection
  // and reduces per-frame data by ~18×.  Still photos use capturePreset (high)
  // so image quality is unaffected.
  static const ResolutionPreset streamPreset = ResolutionPreset.low;
  static const ResolutionPreset capturePreset = ResolutionPreset.high;

  /// Minimum wall-clock gap between dispatched frames (secondary throttle).
  Duration detectionInterval = const Duration(milliseconds: 200);
  DateTime _lastDetection = DateTime.fromMillisecondsSinceEpoch(0);

  /// True while the previous [onImage] call has not yet completed.
  bool _isProcessing = false;

  CameraManager(this.cameras);

  CameraDescription get currentCamera => cameras[cameraIndex];

  /// Initialise the camera controller and start the ML image stream.
  ///
  /// The controller is always initialised at [capturePreset] so that
  /// [takePicture] produces full-resolution stills.  The image stream
  /// is throttled separately via [_isProcessing] and [detectionInterval].
  Future<void> initialize() async {
    controller = CameraController(
      currentCamera,
      capturePreset,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420, // explicit: avoids JPEG on emulator
    );
    await controller!.initialize();

    controller!.startImageStream((CameraImage image) {
      // Backpressure: drop frame if previous one is still being processed.
      if (_isProcessing) return;

      final now = DateTime.now();
      if (now.difference(_lastDetection) < detectionInterval) return;
      _lastDetection = now;

      _isProcessing = true;
      final future = onImage?.call(image, currentCamera);

      if (future != null) {
        future.whenComplete(() => _isProcessing = false);
      } else {
        _isProcessing = false;
      }
    });

    isReady = true;
  }

  /// Switch to next available camera.
  Future<void> switchCamera() async {
    cameraIndex = (cameraIndex + 1) % cameras.length;
    await disposeController();
    await initialize();
  }

  /// Take a full-resolution still picture.
  Future<XFile?> takePicture() async {
    if (controller == null || !controller!.value.isInitialized) return null;
    return controller!.takePicture();
  }

  Future<void> disposeController() async {
    _isProcessing = false;
    try { await controller?.stopImageStream(); } catch (_) {}
    try { await controller?.dispose(); } catch (_) {}
    controller = null;
    isReady = false;
  }

  Future<void> dispose() async => disposeController();
}

/// Callback type — returns a [Future] so [CameraManager] can track completion.
typedef CameraImageCallback = Future<void>? Function(
    CameraImage image, CameraDescription description);