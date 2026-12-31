import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Layar penuh Konfirmasi Bidang (`konfirmasi_bidang.png`) dengan konfirmasi dua kali
/// sebelum bidang belajar dikunci hingga progres 100%.
class TrackConfirmationScreen extends StatefulWidget {
  const TrackConfirmationScreen({
    super.key,
    required this.trackName,
  });

  final String trackName;

  @override
  State<TrackConfirmationScreen> createState() =>
      _TrackConfirmationScreenState();
}

class _TrackConfirmationScreenState extends State<TrackConfirmationScreen> {
  int _step = 1;

  @override
  Widget build(BuildContext context) {
    final isSecondStep = _step == 2;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Konfirmasi')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isSecondStep
                    ? 'Konfirmasi terakhir kunci bidang?'
                    : 'Kunci bidang belajar?',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                isSecondStep
                    ? 'Yakin mengunci bidang ${widget.trackName} sekarang? Penggantian bidang baru tersedia kembali setelah seluruh 10 level selesai (100%).'
                    : 'Bidang ${widget.trackName} hanya bisa diganti saat progres 0% atau 100%.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    if (!isSecondStep) {
                      setState(() => _step = 2);
                      return;
                    }
                    await showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (dialogContext) {
                        return AlertDialog(
                          title: const Row(
                            children: [
                              Icon(
                                Icons.verified_rounded,
                                color: AppColors.primaryInk,
                                size: 22,
                              ),
                              SizedBox(width: 8),
                              Expanded(child: Text('Bidang Berhasil Dikunci')),
                            ],
                          ),
                          content: Text(
                            'Kamu telah memilih dan mengunci bidang ${widget.trackName}.\n\n'
                            'Seluruh 10 bab di Pusat Pembelajaran kini aktif untuk bidang ini. Pergantian bidang baru dapat dilakukan kembali setelah seluruh 10 bab selesai (100%).',
                          ),
                          actions: [
                            FilledButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(),
                              child: const Text('Mengerti & Lanjutkan'),
                            ),
                          ],
                        );
                      },
                    );
                    if (!context.mounted) return;
                    Navigator.of(context).pop(true);
                  },
                  child: Text(
                    isSecondStep ? 'Ya, Kunci Bidang' : 'Kunci Bidang',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Batal'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
