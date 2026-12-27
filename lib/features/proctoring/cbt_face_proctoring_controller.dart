import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

enum CbtCameraStatus {
  initializing,
  ready,
  unavailable,
}

/// Telemetri pengawasan wajah real-time bergaya CBT.
class CbtFaceTelemetry {
  const CbtFaceTelemetry({
    this.faceCount = 0,
    this.yawDegrees = 0,
    this.pitchDegrees = 0,
    this.rollDegrees = 0,
    this.eyesOpen = true,
    this.isFaceCentered = false,
    this.anomalyReason,
    this.anomalyElapsedMs = 0,
  });

  final int faceCount;
  final double yawDegrees;
  final double pitchDegrees;
  final double rollDegrees;
  final bool eyesOpen;
  final bool isFaceCentered;
  final String? anomalyReason;
  final int anomalyElapsedMs;

  static const int violationThresholdMs = 3000;

  double get anomalyProgress =>
      (anomalyElapsedMs / violationThresholdMs).clamp(0.0, 1.0);

  bool get hasAnomaly => anomalyReason != null;

  /// Syarat ketat registrasi wajah: tepat 1 wajah, lurus, mata terbuka, di tengah bingkai.
  bool get isAlignedForRegistration =>
      faceCount == 1 &&
      yawDegrees.abs() <= 12 &&
      pitchDegrees.abs() <= 12 &&
      eyesOpen &&
      isFaceCentered;

  /// Syarat siap tes sebelum memulai ujian.
  bool get isReadyForTest =>
      faceCount == 1 &&
      yawDegrees.abs() <= 18 &&
      pitchDegrees >= -15 &&
      pitchDegrees <= 20;
}

/// Controller pengawasan wajah CBT presisi berbasis kamera depan + ML Kit on-device.
/// - Memproses stream kamera secara lokal (tanpa mengirim video ke server)
/// - Mengukur jumlah wajah, pose kepala (yaw/pitch/roll), dan fokus mata
/// - Menerapkan batas toleransi anomali tepat 3,0 detik sesuai proposal Veruji
class CbtFaceProctoringController extends ChangeNotifier {
  CbtFaceProctoringController({
    this.enableViolationTrigger = false,
    this.onViolationTriggered,
  });

  final bool enableViolationTrigger;
  final ValueChanged<String>? onViolationTriggered;

  CameraController? _cameraController;
  CameraDescription? _frontCamera;
  FaceDetector? _faceDetector;

  CbtCameraStatus _status = CbtCameraStatus.initializing;
  String? _statusMessage;
  CbtFaceTelemetry _telemetry = const CbtFaceTelemetry();

  bool _isProcessingFrame = false;
  bool _isDisposed = false;
  bool _isPaused = false;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _anomalyStartedAt;
  DateTime? _lastViolationFiredAt;

  CameraController? get cameraController => _cameraController;
  CbtCameraStatus get status => _status;
  String? get statusMessage => _statusMessage;
  CbtFaceTelemetry get telemetry => _telemetry;
  bool get isCameraReady =>
      _status == CbtCameraStatus.ready &&
      _cameraController != null &&
      _cameraController!.value.isInitialized;

  Future<void> initialize() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      _setUnavailable(
        'Deteksi kamera on-device hanya tersedia di Android/iOS.',
      );
      return;
    }

    try {
      final cameras = await availableCameras();
      if (_isDisposed) return;

      if (cameras.isEmpty) {
        _setUnavailable('Kamera tidak ditemukan pada perangkat ini.');
        return;
      }

      _frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        _frontCamera!,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await controller.initialize();
      if (_isDisposed) {
        await controller.dispose();
        return;
      }

      _cameraController = controller;
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.accurate,
          enableClassification: true,
          enableLandmarks: true,
          enableTracking: true,
          minFaceSize: 0.18,
        ),
      );

      _status = CbtCameraStatus.ready;
      _statusMessage = 'Kamera CBT aktif';
      notifyListeners();

      await controller.startImageStream(_processCameraImage);
    } on MissingPluginException {
      _setUnavailable('Mode uji tanpa perangkat kamera aktif.');
    } on CameraException catch (e) {
      _setUnavailable(
        e.code == 'CameraAccessDenied'
            ? 'Izin kamera ditolak. Aktifkan izin kamera di pengaturan perangkat.'
            : 'Kamera gagal diinisialisasi (${e.code}).',
      );
    } catch (_) {
      _setUnavailable('Kamera perangkat tidak tersedia saat ini.');
    }
  }

  void pauseDetection() {
    _isPaused = true;
    _anomalyStartedAt = null;
  }

  void resumeDetection() {
    _isPaused = false;
    _anomalyStartedAt = null;
  }

  void _setUnavailable(String message) {
    if (_isDisposed) return;
    _status = CbtCameraStatus.unavailable;
    _statusMessage = message;
    notifyListeners();
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isDisposed || _isPaused || _isProcessingFrame || _faceDetector == null) {
      return;
    }

    final now = DateTime.now();
    // Throttle 250ms (~4 FPS) agar akurat untuk batas 3 detik namun tetap hemat CPU/baterai.
    if (now.difference(_lastProcessedAt).inMilliseconds < 250) return;

    _isProcessingFrame = true;
    _lastProcessedAt = now;

    try {
      final inputImage = _toInputImage(image);
      if (inputImage == null) return;

      final faces = await _faceDetector!.processImage(inputImage);
      if (_isDisposed) return;

      _evaluateFaces(
        faces: faces,
        imageSize: Size(image.width.toDouble(), image.height.toDouble()),
        now: now,
      );
    } catch (_) {
      // Abaikan frame yang gagal diproses agar stream tidak berhenti.
    } finally {
      _isProcessingFrame = false;
    }
  }

  InputImage? _toInputImage(CameraImage image) {
    final camera = _frontCamera;
    if (camera == null) return null;

    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    if (image.planes.isEmpty) return null;

    final bytesBuffer = WriteBuffer();
    for (final plane in image.planes) {
      bytesBuffer.putUint8List(plane.bytes);
    }
    final bytes = bytesBuffer.done().buffer.asUint8List();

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

  void _evaluateFaces({
    required List<Face> faces,
    required Size imageSize,
    required DateTime now,
  }) {
    String? anomalyReason;
    double yaw = 0;
    double pitch = 0;
    double roll = 0;
    bool eyesOpen = true;
    bool centered = false;

    if (faces.isEmpty) {
      anomalyReason = 'Wajah tidak terdeteksi di depan kamera';
    } else if (faces.length > 1) {
      anomalyReason = 'Terdeteksi ${faces.length} wajah di bingkai kamera';
    } else {
      final face = faces.first;
      yaw = face.headEulerAngleY ?? 0;
      pitch = face.headEulerAngleX ?? 0;
      roll = face.headEulerAngleZ ?? 0;

      final leftEye = face.leftEyeOpenProbability;
      final rightEye = face.rightEyeOpenProbability;
      if (leftEye != null && rightEye != null) {
        eyesOpen = leftEye > 0.22 || rightEye > 0.22;
      }

      final box = face.boundingBox;
      final centerX = box.center.dx / (imageSize.width == 0 ? 1 : imageSize.width);
      final centerY = box.center.dy / (imageSize.height == 0 ? 1 : imageSize.height);
      centered = centerX >= 0.20 &&
          centerX <= 0.80 &&
          centerY >= 0.15 &&
          centerY <= 0.85;

      if (yaw.abs() > 18) {
        anomalyReason = yaw > 0
            ? 'Kepala menoleh ke kiri (${yaw.round()}°)'
            : 'Kepala menoleh ke kanan (${yaw.abs().round()}°)';
      } else if (pitch < -15) {
        anomalyReason = 'Kepala menunduk (${pitch.round()}°)';
      } else if (pitch > 20) {
        anomalyReason = 'Kepala mendongak (${pitch.round()}°)';
      } else if (!eyesOpen) {
        anomalyReason = 'Mata tertutup terlalu lama';
      }
    }

    int elapsedMs = 0;
    if (anomalyReason != null) {
      _anomalyStartedAt ??= now;
      elapsedMs = now.difference(_anomalyStartedAt!).inMilliseconds;

      if (enableViolationTrigger &&
          elapsedMs >= CbtFaceTelemetry.violationThresholdMs) {
        final canFire = _lastViolationFiredAt == null ||
            now.difference(_lastViolationFiredAt!).inSeconds >= 3;
        if (canFire) {
          _lastViolationFiredAt = now;
          _anomalyStartedAt = null;
          elapsedMs = 0;
          onViolationTriggered?.call(
            '$anomalyReason melebihi batas 3 detik.',
          );
        }
      }
    } else {
      _anomalyStartedAt = null;
    }

    _telemetry = CbtFaceTelemetry(
      faceCount: faces.length,
      yawDegrees: yaw,
      pitchDegrees: pitch,
      rollDegrees: roll,
      eyesOpen: eyesOpen,
      isFaceCentered: centered,
      anomalyReason: anomalyReason,
      anomalyElapsedMs: elapsedMs,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    final cam = _cameraController;
    _cameraController = null;
    if (cam != null) {
      if (cam.value.isStreamingImages) {
        unawaited(cam.stopImageStream().catchError((_) {}));
      }
      unawaited(cam.dispose());
    }
    final detector = _faceDetector;
    _faceDetector = null;
    if (detector != null) {
      unawaited(detector.close());
    }
    super.dispose();
  }
}
