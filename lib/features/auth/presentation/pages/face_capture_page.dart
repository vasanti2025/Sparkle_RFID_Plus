import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/locale/feature_strings.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../home/presentation/pages/home_page.dart';
import '../../../location/location_sync_service.dart';
import '../../data/face_api.dart';
import '../../data/face_recognition_service.dart';
import '../../data/face_store.dart';
import '../../data/models/user_model.dart';
import '../../../../core/theme/app_haptics.dart';

/// Register a face from Settings, or match one from the login face icon.
class FaceCapturePage extends StatefulWidget {
  const FaceCapturePage({required this.register, super.key});

  final bool register;

  @override
  State<FaceCapturePage> createState() => _FaceCapturePageState();
}

class _FaceCapturePageState extends State<FaceCapturePage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _faces = FaceRecognitionService.instance;
  final _api = FaceApi();
  final _store = FaceStore();

  CameraController? _camera;
  List<CameraDescription>? _cameras;
  late final AnimationController _scan;
  var _ready = false;
  var _modelReady = false;
  var _busy = false;
  var _detected = false;
  var _streaming = false;
  var _permissionDenied = false;
  var _error = '';
  var _cameraIndex = 0;
  List<double>? _latest;

  @override
  void initState() {
    super.initState();
    _scan = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_bootstrap()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _permissionDenied && mounted) {
      unawaited(_retryPermission());
    }
  }

  Future<void> _bootstrap() async {
    await _faces.ensureInitialized();
    if (!mounted) return;
    if (!_faces.isModelLoaded) {
      setState(() => _error = _faces.initError ?? tx('faceModelMissing', AppStrings.faceModelMissing));
      return;
    }
    setState(() => _modelReady = true);
    await _openCamera();
    if (!widget.register && mounted && _ready) {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (mounted) await _match();
    }
  }

  Future<void> _openCamera() async {
    setState(() {
      _permissionDenied = false;
      _error = '';
    });
    final allowed = await Permission.camera.request();
    if (!allowed.isGranted) {
      if (!mounted) return;
      setState(() {
        _permissionDenied = true;
        _error = tx('cameraPermissionRequired', AppStrings.cameraPermissionRequired);
      });
      return;
    }
    try {
      _cameras = await availableCameras();
      if (_cameras == null || _cameras!.isEmpty) throw Exception('No cameras found');
      final front = _cameras!.indexWhere((camera) => camera.lensDirection == CameraLensDirection.front);
      _cameraIndex = front == -1 ? 0 : front;
      await _start(_cameraIndex);
    } catch (error) {
      if (!mounted) return;
      final denied = error is CameraException && error.code.contains('Denied');
      setState(() {
        _permissionDenied = denied;
        _error = denied ? tx('cameraPermissionRequired', AppStrings.cameraPermissionRequired) : error.toString();
      });
    }
  }

  Future<void> _retryPermission() async {
    final status = await Permission.camera.status;
    if (status.isPermanentlyDenied || status.isRestricted) {
      await openAppSettings();
      return;
    }
    await _openCamera();
    if (!widget.register && mounted && _ready) await _match();
  }

  Future<void> _stopStream() async {
    final camera = _camera;
    if (camera == null) return;
    if (_streaming && camera.value.isStreamingImages) {
      try {
        await camera.stopImageStream();
      } catch (_) {}
    }
    _streaming = false;
  }

  Future<void> _start(int index) async {
    await _stopStream();
    await _camera?.dispose();
    final camera = CameraController(
      _cameras![index],
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: FaceRecognitionService.preferredImageFormat(),
    );
    _camera = camera;
    await camera.initialize();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _error = '';
      _detected = false;
      _latest = null;
    });
    _faces.deviceOrientationDegrees = 0;
    _streaming = true;
    await camera.startImageStream((image) async {
      if (!mounted || _busy || !_streaming) return;
      final embedding = await _faces.processCameraImage(image: image, camera: camera.description);
      if (!mounted || _busy) return;
      if (embedding != null) _latest = embedding;
      final detected = embedding != null;
      if (detected != _detected) setState(() => _detected = detected);
    });
  }

  Future<void> _flip() async {
    if (_cameras == null || _cameras!.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras!.length;
    setState(() => _ready = false);
    await _start(_cameraIndex);
  }

  Future<List<double>?> _embedding() async {
    var embedding = _latest;
    final waits = widget.register ? 25 : 40;
    final pause = Duration(milliseconds: widget.register ? 120 : 100);
    for (var i = 0; i < waits && (embedding == null || embedding.isEmpty); i++) {
      await Future<void>.delayed(pause);
      embedding = _latest;
    }
    final camera = _camera;
    if ((embedding == null || embedding.isEmpty) && camera != null && camera.value.isInitialized) {
      await _stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      for (var attempt = 0; attempt < 3 && (embedding == null || embedding.isEmpty); attempt++) {
        try {
          final file = await camera.takePicture();
          embedding = await _faces.getEmbeddingFromJpegFile(file.path);
        } catch (_) {}
      }
      if (mounted && !_streaming) {
        _streaming = true;
        await camera.startImageStream((image) async {
          if (!mounted || _busy || !_streaming) return;
          final next = await _faces.processCameraImage(image: image, camera: camera.description);
          if (next != null) _latest = next;
        });
      }
    }
    return embedding;
  }

  Future<void> _save() async {
    if (_busy || !_ready || !_modelReady) return;
    final current = await Injection.restoreSession();
    if (current is! UserModel) {
      _toast(tx('signInToRegisterFace', AppStrings.signInToRegisterFace));
      return;
    }
    setState(() => _busy = true);
    try {
      final embedding = await _embedding();
      if (embedding == null || embedding.isEmpty) {
        _toast(tx('noFaceDetected', AppStrings.noFaceDetected));
        return;
      }
      final encoded = embedding.join(',');
      final userJson = jsonEncode(current.toJson());
      await _api.saveFace({
        'Name': current.username,
        'UserId': int.tryParse(current.id) ?? current.id,
        'EmployeeId': current.staffId,
        'EmployeeJson': userJson,
        'Username': current.username,
        'ClientCode': current.clientCode,
        'BranchId': current.branchId,
        'UserType': 'User',
        'Width': 0,
        'Height': 0,
        'FaceWidth': 0,
        'FaceHeight': 0,
        'Top': 0,
        'Left': 0,
        'Right': 0,
        'Bottom': 0,
        'SmilingProbability': 0.0,
        'LeftEyeOpenProbability': 0.0,
        'RightEyeOpenProbability': 0.0,
        'FaceTimestamp': DateTime.now().toIso8601String(),
        'FaceTimeMs': DateTime.now().millisecondsSinceEpoch,
        'Embedding': encoded,
        'StatusType': true,
      });
      await _store.save(embedding: encoded, username: current.username, userJson: userJson);
      if (!mounted) return;
      _toast(tx('faceMatched', AppStrings.faceMatched));
      Navigator.pop(context);
    } catch (error) {
      _toast(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _match() async {
    if (_busy || !_ready || !_modelReady) return;
    setState(() => _busy = true);
    try {
      final embedding = await _embedding();
      if (embedding == null || embedding.isEmpty) {
        throw Exception(tx('noFaceDetected', AppStrings.noFaceDetected));
      }
      List<Map<String, dynamic>> rows = const [];
      try {
        rows = await _api.allFaces('');
      } catch (_) {}
      if (rows.isEmpty) {
        final local = await _store.read();
        final saved = userFromFaceJson(local.userJson);
        if (saved != null && saved.clientCode.isNotEmpty) {
          try {
            rows = await _api.allFaces(saved.clientCode);
          } catch (_) {}
        }
      }
      Map<String, dynamic>? best;
      var bestDistance = double.maxFinite;
      for (final face in rows) {
        final remote = FaceRecognitionService.parseEmbedding('${face['Embedding'] ?? face['embedding'] ?? ''}');
        if (remote.length != embedding.length) continue;
        final distance = FaceRecognitionService.euclideanDistance(embedding, remote);
        if (distance < bestDistance) {
          bestDistance = distance;
          best = face;
        }
      }
      UserModel? user;
      if (best != null && bestDistance < FaceRecognitionService.matchThreshold) {
        user = userFromFaceJson('${best['EmployeeJson'] ?? best['employeeJson'] ?? ''}');
      }
      if (user == null) {
        final local = await _store.read();
        final remote = FaceRecognitionService.parseEmbedding(local.embedding);
        if (remote.length == embedding.length) {
          final distance = FaceRecognitionService.euclideanDistance(embedding, remote);
          if (distance < FaceRecognitionService.matchThreshold) {
            user = userFromFaceJson(local.userJson);
          }
        }
      }
      if (user == null || user.username.isEmpty) {
        throw Exception(rows.isEmpty ? tx('noSavedFace', AppStrings.noSavedFace) : tx('faceNotRecognised', AppStrings.faceNotRecognised));
      }
      await Injection.adoptSession(user);
      AppSession.apply(
        clientCode: user.clientCode,
        userId: user.id,
        token: user.token,
        branchId: user.branchId,
        branchName: user.branchName,
        branchNo: user.branchNumber,
        employeeId: user.staffId,
        companyId: user.companyId,
        roleId: user.roleId,
        roleName: user.roleName,
        employeeName: user.displayName,
      );
      if (Injection.ready) unawaited(Injection.productSync.start(user));
      unawaited(LocationSyncService.initializeIfEnabled());
      if (!mounted) return;
      _toast(tx('faceMatched', AppStrings.faceMatched));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const HomePage()),
        (_) => false,
      );
    } catch (error) {
      _toast(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scan.dispose();
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      if (_streaming && camera.value.isStreamingImages) {
        camera.stopImageStream().whenComplete(camera.dispose);
      } else {
        camera.dispose();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.register ? tx('registerFace', AppStrings.registerFace) : tx('faceLogin', AppStrings.faceLogin);
    final status = _busy
        ? tx('pleaseWait', AppStrings.pleaseWait)
        : _detected
            ? (widget.register ? tx('faceDetectedReady', AppStrings.faceDetectedReady) : tx('faceDetectedMatching', AppStrings.faceDetectedMatching))
            : tx('scanningFace', AppStrings.scanningFace);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: _style(size: 18, weight: FontWeight.w600, color: Colors.white)),
        actions: [
          if ((_cameras?.length ?? 0) > 1)
            IconButton(onPressed: AppHaptics.press(_flip), icon: const Icon(Icons.flip_camera_ios, color: Colors.white)),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SizedBox(
                width: 260,
                height: 260,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_ready && _camera != null)
                      ClipOval(
                        child: SizedBox(
                          width: 250,
                          height: 250,
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: _camera!.value.previewSize?.height ?? 250,
                              height: _camera!.value.previewSize?.width ?? 250,
                              child: CameraPreview(_camera!),
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        width: 250,
                        height: 250,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(color: Color(0xFF212121), shape: BoxShape.circle),
                        child: _error.isEmpty
                            ? const CircularProgressIndicator(color: AppColors.champagne)
                            : Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(_error, textAlign: TextAlign.center, style: _style(size: 12, color: Colors.white70)),
                              ),
                      ),
                    Container(
                      width: 258,
                      height: 258,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _detected ? const Color(0xFF3E6B4E) : AppColors.goldText, width: 4),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: _scan,
                      builder: (context, _) {
                        return Positioned(
                          top: 20 + (_scan.value * 210),
                          child: Container(width: 220, height: 3, color: AppColors.champagne),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            color: const Color(0xFF121212),
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
            child: Column(
              children: [
                Text(tx('alignFaceInCircle', AppStrings.alignFaceInCircle), textAlign: TextAlign.center, style: _style(size: 16, weight: FontWeight.w600, color: Colors.white)),
                const SizedBox(height: 8),
                Text(status, textAlign: TextAlign.center, style: _style(size: 13, color: _detected ? const Color(0xFF8FCB9B) : Colors.white54)),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: AppHaptics.press(_permissionDenied
                        ? _retryPermission
                        : (_busy || !_ready || !_modelReady)
                            ? null
                            : (widget.register ? _save : _match)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.charcoal,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(
                            _permissionDenied
                                ? tx('allowCamera', AppStrings.allowCamera)
                                : (widget.register ? tx('saveFace', AppStrings.saveFace) : tx('faceLogin', AppStrings.faceLogin)),
                            style: _style(size: 15, weight: FontWeight.w600, color: Colors.white),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

TextStyle _style({required double size, FontWeight weight = FontWeight.w400, Color color = Colors.white}) {
  return TextStyle(fontFamily: 'Inter', fontFamilyFallback: const <String>[], fontSize: size, fontWeight: weight, color: color);
}
