import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

// ---------------------------------------------------------------------------
// Top-level helper for compute() — must be a free function, not a method.
// ---------------------------------------------------------------------------

/// Parameters for NV21 conversion, safe to send across isolate boundaries.
class _Nv21Params {
  final Uint8List yBytes;
  final Uint8List uBytes;
  final Uint8List vBytes;
  final int width;
  final int height;
  final int yRowStride;
  final int uvRowStride;
  final int uvPixelStride;

  const _Nv21Params({
    required this.yBytes,
    required this.uBytes,
    required this.vBytes,
    required this.width,
    required this.height,
    required this.yRowStride,
    required this.uvRowStride,
    required this.uvPixelStride,
  });
}

/// Builds a valid NV21 byte buffer from YUV_420_888 plane data.
///
/// Runs inside [compute()] on a background isolate so it never blocks the UI.
/// NV21 layout: contiguous Y rows, then interleaved V,U chroma rows.
Uint8List _buildNv21Isolate(_Nv21Params p) {
  final nv21 = Uint8List(p.width * p.height + (p.width * p.height ~/ 2));
  int idx = 0;

  // Y plane (luma)
  for (int row = 0; row < p.height; row++) {
    final int rowOffset = row * p.yRowStride;
    for (int col = 0; col < p.width; col++) {
      nv21[idx++] = p.yBytes[rowOffset + col];
    }
  }

  // Interleaved VU (NV21 is V-first)
  for (int row = 0; row < p.height ~/ 2; row++) {
    final int rowOffset = row * p.uvRowStride;
    for (int col = 0; col < p.width ~/ 2; col++) {
      final int pixelOffset = rowOffset + col * p.uvPixelStride;
      nv21[idx++] = p.vBytes[pixelOffset]; // V
      nv21[idx++] = p.uBytes[pixelOffset]; // U
    }
  }

  return nv21;
}

// ---------------------------------------------------------------------------
// MlManager
// ---------------------------------------------------------------------------

/// Detects faces used to blur sensitive regions in the camera preview.
class MlManager {
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(enableContours: false, enableLandmarks: false),
  );

  /// Detect sensitive regions (faces) from a [CameraImage].
  /// Returns bounding boxes in image coordinates, or [] on any error.
  Future<List<Rect>> detectSensitiveRegions(
      CameraImage image, CameraDescription desc) async {
    try {
      final Uint8List? bytes;
      final InputImageFormat format;

      if (defaultTargetPlatform == TargetPlatform.android) {
        // FIX 1 — Emulator safety: the Android emulator delivers camera frames
        // as JPEG (single plane).  Accessing planes[1]/planes[2] on a JPEG
        // image causes an IndexError that kills the app.
        // We detect the plane count and skip unsupported formats gracefully.
        if (image.planes.length < 3) {
          // Single-plane JPEG or unknown format — ML Kit cannot process this
          // as NV21; return empty so the UI just shows no blur overlays.
          debugPrint(
              'MlManager: skipping unsupported image format '
              '(planes=${image.planes.length}, '
              'format=${image.format.raw}) — emulator or unsupported camera.');
          return [];
        }

        // FIX 2 — Move the heavy pixel-copy loop off the main isolate.
        // Previously this ran synchronously on the UI thread, causing
        // "Skipped 99 frames" jank.  compute() runs it in a background
        // isolate; Uint8List values are transferred zero-copy via SendPort.
        final params = _Nv21Params(
          yBytes:       image.planes[0].bytes,
          uBytes:       image.planes[1].bytes,
          vBytes:       image.planes[2].bytes,
          width:        image.width,
          height:       image.height,
          yRowStride:   image.planes[0].bytesPerRow,
          uvRowStride:  image.planes[1].bytesPerRow,
          uvPixelStride: image.planes[1].bytesPerPixel ?? 1,
        );
        bytes = await compute(_buildNv21Isolate, params);
        format = InputImageFormat.nv21;
      } else {
        // iOS: YUV420 planes can be concatenated directly.
        final WriteBuffer allBytes = WriteBuffer();
        for (final Plane plane in image.planes) {
          allBytes.putUint8List(plane.bytes);
        }
        bytes = allBytes.done().buffer.asUint8List();
        format = InputImageFormat.yuv420;
      }

      if (bytes == null) return [];

      final inputImage = InputImage.fromBytes(
        bytes: bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: _rotationIntToImageRotation(desc.sensorOrientation),
          format: format,
          bytesPerRow: image.planes[0].bytesPerRow,
        ),
      );

      final faces = await _faceDetector.processImage(inputImage);
      return faces.map((f) => f.boundingBox).toList();
    } catch (e, st) {
      debugPrint('MlManager.detectSensitiveRegions error: $e\n$st');
      return [];
    }
  }

  void dispose() {
    _faceDetector.close();
  }

  InputImageRotation _rotationIntToImageRotation(int rotation) {
    switch (rotation) {
      case 90:  return InputImageRotation.rotation90deg;
      case 180: return InputImageRotation.rotation180deg;
      case 270: return InputImageRotation.rotation270deg;
      default:  return InputImageRotation.rotation0deg;
    }
  }
}