import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';

/// Pratinjau kamera CBT live dengan bingkai presisi (oval guide + status sudut kepala).
class CbtCameraFrame extends StatelessWidget {
  const CbtCameraFrame({
    super.key,
    required this.controller,
    this.height = 310,
    this.showOvalGuide = true,
  });

  final CbtFaceProctoringController controller;
  final double height;
  final bool showOvalGuide;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final telemetry = controller.telemetry;
        final aligned = telemetry.isAlignedForRegistration;
        final borderColor = !controller.isCameraReady
            ? Colors.white.withValues(alpha: 0.4)
            : (aligned
                ? AppColors.mintSoft
                : (telemetry.hasAnomaly
                    ? const Color(0xFFFFB4A9)
                    : Colors.white70));

        return ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            height: height,
            width: double.infinity,
            color: AppColors.cameraFrame,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (controller.isCameraReady)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: controller.cameraController!.value.previewSize?.height ?? 320,
                      height: controller.cameraController!.value.previewSize?.width ?? 480,
                      child: CameraPreview(controller.cameraController!),
                    ),
                  )
                else
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            controller.status == CbtCameraStatus.initializing
                                ? Icons.videocam_outlined
                                : Icons.videocam_off_outlined,
                            color: Colors.white70,
                            size: 36,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            controller.status == CbtCameraStatus.initializing
                                ? 'Mengaktifkan kamera CBT...'
                                : (controller.statusMessage ??
                                    'Kamera tidak tersedia'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (showOvalGuide)
                  Center(
                    child: Container(
                      width: 158,
                      height: 204,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: borderColor, width: 2.5),
                      ),
                    ),
                  ),
                if (controller.isCameraReady)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: aligned
                                  ? AppColors.mintSoft
                                  : (telemetry.hasAnomaly
                                      ? const Color(0xFFFF8A80)
                                      : Colors.amberAccent),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              telemetry.anomalyReason ??
                                  (aligned
                                      ? 'Wajah sejajar · Siap direkam'
                                      : 'Posisikan wajah lurus di tengah oval'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Y:${telemetry.yawDegrees.round()}° P:${telemetry.pitchDegrees.round()}°',
                            style: AppTypography.timer(
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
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

/// Monitor PiP (Picture-in-Picture) ringkas + bar anomali 3 detik untuk Layar Tes CBT.
class CbtLiveProctoringMonitor extends StatelessWidget {
  const CbtLiveProctoringMonitor({
    super.key,
    required this.controller,
    required this.violationCount,
    required this.maxViolations,
    required this.onSimulateViolation,
  });

  final CbtFaceProctoringController controller;
  final int violationCount;
  final int maxViolations;
  final VoidCallback onSimulateViolation;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final telemetry = controller.telemetry;
        final isLive = controller.isCameraReady;
        final hasAnomaly = isLive && telemetry.hasAnomaly;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: hasAnomaly || violationCount > 0
                ? AppColors.warningSoft
                : AppColors.surface,
            border: Border(
              bottom: BorderSide(
                color: hasAnomaly || violationCount > 0
                    ? AppColors.warning
                    : AppColors.border,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 48,
                      height: 48,
                      color: AppColors.cameraFrame,
                      child: isLive
                          ? FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: controller.cameraController!.value.previewSize?.height ?? 60,
                                height: controller.cameraController!.value.previewSize?.width ?? 80,
                                child: CameraPreview(
                                  controller.cameraController!,
                                ),
                              ),
                            )
                          : const Icon(
                              Icons.videocam_outlined,
                              color: Colors.white70,
                              size: 20,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Kamera aktif · Mikrofon aktif',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (violationCount > 0) ...[
                              const SizedBox(width: 6),
                              Text(
                                '· $violationCount/$maxViolations',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.danger,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isLive
                              ? (telemetry.anomalyReason ??
                                  'CBT Fokus · Wajah: ${telemetry.faceCount} · Y:${telemetry.yawDegrees.round()}° P:${telemetry.pitchDegrees.round()}°')
                              : 'Pengawasan CBT aktif (kamera perangkat tidak tersedia di emulator)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: hasAnomaly
                                ? AppColors.danger
                                : AppColors.textSecondary,
                            fontWeight:
                                hasAnomaly ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isLive)
                    TextButton(
                      onPressed: onSimulateViolation,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Uji (${violationCount + 1}/$maxViolations)',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                ],
              ),
              if (hasAnomaly) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: telemetry.anomalyProgress,
                          minHeight: 5,
                          backgroundColor: AppColors.border,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.danger,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${(telemetry.anomalyElapsedMs / 1000).toStringAsFixed(1)} / 3.0 dtk',
                      style: AppTypography.timer(
                        fontSize: 11,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
