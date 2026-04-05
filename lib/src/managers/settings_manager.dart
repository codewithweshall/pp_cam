import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum OverlayType { none, emoji, image }

class CameraSettings {
  double brightness; // -1.0 .. 1.0 (0 neutral)
  bool grayscale;
  OverlayType overlayType;
  String? overlayImagePath;
  String overlayEmoji;

  CameraSettings({
    this.brightness = 0.0,
    this.grayscale = false,
    this.overlayType = OverlayType.none,
    this.overlayImagePath,
    this.overlayEmoji = '😶',
  });

  Map<String, Object?> toJson() => {
        'brightness': brightness,
        'grayscale': grayscale,
        'overlayType': overlayType.index,
        'overlayImagePath': overlayImagePath,
        'overlayEmoji': overlayEmoji,
      };

  static CameraSettings fromJson(Map<String, Object?> m) => CameraSettings(
        brightness: (m['brightness'] as double?) ?? 0.0,
        grayscale: (m['grayscale'] as bool?) ?? false,
        overlayType: OverlayType.values[(m['overlayType'] as int?) ?? 0],
        overlayImagePath: m['overlayImagePath'] as String?,
        overlayEmoji: (m['overlayEmoji'] as String?) ?? '😶',
      );
}

/// Simple manager that persists `CameraSettings` using `SharedPreferences`.
/// Exposes a [ValueNotifier] so UI can listen for changes.
class SettingsManager {
  static const _kBrightness = 'cam_brightness';
  static const _kGrayscale = 'cam_grayscale';
  static const _kOverlayType = 'cam_overlay_type';
  static const _kOverlayPath = 'cam_overlay_path';
  static const _kOverlayEmoji = 'cam_overlay_emoji';

  final ValueNotifier<CameraSettings> notifier = ValueNotifier(CameraSettings());

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final brightness = prefs.getDouble(_kBrightness) ?? 0.0;
    final grayscale = prefs.getBool(_kGrayscale) ?? false;
    final overlayType = OverlayType.values[prefs.getInt(_kOverlayType) ?? 0];
    final overlayPath = prefs.getString(_kOverlayPath);
    final overlayEmoji = prefs.getString(_kOverlayEmoji) ?? '😶';

    notifier.value = CameraSettings(
      brightness: brightness,
      grayscale: grayscale,
      overlayType: overlayType,
      overlayImagePath: overlayPath,
      overlayEmoji: overlayEmoji,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final s = notifier.value;
    await prefs.setDouble(_kBrightness, s.brightness);
    await prefs.setBool(_kGrayscale, s.grayscale);
    await prefs.setInt(_kOverlayType, s.overlayType.index);
    if (s.overlayImagePath != null) {
      await prefs.setString(_kOverlayPath, s.overlayImagePath!);
    } else {
      await prefs.remove(_kOverlayPath);
    }
    await prefs.setString(_kOverlayEmoji, s.overlayEmoji);
  }

  void update(void Function(CameraSettings) fn) {
    final next = CameraSettings(
      brightness: notifier.value.brightness,
      grayscale: notifier.value.grayscale,
      overlayType: notifier.value.overlayType,
      overlayImagePath: notifier.value.overlayImagePath,
      overlayEmoji: notifier.value.overlayEmoji,
    );
    fn(next);
    notifier.value = next;
    save();
  }

  void dispose() => notifier.dispose();
}
