import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Bar status pengawasan polos di bagian atas Layar Tes.
/// Sesuai proposal Veruji: kamera & mikrofon wajib, batas 3 peringatan -> nilai 0.
class ProctoringStatusBar extends StatelessWidget {
  const ProctoringStatusBar({
    super.key,
    required this.violationCount,
    required this.maxViolations,
    required this.onSimulateViolation,
  });

  final int violationCount;
  final int maxViolations;
  final VoidCallback onSimulateViolation;

  @override
  Widget build(BuildContext context) {
    final hasWarning = violationCount > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: hasWarning ? AppColors.amberSoft : AppColors.surface,
        border: Border(
          bottom: BorderSide(
            color: hasWarning ? AppColors.amber : AppColors.border,
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.videocam_outlined,
            size: 16,
            color: AppColors.emerald,
          ),
          const SizedBox(width: 5),
          const Text(
            'Kamera aktif',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(width: 10),
          const Icon(
            Icons.mic_none_outlined,
            size: 16,
            color: AppColors.emerald,
          ),
          const SizedBox(width: 5),
          const Text(
            'Mikrofon aktif',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
          if (hasWarning) ...[
            const SizedBox(width: 8),
            Text(
              '· Peringatan $violationCount/$maxViolations',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.danger,
              ),
            ),
          ],
          const Spacer(),
          TextButton(
            onPressed: onSimulateViolation,
            style: TextButton.styleFrom(
              foregroundColor:
                  hasWarning ? AppColors.danger : AppColors.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Uji pelanggaran (${violationCount + 1}/$maxViolations)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
