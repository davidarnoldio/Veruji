import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/device_check_dialog.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';

/// Layar Profil dalam kondisi awal bersih (pengguna baru tanpa nama/CV/verifikasi dummy).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final track = appState.selectedTrack;
        final displayName =
            appState.userName.isEmpty ? 'Pengguna Baru' : appState.userName;
        final initial = appState.userName.isEmpty
            ? 'V'
            : appState.userName.characters.first.toUpperCase();

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            children: [
              InkWell(
                onTap: () => _showEditNameDialog(context),
                borderRadius: BorderRadius.circular(18),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              track?.fullName ?? 'Belum memilih bidang',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Text(
                'Verifikasi Akun dan Perangkat',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    _VerificationRow(
                      icon: Icons.verified_user_outlined,
                      title: 'Registrasi Wajah',
                      subtitle: 'Satu wajah hanya untuk satu akun',
                      badge: appState.faceRegistered
                          ? 'Terverifikasi'
                          : 'Belum',
                      verified: appState.faceRegistered,
                      onTap: () {
                        appState.markFaceRegistered();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Registrasi wajah dicatat aktif.'),
                          ),
                        );
                      },
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(),
                    ),
                    _VerificationRow(
                      icon: Icons.videocam_outlined,
                      title: 'Izin Kamera & Mikrofon',
                      subtitle: 'Wajib aktif untuk tes kompetensi',
                      badge: appState.deviceVerified ? 'Aktif' : 'Belum dicek',
                      verified: appState.deviceVerified,
                      onTap: () async {
                        final ok = await showPreTestDeviceCheckDialog(
                          context: context,
                          level: appState.unlockedLevel,
                        );
                        if (ok) appState.markDeviceVerified();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Text(
                'CV dan Bidang Belajar',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _ProfileActionRow(
                title: 'Unggah CV & Analisis Karier',
                subtitle: appState.uploadedCvName != null
                    ? 'Terakhir diunggah: ${appState.uploadedCvName}'
                    : 'Belum ada CV diunggah',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CvAnalysisScreen(appState: appState),
                    ),
                  );
                },
              ),
              const Divider(),
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                title: Text(
                  'Kurangi gerakan',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                subtitle: Text(
                  'Matikan animasi jalur level dan transisi layar',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                value: appState.reduceMotion,
                activeTrackColor: AppColors.primary,
                onChanged: appState.setReduceMotion,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const VerujiLogoMark(size: 26),
                  const SizedBox(width: 8),
                  Text(
                    'VERUJI',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _confirmResetData(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.dangerSoft,
                    foregroundColor: AppColors.danger,
                  ),
                  child: const Text('Reset Semua Data'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showEditNameDialog(BuildContext context) async {
    final controller = TextEditingController(text: appState.userName);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Nama tampilan'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: 'Masukkan nama Anda'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                appState.setUserName(controller.text);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmResetData(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reset semua data?'),
          content: const Text(
            'Seluruh pilihan bidang, progres level, CV, dan riwayat lamaran akan dikembalikan ke kondisi awal (0%).',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                appState.resetAllData();
                Navigator.of(dialogContext).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Semua data telah direset ke kondisi awal.'),
                  ),
                );
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('Reset'),
            ),
          ],
        );
      },
    );
  }
}

class _VerificationRow extends StatelessWidget {
  const _VerificationRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.verified,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final bool verified;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: verified ? AppColors.mintSoft : AppColors.background,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: verified ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileActionRow extends StatelessWidget {
  const _ProfileActionRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
