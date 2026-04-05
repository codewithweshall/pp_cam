import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pp_camera/src/managers/settings_manager.dart';

class SettingsPanel extends StatefulWidget {
  final SettingsManager manager;
  const SettingsPanel({Key? key, required this.manager}) : super(key: key);

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late CameraSettings s;

  @override
  void initState() {
    super.initState();
    s = widget.manager.notifier.value;
    widget.manager.notifier.addListener(_onExternal);
  }

  void _onExternal() {
    setState(() => s = widget.manager.notifier.value);
  }

  @override
  void dispose() {
    widget.manager.notifier.removeListener(_onExternal);
    super.dispose();
  }

  Future<void> _pickImage() async {
    final XFile? f = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (f == null) return;
    widget.manager.update((c) => c.overlayImagePath = f.path);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: MediaQuery.of(context).viewInsets.add(const EdgeInsets.all(16)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Camera Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                )
              ],
            ),

            const SizedBox(height: 8),

            const Text('Brightness'),
            Slider(
              value: s.brightness,
              min: -1.0,
              max: 1.0,
              onChanged: (v) => setState(() => s = CameraSettings(
                brightness: v,
                grayscale: s.grayscale,
                overlayType: s.overlayType,
                overlayImagePath: s.overlayImagePath,
                overlayEmoji: s.overlayEmoji,
              )),
              onChangeEnd: (v) => widget.manager.update((c) => c.brightness = v),
            ),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Grayscale (B&W)'),
                Switch(
                  value: s.grayscale,
                  onChanged: (v) => widget.manager.update((c) => c.grayscale = v),
                ),
              ],
            ),

            const SizedBox(height: 8),
            const Text('Overlay'),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: const Text('None'),
                selected: s.overlayType == OverlayType.none,
                onSelected: (_) => widget.manager.update((c) => c.overlayType = OverlayType.none),
              ),
              ChoiceChip(
                label: const Text('Emoji'),
                selected: s.overlayType == OverlayType.emoji,
                onSelected: (_) => widget.manager.update((c) => c.overlayType = OverlayType.emoji),
              ),
              ChoiceChip(
                label: const Text('Image'),
                selected: s.overlayType == OverlayType.image,
                onSelected: (_) => widget.manager.update((c) => c.overlayType = OverlayType.image),
              ),
            ]),

            if (s.overlayType == OverlayType.emoji) ...[
              const SizedBox(height: 8),
              const Text('Emoji'),
              TextFormField(
                initialValue: s.overlayEmoji,
                onFieldSubmitted: (v) => widget.manager.update((c) => c.overlayEmoji = v.trim().isEmpty ? '😶' : v),
                decoration: const InputDecoration(hintText: 'Enter emoji, e.g. 😷'),
              ),
            ],

            if (s.overlayType == OverlayType.image) ...[
              const SizedBox(height: 8),
              Row(children: [
                ElevatedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Pick image'),
                ),
                const SizedBox(width: 12),
                if (s.overlayImagePath != null) Expanded(child: Text(File(s.overlayImagePath!).path.split('/').last)),
              ])
            ],

            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
