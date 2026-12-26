import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Meminta konfirmasi dua kali sebelum pengguna mulai mengerjakan soal level
/// pertama kali dan mengunci bidang pilihan sampai 10 level selesai.
Future<bool> showTrackLockDoubleConfirmDialog({
  required BuildContext context,
  required String trackName,
}) async {
  final firstConfirm = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Bidang akan terkunci'),
        content: Text(
          'Saat kamu mulai mengerjakan soal level, bidang $trackName akan '
          'terkunci dan tidak bisa diganti sampai seluruh 10 level selesai.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Lanjutkan'),
          ),
        ],
      );
    },
  );

  if (firstConfirm != true || !context.mounted) {
    return false;
  }

  final secondConfirm = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Konfirmasi terakhir'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Yakin mengunci bidang $trackName sekarang dan mulai mengerjakan tes?',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amberSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.amber),
              ),
              child: const Text(
                'Penggantian bidang baru tersedia kembali setelah Level 10 lulus '
                'dengan nilai minimal 85.',
                style: TextStyle(fontSize: 13, color: AppColors.navy),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Kunci bidang & mulai'),
          ),
        ],
      );
    },
  );

  return secondConfirm == true;
}
