import 'package:gallery_saver/gallery_saver.dart';

/// StorageManager centralizes saving media to device storage/gallery.
class StorageManager {
  /// Save image at [path] to the device gallery.
  Future<bool?> saveImage(String path) async {
    return GallerySaver.saveImage(path);
  }
}
