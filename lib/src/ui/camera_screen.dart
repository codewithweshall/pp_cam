import 'dart:ui' as ui;
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:pp_camera/src/managers/text_manager.dart';
import 'package:pp_camera/src/managers/settings_manager.dart';
import 'package:pp_camera/src/ui/settings_panel.dart';

class CameraScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  const CameraScreen({Key? key, required this.cameras}) : super(key: key);

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  int _cameraIndex = 0;
  bool _blurEnabled = true;
  bool _isDetecting = false;
  List<Rect> _faces = [];
  // Temporal smoothing / hold-on to reduce flicker when detections drop briefly.
  DateTime? _lastDetectionTimestamp;
  Duration _holdDuration = const Duration(milliseconds: 800);
  List<Rect> _smoothedFaces = [];
  // Adaptive detection interval: faster when faces present, slower when none.
  Duration _detectionInterval = const Duration(milliseconds: 200);
  DateTime? _lastProcessTime;

  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
    ),
  );
  final TextManager _textManager = TextManager();
  final SettingsManager _settingsManager = SettingsManager();

  CameraDescription get _camera => widget.cameras[_cameraIndex];

  @override
  void initState() {
    super.initState();
    // Defer until first frame so the loading spinner renders immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settingsManager.load();
      _startCamera();
    });
  }

  Future<void> _startCamera() async {
    final ctrl = CameraController(
      _camera,
      ResolutionPreset.medium,   // lower res = less CPU for face detection
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await ctrl.initialize();
    if (!mounted) return;
    _controller = ctrl;
    ctrl.startImageStream(_onFrame);
    setState(() {});
  }

  Future<void> _stopCamera() async {
    await _controller?.stopImageStream();
    await _controller?.dispose();
    _controller = null;
  }

  Future<void> _switchCamera() async {
    await _stopCamera();
    _cameraIndex = (_cameraIndex + 1) % widget.cameras.length;
    setState(() => _faces = []);
    await _startCamera();
  }

  // ── Frame processing ────────────────────────────────────────────────────────

  void _onFrame(CameraImage image) {
    final now = DateTime.now();
    if (_lastProcessTime != null && now.difference(_lastProcessTime!) < _detectionInterval) return;
    if (_isDetecting) return;
    _isDetecting = true;
    _lastProcessTime = now;
    _detectFaces(image).then((faces) {
      final now2 = DateTime.now();
      if (faces.isNotEmpty) {
        // Speed up detection while faces present for more responsive tracking
        _detectionInterval = const Duration(milliseconds: 80);
        _lastDetectionTimestamp = now2;
        _smoothedFaces = _smoothFaces(_smoothedFaces, faces, lerp: 0.6);
        if (mounted) setState(() => _faces = _smoothedFaces);
      } else {
        // Slow down when no faces to save CPU
        _detectionInterval = const Duration(milliseconds: 250);
        if (_lastDetectionTimestamp != null && now2.difference(_lastDetectionTimestamp!) < _holdDuration) {
          if (mounted) setState(() => _faces = _smoothedFaces);
        } else {
          if (mounted) setState(() => _faces = []);
        }
      }
    }).whenComplete(() => _isDetecting = false);
  }

  List<Rect> _smoothFaces(List<Rect> previous, List<Rect> current, {double lerp = 0.45}) {
    if (previous.isEmpty) return List<Rect>.from(current);
    final List<Rect> out = [];
    final int n = current.length;
    for (int i = 0; i < n; i++) {
      final Rect c = current[i];
      if (i < previous.length) {
        final Rect p = previous[i];
        out.add(_lerpRect(p, c, lerp));
      } else {
        out.add(c);
      }
    }
    return out;
  }

  Rect _lerpRect(Rect a, Rect b, double t) {
    return Rect.fromLTRB(
      ui.lerpDouble(a.left, b.left, t)!,
      ui.lerpDouble(a.top, b.top, t)!,
      ui.lerpDouble(a.right, b.right, t)!,
      ui.lerpDouble(a.bottom, b.bottom, t)!,
    );
  }

  Future<List<Rect>> _detectFaces(CameraImage image) async {
    try {
      // Build InputImage from YUV420 stream
      final WriteBuffer buf = WriteBuffer();
      for (final p in image.planes) buf.putUint8List(p.bytes);

      final inputImage = InputImage.fromBytes(
        bytes: buf.done().buffer.asUint8List(),
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: _sensorRotation(_camera.sensorOrientation),
          format: defaultTargetPlatform == TargetPlatform.android
              ? InputImageFormat.nv21
              : InputImageFormat.yuv420,
          bytesPerRow: image.planes[0].bytesPerRow,
        ),
      );

      final faces = await _detector.processImage(inputImage);
      final faceBoxes = faces.map((f) => f.boundingBox).toList();

      // Also run OCR to find numeric strings / plates and merge boxes.
      final textBoxes = await _textManager.detectSensitiveText(inputImage);

      // Merge unique boxes (simple concatenation; UI smoothing handles overlaps).
      return <Rect>[...faceBoxes, ...textBoxes];
    } catch (e) {
      debugPrint('Face detection error: $e');
      return [];
    }
  }

  InputImageRotation _sensorRotation(int degrees) {
    switch (degrees) {
      case 90:  return InputImageRotation.rotation90deg;
      case 180: return InputImageRotation.rotation180deg;
      case 270: return InputImageRotation.rotation270deg;
      default:  return InputImageRotation.rotation0deg;
    }
  }

  // ── Coordinate mapping ──────────────────────────────────────────────────────
  //
  // ML Kit returns bounding boxes in the DISPLAY coordinate space (i.e. after
  // the sensor rotation has been applied).  For a 90° sensor the display
  // dimensions are swapped compared to the raw image, so:
  //   display width  = image.height
  //   display height = image.width
  //
  // We then scale those display coordinates to the widget's pixel dimensions.
  // This is the same translation used in Google's own ML Kit Flutter examples.

  List<Rect> _mapFacesToScreen(Size widgetSize) {
    final ctrl = _controller;
    if (ctrl == null) return [];

    final rawSize = ctrl.value.previewSize ?? Size.zero;
    if (rawSize == Size.zero) return [];

    final rotation = _sensorRotation(_camera.sensorOrientation);
    final bool swapped = rotation == InputImageRotation.rotation90deg ||
        rotation == InputImageRotation.rotation270deg;

    // Display dimensions (after sensor rotation)
    final double displayW = swapped ? rawSize.height : rawSize.width;
    final double displayH = swapped ? rawSize.width  : rawSize.height;

    // Scale factors: display-space → widget-space
    final double scaleX = widgetSize.width  / displayW;
    final double scaleY = widgetSize.height / displayH;

    final bool isFront =
        _camera.lensDirection == CameraLensDirection.front;

    return _faces.map((r) {
      double left  = r.left   * scaleX;
      double top   = r.top    * scaleY;
      double right = r.right  * scaleX;
      double bottom = r.bottom * scaleY;

      // Mirror horizontally for the selfie camera
      if (isFront) {
        final l = widgetSize.width - right;
        final ri = widgetSize.width - left;
        left  = l;
        right = ri;
      }

      return Rect.fromLTRB(
        left.clamp(0.0,  widgetSize.width),
        top.clamp(0.0,   widgetSize.height),
        right.clamp(0.0, widgetSize.width),
        bottom.clamp(0.0,widgetSize.height),
      );
    }).toList();
  }

  // Build ColorFilter matrix that applies brightness and optional grayscale.
  List<double> _colorMatrix(double brightness, bool grayscale) {
    // brightness: -1..1 maps to adding offset to RGB channels.
    final double b = (brightness * 255).clamp(-255.0, 255.0);
    if (grayscale) {
      // Luminance matrix then add brightness offset
      return <double>[
        0.2126, 0.7152, 0.0722, 0, b,
        0.2126, 0.7152, 0.0722, 0, b,
        0.2126, 0.7152, 0.0722, 0, b,
        0, 0, 0, 1, 0,
      ];
    }
    return <double>[
      1, 0, 0, 0, b,
      0, 1, 0, 0, b,
      0, 0, 1, 0, b,
      0, 0, 0, 1, 0,
    ];
  }

  // ── UI ───────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;

    if (ctrl == null || !ctrl.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, constraints) {
        final widgetSize = Size(constraints.maxWidth, constraints.maxHeight);
        final mapped = _blurEnabled ? _mapFacesToScreen(widgetSize) : <Rect>[];

        return Stack(children: [
          // ── Camera preview ──────────────────────────────────────────────
          SizedBox.expand(
            child: ValueListenableBuilder<CameraSettings>(
              valueListenable: _settingsManager.notifier,
              builder: (context, s, _) {
                return ColorFiltered(
                  colorFilter: ColorFilter.matrix(_colorMatrix(s.brightness, s.grayscale)),
                  child: CameraPreview(ctrl),
                );
              },
            ),
          ),

          // ── Blur overlays (one per detected face) ───────────────────────
          ...mapped.map((rect) {
            return Positioned(
              left: rect.left,
              top: rect.top,
              width: rect.width,
              height: rect.height,
              child: ValueListenableBuilder<CameraSettings>(
                valueListenable: _settingsManager.notifier,
                builder: (context, s, _) {
                  // Overlay types: none -> blur (default), emoji -> text, image -> image file
                  if (s.overlayType == OverlayType.emoji) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        color: Colors.black.withOpacity(0.15),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: Text(s.overlayEmoji, style: const TextStyle(fontSize: 200)),
                          ),
                        ),
                      ),
                    );
                  } else if (s.overlayType == OverlayType.image && s.overlayImagePath != null) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(File(s.overlayImagePath!), fit: BoxFit.cover),
                    );
                  }

                  // Default: blurred backdrop
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                      child: Container(color: Colors.black.withOpacity(0.1)),
                    ),
                  );
                },
              ),
            );
          }),

          // ── Top controls ────────────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Blur toggle
                  _IconBtn(
                    icon: _blurEnabled ? Icons.blur_on : Icons.blur_off,
                    onTap: () => setState(() => _blurEnabled = !_blurEnabled),
                  ),
                  // Settings
                  _IconBtn(
                    icon: Icons.settings,
                    onTap: () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => SettingsPanel(manager: _settingsManager),
                    ),
                  ),
                  // Switch camera (only if more than one camera)
                  if (widget.cameras.length > 1)
                    _IconBtn(
                      icon: Icons.cameraswitch,
                      onTap: _switchCamera,
                    ),
                ],
              ),
            ),
          ),

          // ── Face count badge ────────────────────────────────────────────
          if (_blurEnabled && _faces.isNotEmpty)
            Positioned(
              bottom: 100,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_faces.length} face${_faces.length == 1 ? '' : 's'} blurred',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ),
            ),

          // ── Capture button ──────────────────────────────────────────────
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32),
              child: GestureDetector(
                onTap: _capture,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    color: Colors.white24,
                  ),
                  child: const Icon(Icons.camera_alt,
                      color: Colors.white, size: 32),
                ),
              ),
            ),
          ),
        ]);
      }),
    );
  }

  Future<void> _capture() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    try {
      final file = await ctrl.takePicture();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved: ${file.path.split('/').last}'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('Capture error: $e');
    }
  }

  @override
  void dispose() {
    _stopCamera();
    _detector.close();
    _textManager.dispose();
    super.dispose();
  }
}

// ── Small helper widget ───────────────────────────────────────────────────────

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.black45,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: Colors.white, size: 28),
        ),
      );
}