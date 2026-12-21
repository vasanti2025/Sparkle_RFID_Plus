import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:permission_handler/permission_handler.dart';

import '../constants/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_haptics.dart';

/// Phone camera scan for a QR code or barcode. Tray RFID scan stays separate.
Future<String?> scanItemCode(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => const CodeScanPage()),
  );
}

class CodeScanPage extends StatefulWidget {
  const CodeScanPage({super.key});

  @override
  State<CodeScanPage> createState() => _CodeScanPageState();
}

class _CodeScanPageState extends State<CodeScanPage> {
  final _scanner = BarcodeScanner(formats: const [BarcodeFormat.all]);
  CameraController? _camera;
  var _busy = false;
  var _done = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _done = true;
    _camera?.dispose();
    _scanner.close();
    super.dispose();
  }

  Future<void> _open() async {
    final allowed = await Permission.camera.request();
    if (!allowed.isGranted) {
      if (mounted) setState(() => _error = AppStrings.cameraPermissionRequired);
      return;
    }
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('No camera');
      final back = cameras.indexWhere((camera) => camera.lensDirection == CameraLensDirection.back);
      final camera = CameraController(
        cameras[back < 0 ? 0 : back],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      _camera = camera;
      await camera.initialize();
      if (!mounted) return;
      setState(() {});
      await camera.startImageStream(_onFrame);
    } catch (_) {
      if (mounted) setState(() => _error = 'Camera could not be opened');
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _done || !mounted) return;
    final camera = _camera;
    if (camera == null) return;
    _busy = true;
    try {
      final input = _inputImage(image, camera.description);
      if (input == null) return;
      final codes = await _scanner.processImage(input);
      for (final code in codes) {
        final value = (code.rawValue ?? code.displayValue ?? '').trim();
        if (value.isEmpty) continue;
        _done = true;
        if (!mounted) return;
        AppHaptics.success();
        Navigator.of(context).pop(value);
        return;
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  InputImage? _inputImage(CameraImage image, CameraDescription camera) {
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation) ?? InputImageRotation.rotation0deg;
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null || image.planes.isEmpty) return null;
    final bytes = _bytes(image);
    if (bytes.isEmpty) return null;
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Uint8List _bytes(CameraImage image) {
    if (image.planes.length == 1) return image.planes.first.bytes;
    final buffer = BytesBuilder(copy: false);
    for (final plane in image.planes) {
      buffer.add(plane.bytes);
    }
    return buffer.takeBytes();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: AppColors.charcoal,
        foregroundColor: Colors.white,
        title: const Text('Scan QR or barcode'),
      ),
      body: _error.isNotEmpty
          ? Center(child: Text(_error, style: const TextStyle(color: Colors.white)))
          : camera == null || !camera.value.isInitialized
              ? const Center(child: CircularProgressIndicator(color: AppColors.goldText))
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    CameraPreview(camera),
                    Center(
                      child: Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.goldText, width: 2),
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
