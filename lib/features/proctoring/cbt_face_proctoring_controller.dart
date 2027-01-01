import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:langkah_karier/features/proctoring/face_profile_storage.dart';
import 'package:langkah_karier/features/proctoring/web_proctor_bridge.dart';

enum CbtCameraStatus {
  initializing,
  ready,
  unavailable,
}

/// Pelacak durasi aktual pelanggaran pengawasan:
/// - Gerakan 2 detik tidak memicu peringatan.
/// - Gerakan tepat 3,000 detik belum melewati batas.
/// - Gerakan > 3,000 detik secara terus-menerus memicu TEPAT 1 peringatan.
/// - Satu kejadian berkelanjutan (mis. 10 detik) tidak menggandakan peringatan
///   sampai kondisi kembali normal lalu terjadi pelanggaran baru.
class ProctoringEpisodeTracker {
  ProctoringEpisodeTracker({
    this.thresholdMs = CbtFaceTelemetry.violationThresholdMs,
    this.maxViolations = 3,
  });

  final int thresholdMs;
  final int maxViolations;

  DateTime? _episodeStartedAt;
  final Stopwatch _monotonicWatch = Stopwatch();
  bool _firedForCurrentEpisode = false;
  int _violationCount = 0;

  int get violationCount => _violationCount;
  bool get isDisqualified => _violationCount >= maxViolations;
  bool get hasFiredCurrentEpisode => _firedForCurrentEpisode;

  /// Evaluasi satu sampel telemetri pada waktu aktual [now] (atau monotonic Stopwatch saat real-time).
  /// Mengembalikan `true` tepat satu kali saat kejadian melewati > [thresholdMs].
  ({bool triggered, int elapsedMs}) recordSample({
    required bool hasAnomaly,
    DateTime? now,
    int? customThresholdMs,
  }) {
    if (!hasAnomaly) {
      _episodeStartedAt = null;
      _monotonicWatch
        ..stop()
        ..reset();
      _firedForCurrentEpisode = false;
      return (triggered: false, elapsedMs: 0);
    }

    final int elapsedMs;
    if (now != null) {
      _episodeStartedAt ??= now;
      elapsedMs = now.difference(_episodeStartedAt!).inMilliseconds;
    } else {
      if (!_monotonicWatch.isRunning) {
        _monotonicWatch
          ..reset()
          ..start();
      }
      elapsedMs = _monotonicWatch.elapsedMilliseconds;
    }
    final limit = customThresholdMs ?? thresholdMs;

    // Wajib strictly greater than (>), bukan >=.
    if (!_firedForCurrentEpisode && elapsedMs > limit) {
      _firedForCurrentEpisode = true;
      _violationCount += 1;
      return (triggered: true, elapsedMs: elapsedMs);
    }

    return (triggered: false, elapsedMs: elapsedMs);
  }

  void resetEpisode() {
    _episodeStartedAt = null;
    _monotonicWatch
      ..stop()
      ..reset();
    _firedForCurrentEpisode = false;
  }
}

/// Telemetri pengawasan wajah real-time bergaya CBT.
class CbtFaceTelemetry {
  const CbtFaceTelemetry({
    this.faceCount = 0,
    this.yawDegrees = 0,
    this.pitchDegrees = 0,
    this.rollDegrees = 0,
    this.eyesOpen = true,
    this.leftEyeOpenProb = 1.0,
    this.rightEyeOpenProb = 1.0,
    this.isFaceCentered = false,
    this.faceWidthRatio = 0,
    this.isCameraObstructed = false,
    this.signature,
    this.identityMismatch = false,
    this.anomalyReason,
    this.anomalyElapsedMs = 0,
  });

  final int faceCount;
  final double yawDegrees;
  final double pitchDegrees;
  final double rollDegrees;
  final bool eyesOpen;
  final double leftEyeOpenProb;
  final double rightEyeOpenProb;
  final bool isFaceCentered;
  final double faceWidthRatio;
  final bool isCameraObstructed;
  final FaceBiometricSignature? signature;
  final bool identityMismatch;
  final String? anomalyReason;
  final int anomalyElapsedMs;

  static const int violationThresholdMs = 3000;

  double get anomalyProgress =>
      (anomalyElapsedMs / violationThresholdMs).clamp(0.0, 1.0);

  bool get hasAnomaly => anomalyReason != null;

  /// Jarak wajah proporsional di dalam bingkai oval (kompatibel webcam laptop & HP).
  bool get isGoodDistance => faceWidthRatio >= 0.14 && faceWidthRatio <= 0.86;

  /// Syarat ketat registrasi wajah: tepat 1 wajah, kamera tidak terhalang,
  /// lurus (≤14°), kedua mata terbuka, jarak proporsional, dan di tengah bingkai.
  bool get isAlignedForRegistration =>
      !isCameraObstructed &&
      faceCount == 1 &&
      yawDegrees.abs() <= 14 &&
      pitchDegrees.abs() <= 14 &&
      rollDegrees.abs() <= 14 &&
      leftEyeOpenProb >= 0.40 &&
      rightEyeOpenProb >= 0.40 &&
      isFaceCentered &&
      isGoodDistance;

  /// Syarat siap tes sebelum memulai ujian.
  bool get isReadyForTest =>
      !isCameraObstructed &&
      faceCount == 1 &&
      yawDegrees.abs() <= 16 &&
      pitchDegrees >= -14 &&
      pitchDegrees <= 18 &&
      eyesOpen &&
      !identityMismatch;
}

/// Controller pengawasan wajah CBT presisi berbasis kamera depan + ML Kit on-device.
/// - Mendukung konversi YUV_420_888 -> NV21 di Android agar 100% emulator & HP terbaca ML Kit
/// - Mengekstrak tanda tangan biometrik landmark wajah & mencocokkan dengan profil terdaftar
/// - Menerapkan batas toleransi anomali tepat 3,0 detik sesuai standar CBT Veruji
class CbtFaceProctoringController extends ChangeNotifier {
  CbtFaceProctoringController({
    this.enableViolationTrigger = false,
    this.onViolationTriggered,
    this.onCameraObstructedTriggered,
    this.registeredProfile,
  });

  final bool enableViolationTrigger;
  final ValueChanged<String>? onViolationTriggered;
  final VoidCallback? onCameraObstructedTriggered;
  final RegisteredFaceProfile? registeredProfile;

  CameraController? _cameraController;
  CameraDescription? _frontCamera;
  FaceDetector? _faceDetector;

  CbtCameraStatus _status = CbtCameraStatus.initializing;
  String? _statusMessage;
  CbtFaceTelemetry _telemetry = const CbtFaceTelemetry();

  bool _isProcessingFrame = false;
  bool _isDisposed = false;
  bool _isPaused = false;
  Timer? _webPollTimer;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  final ProctoringEpisodeTracker _episodeTracker = ProctoringEpisodeTracker();

  int _lastTriggeredDurationMs = 0;

  CameraController? get cameraController => _cameraController;
  CbtCameraStatus get status => _status;
  String? get statusMessage => _statusMessage;
  CbtFaceTelemetry get telemetry => _telemetry;
  int get lastTriggeredDurationMs => _lastTriggeredDurationMs;
  bool get isCameraReady =>
      _status == CbtCameraStatus.ready &&
      (kIsWeb ||
          (_cameraController != null &&
              _cameraController!.value.isInitialized));

  /// Widget pratinjau kamera lintas platform (Android/iOS CameraPreview & Web MediaPipe video).
  Widget buildPreviewWidget() {
    if (kIsWeb) {
      return WebProctorBridge.buildPreviewWidget();
    }
    final cam = _cameraController;
    if (cam == null || !cam.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: cam.value.previewSize?.height ?? 320,
        height: cam.value.previewSize?.width ?? 480,
        child: CameraPreview(cam),
      ),
    );
  }

  Future<void> initialize({int retryCount = 0}) async {
    if (_isDisposed) return;

    if (kIsWeb) {
      _status = CbtCameraStatus.initializing;
      _statusMessage = 'Mengaktifkan kamera & deteksi wajah browser...';
      notifyListeners();

      final err = await WebProctorBridge.start(
        enableAntiCheat: enableViolationTrigger,
      );
      if (_isDisposed) {
        WebProctorBridge.stop();
        return;
      }
      if (err != null) {
        _setUnavailable(err);
        return;
      }

      _status = CbtCameraStatus.ready;
      _statusMessage = 'Kamera CBT aktif';
      notifyListeners();

      _webPollTimer?.cancel();
      _webPollTimer = Timer.periodic(
        const Duration(milliseconds: 220),
        (_) => _pollWebTelemetry(),
      );
      return;
    }

    if (!(Platform.isAndroid || Platform.isIOS)) {
      _setUnavailable(
        'Deteksi kamera on-device hanya tersedia di Android/iOS/Web.',
      );
      return;
    }

    _status = CbtCameraStatus.initializing;
    _statusMessage = 'Mengaktifkan kamera depan...';
    notifyListeners();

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
          minFaceSize: 0.16,
        ),
      );

      _status = CbtCameraStatus.ready;
      _statusMessage = 'Kamera CBT aktif';
      notifyListeners();

      await controller.startImageStream(_processCameraImage);
    } on MissingPluginException {
      _setUnavailable('Mode uji tanpa perangkat kamera aktif.');
    } on CameraException catch (e) {
      if (retryCount < 1 && e.code != 'CameraAccessDenied') {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!_isDisposed) {
          await initialize(retryCount: retryCount + 1);
          return;
        }
      }
      _setUnavailable(
        e.code == 'CameraAccessDenied'
            ? 'Izin kamera ditolak. Aktifkan izin kamera di pengaturan perangkat.'
            : 'Kamera gagal diinisialisasi (${e.code}). Ketuk Coba Ulang.',
      );
    } catch (_) {
      if (retryCount < 1) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!_isDisposed) {
          await initialize(retryCount: retryCount + 1);
          return;
        }
      }
      _setUnavailable('Kamera perangkat sedang sibuk atau tidak tersedia.');
    }
  }

  /// Melepas kamera secara sinkron sebelum layar berikutnya membuka kamera.
  Future<void> releaseCamera() async {
    _isPaused = true;
    _webPollTimer?.cancel();
    _webPollTimer = null;
    if (kIsWeb) {
      WebProctorBridge.stop();
      return;
    }
    final cam = _cameraController;
    _cameraController = null;
    if (cam != null) {
      try {
        if (cam.value.isStreamingImages) {
          await cam.stopImageStream();
        }
      } catch (_) {}
      try {
        await cam.dispose();
      } catch (_) {}
    }
    final detector = _faceDetector;
    _faceDetector = null;
    if (detector != null) {
      try {
        await detector.close();
      } catch (_) {}
    }
  }

  /// Mengambil foto referensi saat registrasi wajah selesai.
  Future<String?> captureReferencePhoto() async {
    final cam = _cameraController;
    if (cam == null || !cam.value.isInitialized) return null;
    try {
      _isPaused = true;
      if (cam.value.isStreamingImages) {
        await cam.stopImageStream();
      }
      final xfile = await cam.takePicture();
      return xfile.path;
    } catch (_) {
      return null;
    }
  }

  void pauseDetection() {
    _isPaused = true;
    _episodeTracker.resetEpisode();
    if (kIsWeb) WebProctorBridge.setAntiCheat(false);
  }

  void resumeDetection() {
    _isPaused = false;
    _episodeTracker.resetEpisode();
    if (kIsWeb) WebProctorBridge.setAntiCheat(enableViolationTrigger);
  }

  void _pollWebTelemetry() {
    if (_isDisposed || _isPaused) return;
    final raw = WebProctorBridge.pollTelemetry();
    if (raw == null) return;

    final browserViolation = raw['browserViolation'] as String?;
    if (browserViolation != null &&
        browserViolation.isNotEmpty &&
        enableViolationTrigger) {
      onViolationTriggered?.call(browserViolation);
      return;
    }

    // Jika model MediaPipe masih diunduh di latar belakang, tampilkan status informatif
    // tanpa memicu anomali palsu!
    final modelReady = raw['modelReady'] == true;
    if (!modelReady) {
      final err = raw['error'] as String?;
      _telemetry = CbtFaceTelemetry(
        anomalyReason: err ?? 'Menyiapkan deteksi wajah AI...',
      );
      notifyListeners();
      return;
    }

    final faceCount = (raw['faceCount'] as num?)?.toInt() ?? 0;
    final yaw = (raw['yawDegrees'] as num?)?.toDouble() ?? 0;
    final pitch = (raw['pitchDegrees'] as num?)?.toDouble() ?? 0;
    final roll = (raw['rollDegrees'] as num?)?.toDouble() ?? 0;
    final leftEyeProb = (raw['leftEyeOpenProb'] as num?)?.toDouble() ?? 1.0;
    final rightEyeProb = (raw['rightEyeOpenProb'] as num?)?.toDouble() ?? 1.0;
    final centered = raw['isFaceCentered'] == true;
    final widthRatio = (raw['faceWidthRatio'] as num?)?.toDouble() ?? 0;
    final obstructed = raw['cameraObstructed'] == true;
    final sigMap = raw['signature'] as Map<String, dynamic>?;
    final signature =
        sigMap != null ? FaceBiometricSignature.fromJson(sigMap) : null;

    _evaluateTelemetryValues(
      faceCount: faceCount,
      yaw: yaw,
      pitch: pitch,
      roll: roll,
      leftEyeProb: leftEyeProb,
      rightEyeProb: rightEyeProb,
      centered: centered,
      faceWidthRatio: widthRatio,
      cameraObstructed: obstructed,
      signature: signature,
      now: DateTime.now(),
    );
  }

  void _setUnavailable(String message) {
    if (_isDisposed) return;
    _status = CbtCameraStatus.unavailable;
    _statusMessage = message;
    notifyListeners();
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isDisposed ||
        _isPaused ||
        _isProcessingFrame ||
        _faceDetector == null) {
      return;
    }

    final now = DateTime.now();
    // Throttle 220ms (~4.5 FPS) agar responsif untuk liveness & akurat untuk batas 3 detik.
    if (now.difference(_lastProcessedAt).inMilliseconds < 220) return;

    _isProcessingFrame = true;
    _lastProcessedAt = now;

    try {
      final inputImage = _toInputImage(image);
      if (inputImage == null) return;

      final faces = await _faceDetector!.processImage(inputImage);
      if (_isDisposed) return;

      final obstructed = _detectAndroidCameraObstructed(
        image,
        faceCount: faces.length,
      );

      _evaluateFaces(
        faces: faces,
        imageSize: Size(image.width.toDouble(), image.height.toDouble()),
        cameraObstructed: obstructed,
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
    if (camera == null || image.planes.isEmpty) return null;

    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    if (Platform.isAndroid) {
      // Android ML Kit membutuhkan format NV21.
      // Jika Camera2 mengirim YUV_420_888 (3 plane), konversi ke NV21 secara akurat.
      if (image.planes.length == 1) {
        return InputImage.fromBytes(
          bytes: image.planes.first.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.planes.first.bytesPerRow,
          ),
        );
      }

      if (image.planes.length >= 3) {
        final nv21 = _yuv420ToNv21(image);
        return InputImage.fromBytes(
          bytes: nv21,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.width,
          ),
        );
      }
    }

    // iOS BGRA8888
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    final bytesBuffer = WriteBuffer();
    for (final plane in image.planes) {
      bytesBuffer.putUint8List(plane.bytes);
    }
    return InputImage.fromBytes(
      bytes: bytesBuffer.done().buffer.asUint8List(),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Uint8List _yuv420ToNv21(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];

    final out = Uint8List(width * height * 3 ~/ 2);
    var offset = 0;

    // Salin bidang Y tanpa padding rowStride.
    for (var row = 0; row < height; row++) {
      final rowStart = row * yPlane.bytesPerRow;
      out.setRange(offset, offset + width, yPlane.bytes, rowStart);
      offset += width;
    }

    // Interleave bidang V dan U (NV21 = YYYYYYYY VUVU).
    final uvHeight = height ~/ 2;
    final uvWidth = width ~/ 2;
    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;

    for (var row = 0; row < uvHeight; row++) {
      final uRowStart = row * uPlane.bytesPerRow;
      final vRowStart = row * vPlane.bytesPerRow;
      for (var col = 0; col < uvWidth; col++) {
        out[offset++] = vPlane.bytes[vRowStart + col * vPixelStride];
        out[offset++] = uPlane.bytes[uRowStart + col * uPixelStride];
      }
    }

    return out;
  }

  FaceBiometricSignature? _extractSignature(Face face) {
    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final nose = face.landmarks[FaceLandmarkType.noseBase]?.position;
    final leftMouth = face.landmarks[FaceLandmarkType.leftMouth]?.position;
    final rightMouth = face.landmarks[FaceLandmarkType.rightMouth]?.position;
    final box = face.boundingBox;

    if (leftEye == null ||
        rightEye == null ||
        nose == null ||
        box.width <= 1 ||
        box.height <= 1) {
      return null;
    }

    final eyeDist = math.sqrt(
      math.pow(rightEye.x - leftEye.x, 2) + math.pow(rightEye.y - leftEye.y, 2),
    );
    if (eyeDist <= 1) return null;

    final eyeMidY = (leftEye.y + rightEye.y) / 2.0;
    final noseToEyes = (nose.y - eyeMidY).abs() / box.height;

    double mouthWidthRatio = 0.82;
    double mouthToNoseRatio = 0.25;
    if (leftMouth != null && rightMouth != null) {
      final mouthW = math.sqrt(
        math.pow(rightMouth.x - leftMouth.x, 2) +
            math.pow(rightMouth.y - leftMouth.y, 2),
      );
      mouthWidthRatio = mouthW / eyeDist;
      final mouthMidY = (leftMouth.y + rightMouth.y) / 2.0;
      mouthToNoseRatio = (mouthMidY - nose.y).abs() / box.height;
    }

    return FaceBiometricSignature(
      eyeDistToFaceWidth: eyeDist / box.width,
      noseToEyesRatio: noseToEyes,
      mouthWidthToEyeDist: mouthWidthRatio,
      faceAspectRatio: box.width / box.height,
      mouthToNoseRatio: mouthToNoseRatio,
    );
  }

  /// Mendeteksi lensa kamera tertutup/terhalang (jari, lakban, kertas, sangat gelap)
  /// melalui sampling cepat kecerahan & varians bidang Y (luminance).
  bool _detectAndroidCameraObstructed(
    CameraImage image, {
    required int faceCount,
  }) {
    if (image.planes.isEmpty || image.width <= 0 || image.height <= 0) {
      return false;
    }
    final yPlane = image.planes.first;
    final bytes = yPlane.bytes;
    final stride = yPlane.bytesPerRow;
    if (bytes.isEmpty || stride <= 0) return false;

    const samples = 16;
    final stepX = math.max(1, image.width ~/ samples);
    final stepY = math.max(1, image.height ~/ samples);
    var count = 0;
    var sum = 0.0;
    var sumSq = 0.0;

    for (var y = 0; y < image.height; y += stepY) {
      final rowStart = y * stride;
      for (var x = 0; x < image.width; x += stepX) {
        final idx = rowStart + x;
        if (idx < bytes.length) {
          final v = bytes[idx].toDouble();
          sum += v;
          sumSq += v * v;
          count++;
        }
      }
    }
    if (count == 0) return false;
    final mean = sum / count;
    final variance = math.max(0.0, (sumSq / count) - (mean * mean));
    final stdDev = math.sqrt(variance);
    return mean < 22 || (stdDev < 8.5 && faceCount == 0);
  }

  void _evaluateFaces({
    required List<Face> faces,
    required Size imageSize,
    required bool cameraObstructed,
    required DateTime now,
  }) {
    double yaw = 0;
    double pitch = 0;
    double roll = 0;
    double leftEyeProb = 1.0;
    double rightEyeProb = 1.0;
    bool centered = false;
    double faceWidthRatio = 0;
    FaceBiometricSignature? signature;

    if (faces.isNotEmpty) {
      final face = faces.first;
      yaw = face.headEulerAngleY ?? 0;
      pitch = face.headEulerAngleX ?? 0;
      roll = face.headEulerAngleZ ?? 0;

      leftEyeProb = face.leftEyeOpenProbability ?? 1.0;
      rightEyeProb = face.rightEyeOpenProbability ?? 1.0;

      final box = face.boundingBox;
      final shortSide = math.min(imageSize.width, imageSize.height);
      faceWidthRatio = shortSide > 0 ? box.width / shortSide : 0;

      final centerX =
          box.center.dx / (imageSize.width == 0 ? 1 : imageSize.width);
      final centerY =
          box.center.dy / (imageSize.height == 0 ? 1 : imageSize.height);
      centered = centerX >= 0.22 &&
          centerX <= 0.78 &&
          centerY >= 0.16 &&
          centerY <= 0.84;

      signature = _extractSignature(face);
    }

    _evaluateTelemetryValues(
      faceCount: faces.length,
      yaw: yaw,
      pitch: pitch,
      roll: roll,
      leftEyeProb: leftEyeProb,
      rightEyeProb: rightEyeProb,
      centered: centered,
      faceWidthRatio: faceWidthRatio,
      cameraObstructed: cameraObstructed,
      signature: signature,
      now: now,
    );
  }

  void _evaluateTelemetryValues({
    required int faceCount,
    required double yaw,
    required double pitch,
    required double roll,
    required double leftEyeProb,
    required double rightEyeProb,
    required bool centered,
    required double faceWidthRatio,
    required bool cameraObstructed,
    required FaceBiometricSignature? signature,
    required DateTime now,
  }) {
    String? anomalyReason;
    final eyesOpen = leftEyeProb > 0.25 || rightEyeProb > 0.25;
    bool identityMismatch = false;

    if (cameraObstructed) {
      anomalyReason = 'Kamera terhalang / tertutup';
    } else if (faceCount == 0) {
      anomalyReason = 'Wajah tidak terdeteksi di depan kamera';
    } else if (faceCount > 1) {
      anomalyReason = 'Terdeteksi $faceCount wajah di bingkai kamera';
    } else {
      // Verifikasi identitas peserta terhadap profil wajah terdaftar saat kepala lurus.
      if (registeredProfile != null &&
          signature != null &&
          yaw.abs() <= 14 &&
          pitch.abs() <= 14) {
        if (!registeredProfile!.signature.matches(signature)) {
          identityMismatch = true;
        }
      }

      if (identityMismatch) {
        anomalyReason = 'Wajah tidak cocok dengan pemilik akun terdaftar';
      } else if (yaw.abs() > 16) {
        anomalyReason = yaw > 0
            ? 'Kepala menoleh ke kiri (${yaw.round()}°)'
            : 'Kepala menoleh ke kanan (${yaw.abs().round()}°)';
      } else if (pitch < -14) {
        anomalyReason = 'Kepala menunduk (${pitch.round()}°)';
      } else if (pitch > 18) {
        anomalyReason = 'Kepala mendongak (${pitch.round()}°)';
      } else if (!eyesOpen) {
        anomalyReason = 'Mata tertutup terlalu lama';
      }
    }

    final thresholdMs = cameraObstructed
        ? 2000 // Kamera terhalang memicu alert lebih cepat (> 2 detik)
        : CbtFaceTelemetry.violationThresholdMs;

    final sample = _episodeTracker.recordSample(
      hasAnomaly: anomalyReason != null,
      customThresholdMs: thresholdMs,
    );
    final elapsedMs = sample.elapsedMs;

    if (enableViolationTrigger && sample.triggered && anomalyReason != null) {
      _lastTriggeredDurationMs = elapsedMs;
      if (cameraObstructed && onCameraObstructedTriggered != null) {
        onCameraObstructedTriggered!.call();
      } else {
        onViolationTriggered?.call(
          '$anomalyReason melebihi batas ${(thresholdMs / 1000).toStringAsFixed(0)} detik.',
        );
      }
    }

    _telemetry = CbtFaceTelemetry(
      faceCount: faceCount,
      yawDegrees: yaw,
      pitchDegrees: pitch,
      rollDegrees: roll,
      eyesOpen: eyesOpen,
      leftEyeOpenProb: leftEyeProb,
      rightEyeOpenProb: rightEyeProb,
      isFaceCentered: centered,
      faceWidthRatio: faceWidthRatio,
      isCameraObstructed: cameraObstructed,
      signature: signature,
      identityMismatch: identityMismatch,
      anomalyReason: anomalyReason,
      anomalyElapsedMs: elapsedMs,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(releaseCamera());
    super.dispose();
  }
}
