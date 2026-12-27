import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';

/// Layar Onboarding Registrasi Wajah dengan deteksi wajah CBT presisi (on-device ML Kit).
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
  bool _captured = false;

  @override
  void initState() {
    super.initState();
    _proctoringController = CbtFaceProctoringController()..initialize();
  }

  @override
  void dispose() {
    _proctoringController.dispose();
    super.dispose();
  }

  void _completeRegistration() {
    if (widget.pendingEmail != null) {
      widget.appState.signIn(
        email: widget.pendingEmail!,
        name: widget.pendingName,
      );
    }
    widget.appState.markFaceRegistered();
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _proctoringController,
      builder: (context, _) {
        final telemetry = _proctoringController.telemetry;
        final isLive = _proctoringController.isCameraReady;
        final canCapture = isLive
            ? telemetry.isAlignedForRegistration
            : _proctoringController.status == CbtCameraStatus.unavailable;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Registrasi Wajah')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                Text(
                  'Verifikasi satu wajah satu akun',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Deteksi wajah berjalan langsung di perangkat dengan standar presisi CBT (wajah tunggal, sudut kepala lurus ≤ 12°, dan mata terbuka).',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 18),
                CbtCameraFrame(
                  controller: _proctoringController,
                  height: 310,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _CheckPill(
                      label: '1 wajah terdeteksi',
                      ok: isLive && telemetry.faceCount == 1,
                    ),
                    _CheckPill(
                      label: 'Kepala lurus (≤12°)',
                      ok: isLive &&
                          telemetry.faceCount == 1 &&
                          telemetry.yawDegrees.abs() <= 12 &&
                          telemetry.pitchDegrees.abs() <= 12,
                    ),
                    _CheckPill(
                      label: 'Mata terbuka',
                      ok: isLive &&
                          telemetry.faceCount == 1 &&
                          telemetry.eyesOpen,
                    ),
                    _CheckPill(
                      label: 'Tengah bingkai',
                      ok: isLive && telemetry.isFaceCentered,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (!_captured)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: canCapture
                          ? () {
                              _proctoringController.pauseDetection();
                              setState(() => _captured = true);
                            }
                          : null,
                      child: Text(
                        isLive && !canCapture
                            ? 'Luruskan wajah ke bingkai...'
                            : 'Rekam Wajah Sekarang',
                      ),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _completeRegistration,
                      child: const Text('Selesaikan Pendaftaran'),
                    ),
                  ),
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
        color: ok ? AppColors.mintSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 14,
            color: ok ? AppColors.primary : AppColors.textMuted,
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
