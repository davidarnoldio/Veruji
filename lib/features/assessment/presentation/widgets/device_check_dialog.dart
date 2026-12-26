import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Cek kamera dan suara sebelum tes dimulai (mitigasi risiko cahaya buruk /
/// ruangan bising sesuai proposal Veruji).
Future<bool> showPreTestDeviceCheckDialog({
  required BuildContext context,
  required int level,
}) async {
  var cameraReady = true;
  var micReady = true;
  var stayInAppAgreed = false;

  final proceed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final canStart = cameraReady && micReady && stayInAppAgreed;
          return AlertDialog(
            title: Text('Cek perangkat · Level $level'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                const Text(
                  'Pastikan kondisi kamera dan mikrofon siap agar pengawasan '
                  'tidak keliru mendeteksi pelanggaran.',
                  style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                _CheckItemRow(
                  icon: Icons.videocam_outlined,
                  title: 'Kamera & pencahayaan cukup',
                  subtitle: 'Wajah terlihat jelas, hindari menoleh lebih dari 3 detik.',
                  checked: cameraReady,
                  onChanged: (v) => setModalState(() => cameraReady = v),
                ),
                const SizedBox(height: 8),
                _CheckItemRow(
                  icon: Icons.mic_none_outlined,
                  title: 'Mikrofon aktif & ruangan kondusif',
                  subtitle: 'Suara bising berlebih dapat memicu peringatan pengawasan.',
                  checked: micReady,
                  onChanged: (v) => setModalState(() => micReady = v),
                ),
                const SizedBox(height: 8),
                _CheckItemRow(
                  icon: Icons.phonelink_lock_outlined,
                  title: 'Tetap di dalam aplikasi selama tes',
                  subtitle: 'Keluar aplikasi dihitung pelanggaran. 3 peringatan = nilai 0.',
                  checked: stayInAppAgreed,
                  onChanged: (v) => setModalState(() => stayInAppAgreed = v),
                ),
              ],
            ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: canStart
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: const Text('Mulai sekarang'),
              ),
            ],
          );
        },
      );
    },
  );

  return proceed == true;
}

class _CheckItemRow extends StatelessWidget {
  const _CheckItemRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!checked),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: checked ? AppColors.emeraldSoft : AppColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: checked ? AppColors.emerald : AppColors.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              checked ? Icons.check_circle : icon,
              size: 18,
              color: checked ? AppColors.emerald : AppColors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
