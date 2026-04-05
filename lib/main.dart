
import 'package:pp_camera/pp_camera.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Request camera permission
  final status = await Permission.camera.request();
  if (!status.isGranted) {
    runApp(const MaterialApp(
      home: Scaffold(
        body: Center(child: Text('Camera permission required.')),
      ),
    ));
    return;
  }

  final cameras = await availableCameras();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(),
    home: CameraScreen(cameras: cameras),
  ));
}