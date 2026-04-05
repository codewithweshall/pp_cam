import 'dart:ui';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// TextManager: detects numeric sequences (phone numbers, plate-like tokens)
/// and returns bounding boxes in the InputImage coordinate space.
class TextManager {
  final TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  // Reuse compiled regexes to avoid recreating them on every frame.
  static final RegExp _digits = RegExp(r"\d{3,}"); // phone fragments / plate numbers
  static final RegExp _plate = RegExp(r"[A-Z0-9]{2,}[\s-]?[0-9A-Z]{1,}", caseSensitive: false);

  /// Detects sensitive text regions from an [InputImage].
  /// Returns list of `Rect` bounding boxes (or empty list).
  Future<List<Rect>> detectSensitiveText(InputImage inputImage) async {
    try {
      final result = await _recognizer.processImage(inputImage);
      final List<Rect> boxes = [];

      for (final block in result.blocks) {
        for (final line in block.lines) {
          for (final element in line.elements) {
            final String text = element.text;
            if (_digits.hasMatch(text) || _plate.hasMatch(text)) {
              final r = element.boundingBox;
              if (r != null) boxes.add(Rect.fromLTRB(r.left, r.top, r.right, r.bottom));
            }
          }
        }
      }

      return boxes;
    } catch (e) {
      // On any failure, return empty list — do not crash the app.
      return [];
    }
  }

  void dispose() {
    _recognizer.close();
  }
}
