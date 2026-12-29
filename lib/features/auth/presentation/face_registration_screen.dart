import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/brand_curtain_reveal.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/face_profile_storage.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';

enum _RegistrationStage {
  alignStraight,
  livenessCheck,
  lockAndSave,
  saved,
}

/// Layar Registrasi Wajah CBT ketat (3 tahap + liveness anti-foto)
/// dengan penyimpanan tanda tangan biometrik & foto referensi permanen di perangkat.
class FaceRegistrationScreen extends StatefulWidget {
  const FaceRegistrationScreen({
    super.key,
    required this.appState,
    this.pendingName,
    this.pendingEmail,
  });

  final AppState appState;
  final String? pendingName;
  final String? pendingEmail;

  @override
  State<FaceRegistrationScreen> createState() => _FaceRegistrationScreenState();
}

class _FaceRegistrationScreenState extends State<FaceRegistrationScreen> {
  late final CbtFaceProctoringController _proctoringController;

  _RegistrationStage _stage = _RegistrationStage.alignStraight;
  DateTime? _stableStartedAt;
  bool _sawBlinkClosed = false;
  bool _isSaving = false;
  FaceBiometricSignature? _capturedSignature;
  String? _savedPhotoPath;

  static const int _stage1HoldMs = 1200;
  static const int _stage3HoldMs = 650;

  bool get _isMobilePlatform =>
      kIsWeb || Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _proctoringController = CbtFaceProctoringController();
    _proctoringController.addListener(_onTelemetryUpdate);
    _proctoringController.initialize();
  }

  @override
  void dispose() {
    _proctoringController.removeListener(_onTelemetryUpdate);
    _proctoringController.dispose();
    super.dispose();
  }

  void _onTelemetryUpdate() {
    if (!mounted ||
        !_proctoringController.isCameraReady ||
        _isSaving ||
        _stage == _RegistrationStage.saved) {
      return;
    }

    final t = _proctoringController.telemetry;
    final now = DateTime.now();

    if (_stage == _RegistrationStage.alignStraight) {
      if (t.isAlignedForRegistration && t.signature != null) {
        _stableStartedAt ??= now;
        final held = now.difference(_stableStartedAt!).inMilliseconds;
        if (held >= _stage1HoldMs) {
          _stableStartedAt = null;
          _sawBlinkClosed = false;
          setState(() => _stage = _RegistrationStage.livenessCheck);
        }
      } else {
        _stableStartedAt = null;
      }
      return;
    }

    if (_stage == _RegistrationStage.livenessCheck) {
      if (t.faceCount != 1) {
        _sawBlinkClosed = false;
        return;
      }
      // Uji keaktifan anti-foto: menoleh >= 14 derajat ATAU berkedip alami.
      final turnedHead = t.yawDegrees.abs() >= 14;
      if (t.leftEyeOpenProb < 0.28 && t.rightEyeOpenProb < 0.28) {
        _sawBlinkClosed = true;
      }
      final completedBlink =
          _sawBlinkClosed && t.leftEyeOpenProb > 0.55 && t.rightEyeOpenProb > 0.55;

      if (turnedHead || completedBlink) {
        _stableStartedAt = null;
        setState(() => _stage = _RegistrationStage.lockAndSave);
      }
      return;
    }

    if (_stage == _RegistrationStage.lockAndSave) {
      if (t.isAlignedForRegistration && t.signature != null) {
        _stableStartedAt ??= now;
        final held = now.difference(_stableStartedAt!).inMilliseconds;
        if (held >= _stage3HoldMs) {
          _capturedSignature = t.signature;
          _persistBiometricProfile();
        }
      } else {
        _stableStartedAt = null;
      }
    }
  }

  Future<void> _persistBiometricProfile() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    final email = widget.pendingEmail ?? widget.appState.userEmail;
    final signature = _capturedSignature ??
        const FaceBiometricSignature(
          eyeDistToFaceWidth: 0.42,
          noseToEyesRatio: 0.32,
          mouthWidthToEyeDist: 0.82,
          faceAspectRatio: 0.85,
          mouthToNoseRatio: 0.26,
        );

    // Aturan 1 wajah = 1 akun: cek duplikasi wajah lintas akun sebelum menyimpan.
    if (_capturedSignature != null) {
      final isDuplicate =
          await widget.appState.isFaceDuplicateOnAnotherAccount(signature);
      if (!mounted) return;
      if (isDuplicate) {
        setState(() {
          _isSaving = false;
          _stableStartedAt = null;
          _capturedSignature = null;
          _stage = _RegistrationStage.alignStraight;
        });
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Wajah Sudah Terdaftar'),
              content: const Text(
                'Wajah ini sudah terdaftar pada akun VERUJI lain. Satu wajah hanya dapat digunakan untuk satu akun. Silakan masuk menggunakan akun Anda yang sudah terdaftar.',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Mengerti'),
                ),
              ],
            );
          },
        );
        return;
      }
    }

    final photoPath = await _proctoringController.captureReferencePhoto();
    await widget.appState.saveRegisteredFaceProfile(
      ownerEmail: email,
      signature: signature,
      tempPhotoPath: photoPath,
    );

    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _savedPhotoPath = widget.appState.registeredFaceProfile?.photoPath;
      _stage = _RegistrationStage.saved;
    });
  }

  Future<void> _completeRegistration() async {
    await _proctoringController.releaseCamera();
    if (!mounted) return;
    await BrandCurtainHost.reveal(
      context,
      subtitle: 'Registrasi berhasil',
      showCheckmark: true,
      onMidpoint: () {
        if (widget.pendingEmail != null) {
          widget.appState.signIn(
            email: widget.pendingEmail!,
            name: widget.pendingName,
          );
        }
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      },
    );
  }

  double _currentStageProgress() {
    if (_stage == _RegistrationStage.saved) return 1.0;
    final now = DateTime.now();
    if (_stage == _RegistrationStage.alignStraight) {
      final held = _stableStartedAt == null
          ? 0
          : now.difference(_stableStartedAt!).inMilliseconds;
      return (held / _stage1HoldMs).clamp(0.0, 1.0) * 0.33;
    }
    if (_stage == _RegistrationStage.livenessCheck) {
      return 0.55;
    }
    final held = _stableStartedAt == null
        ? 0
        : now.difference(_stableStartedAt!).inMilliseconds;
    return 0.66 + (held / _stage3HoldMs).clamp(0.0, 1.0) * 0.34;
  }

  String _stageInstruction() {
    return switch (_stage) {
      _RegistrationStage.alignStraight =>
        'Tahap 1/3 · Posisikan wajah lurus di tengah oval, buka kedua mata, dan tahan stabil.',
      _RegistrationStage.livenessCheck =>
        'Tahap 2/3 · Uji keaktifan: tolehkan kepala sedikit ke kanan/kiri atau kedipkan mata.',
      _RegistrationStage.lockAndSave =>
        'Tahap 3/3 · Hadap lurus kembali ke kamera untuk mengunci dan menyimpan biometrik wajah.',
      _RegistrationStage.saved =>
        'Biometrik wajah dan foto referensi berhasil disimpan permanen di perangkat ini.',
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _proctoringController,
      builder: (context, _) {
        final telemetry = _proctoringController.telemetry;
        final isLive = _proctoringController.isCameraReady;
        final isUnavailable =
            _proctoringController.status == CbtCameraStatus.unavailable;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Registrasi Wajah CBT')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
              children: [
                if (widget.pendingEmail != null) ...[
                  const AuthProgressIndicator(currentStep: 4, totalSteps: 4),
                  const SizedBox(height: 20),
                ],
                Text(
                  'Verifikasi satu wajah satu akun',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  _stageInstruction(),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: _stage == _RegistrationStage.saved
                            ? AppColors.primaryInk
                            : AppColors.textSecondary,
                      ),
                ),
                const SizedBox(height: 12),
                VerujiGradientProgressBar(progress: _currentStageProgress()),
                const SizedBox(height: 16),
                if (_stage == _RegistrationStage.saved &&
                    !kIsWeb &&
                    _savedPhotoPath != null &&
                    File(_savedPhotoPath!).existsSync())
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: SizedBox(
                      height: 300,
                      width: double.infinity,
                      child: Image.file(
                        File(_savedPhotoPath!),
                        fit: BoxFit.cover,
                      ),
                    ),
                  )
                else
                  CbtCameraFrame(
                    controller: _proctoringController,
                    height: 300,
                  ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _CheckPill(
                      label: '1 wajah',
                      ok: _stage == _RegistrationStage.saved ||
                          (isLive && telemetry.faceCount == 1),
                    ),
                    _CheckPill(
                      label: 'Lurus ≤14°',
                      ok: _stage == _RegistrationStage.saved ||
                          (isLive &&
                              telemetry.faceCount == 1 &&
                              telemetry.yawDegrees.abs() <= 14 &&
                              telemetry.pitchDegrees.abs() <= 14),
                    ),
                    _CheckPill(
                      label: 'Mata terbuka',
                      ok: _stage == _RegistrationStage.saved ||
                          (isLive &&
                              telemetry.faceCount == 1 &&
                              telemetry.leftEyeOpenProb >= 0.40 &&
                              telemetry.rightEyeOpenProb >= 0.40),
                    ),
                    _CheckPill(
                      label: 'Jarak & tengah',
                      ok: _stage == _RegistrationStage.saved ||
                          (isLive &&
                              telemetry.isFaceCentered &&
                              telemetry.isGoodDistance),
                    ),
                    _CheckPill(
                      label: 'Uji keaktifan',
                      ok: _stage == _RegistrationStage.lockAndSave ||
                          _stage == _RegistrationStage.saved,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (_stage == _RegistrationStage.saved) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.softGreen,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_user_rounded,
                          color: AppColors.primaryInk,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Profil wajah tersimpan permanen. Wajah ini akan dicocokkan otomatis setiap kali kamu mengikuti ujian.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _completeRegistration,
                      child: const Text('Selesaikan Pendaftaran'),
                    ),
                  ),
                ] else if (isUnavailable && _isMobilePlatform) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _proctoringController.initialize(),
                      child: const Text('Coba Aktifkan Kamera Lagi'),
                    ),
                  ),
                ] else if (isUnavailable && !_isMobilePlatform) ...[
                  // Fallback hanya untuk pengujian desktop/widget test tanpa kamera fisik.
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _persistBiometricProfile,
                      child: const Text('Simpan Profil Wajah'),
                    ),
                  ),
                ] else ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: null,
                      child: Text(
                        _isSaving
                            ? 'Menyimpan biometrik wajah...'
                            : _stage == _RegistrationStage.livenessCheck
                                ? 'Menunggu gerakan kepala / kedipan...'
                                : 'Tahan wajah lurus di dalam bingkai...',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CheckPill extends StatelessWidget {
  const _CheckPill({
    required this.label,
    required this.ok,
  });

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ok ? AppColors.softGreen : AppColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: ok ? AppColors.primary : AppColors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 14,
            color: ok ? AppColors.primaryInk : AppColors.textMuted,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: ok ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
