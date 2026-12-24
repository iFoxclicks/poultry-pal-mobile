import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../theme.dart';

/// Camera photos can be several MB; shrink to 640px wide JPEG (~50-100 KB).
Uint8List _shrinkJpeg(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) return input;
  var image = img.bakeOrientation(decoded);
  if (image.width > 640) image = img.copyResize(image, width: 640);
  return Uint8List.fromList(img.encodeJpg(image, quality: 70));
}

/// In-app selfie camera (front camera). Pops with the JPEG bytes, or null if
/// the user closes it. There is no gallery access here by design.
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key});

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  String? _error;
  bool _taking = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    // The permission popup also pauses and resumes the app; open only once.
    if (_starting) return;
    _starting = true;
    if (_error != null) setState(() => _error = null);
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) setState(() => _error = 'No camera found on this phone.');
        return;
      }
      final cam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        cam,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      if (mounted) setState(() => _controller = controller);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = (e.code == 'CameraAccessDenied' || e.code == 'CameraAccessDeniedWithoutPrompt')
            ? 'Camera permission is required. Allow it in phone Settings and try again.'
            : 'Could not open the camera (${e.code}).';
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the camera.');
    } finally {
      _starting = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      final c = _controller;
      if (c == null) return;
      // Drop it from the screen first, so the preview never uses a closed camera.
      setState(() => _controller = null);
      c.dispose();
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      // The camera was closed when the app was left, so open it again.
      _init();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _taking) return;
    setState(() => _taking = true);
    try {
      final file = await c.takePicture();
      final Uint8List bytes = await compute(_shrinkJpeg, await file.readAsBytes());
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (_) {
      if (mounted) {
        setState(() => _taking = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not take the photo. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 15)),
                    )
                  : (c == null || !c.value.isInitialized)
                      ? const CircularProgressIndicator(color: Colors.white)
                      : AspectRatio(
                          aspectRatio: 1 / c.value.aspectRatio,
                          child: CameraPreview(c),
                        ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            if (_error == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: Center(
                  child: GestureDetector(
                    onTap: _capture,
                    child: Container(
                      width: 76,
                      height: 76,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _taking ? Colors.grey : AppColors.primaryBright,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}