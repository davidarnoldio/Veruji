import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/device_check_dialog.dart';
import 'package:langkah_karier/features/auth/presentation/face_registration_screen.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/profile/presentation/delete_account_screen.dart';

/// Layar Profil sesuai desain editorial Stitch (`06_profil`),
/// dimulai dari kondisi awal bersih (tanpa data dummy).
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
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 120),
            children: buildEditorialStaggerChildren([
              InkWell(
                onTap: () => _showEditNameDialog(context),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.border),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryInk,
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
                          VerujiStatusPill(
                            label: track?.fullName ?? 'Belum memilih bidang',
                            isPositive: track != null,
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
              const SizedBox(height: 30),
              Text(
                'Verifikasi Akun dan Perangkat',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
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
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                FaceRegistrationScreen(appState: appState),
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
              const SizedBox(height: 30),
              Text(
                'CV dan Bidang Belajar',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Container(
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.border),
                    bottom: BorderSide(color: AppColors.border),
                  ),
                ),
                child: Column(
                  children: [
                    _ProfileActionRow(
                      title: 'Perbarui CV & Analisis Ulang',
                      subtitle: appState.uploadedCvName != null
                          ? 'Terakhir diunggah: ${appState.uploadedCvName}'
                          : 'Belum ada CV diunggah',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                CvAnalysisScreen(appState: appState),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      title: Text(
                        'Kurangi gerakan',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        'Matikan animasi jalur level dan transisi layar',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      value: appState.reduceMotion,
                      activeTrackColor: AppColors.primary,
                      onChanged: appState.setReduceMotion,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  const VerujiLogoMark(size: 22, showContainer: false),
                  const SizedBox(width: 6),
                  Text(
                    'VERUJI',
                    style: AppTypography.brandWordmark(fontSize: 15),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _confirmLogout(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                  ).copyWith(
                    backgroundBuilder: (context, states, child) => DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: child,
                    ),
                  ),
                  child: const Text('Keluar Akun'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _confirmOpenDeleteAccount(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.dangerSoft,
                    foregroundColor: AppColors.onDangerContainer,
                  ).copyWith(
                    backgroundBuilder: (context, states, child) => DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: child,
                    ),
                  ),
                  child: const Text('Hapus Akun dan Data'),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Keluar dari akun?'),
          content: const Text(
            'Progres belajar, riwayat tes, dan pelacak lamaran Anda tetap tersimpan dengan aman. Anda dapat masuk kembali kapan saja.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.textPrimary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Ya, Keluar'),
            ),
          ],
        );
      },
    );
    if (shouldLogout == true) {
      appState.signOut();
    }
  }

  Future<void> _confirmOpenDeleteAccount(BuildContext context) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Hapus akun permanen?'),
          content: const Text(
            'Penghapusan akun akan menghapus seluruh data profil, biometrik wajah, CV, riwayat tes, dan lamaran secara permanen dan tidak dapat dibatalkan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('Lanjutkan'),
            ),
          ],
        );
      },
    );
    if (proceed == true && context.mounted) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DeleteAccountScreen(appState: appState),
        ),
      );
    }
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
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.primaryInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          VerujiStatusPill(
            label: badge,
            isPositive: verified,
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
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
