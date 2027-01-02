import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Layar penuh Hapus Akun dan Data:
/// memverifikasi kata sandi (re-auth Firebase), menghapus seluruh data Firestore,
/// biometrik wajah lokal, serta akun Firebase Auth permanen sehingga tidak bisa login lagi.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final TextEditingController _passwordController = TextEditingController();
  bool _confirmed = false;
  bool _isDeleting = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _deletePermanently() async {
    if (_isDeleting) return;
    final requiresPassword = widget.appState.isFirebaseSignedIn;
    final password = _passwordController.text;
    if (requiresPassword && password.length < 6) {
      setState(() {
        _error = 'Masukkan kata sandi akun Anda untuk konfirmasi penghapusan.';
      });
      return;
    }

    final finalConfirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Konfirmasi Akhir Hapus Akun'),
          content: const Text(
            'Apakah Anda benar-benar yakin ingin menghapus akun ini secara permanen? Tindakan ini tidak dapat dibatalkan dan akun tidak dapat digunakan untuk masuk kembali.',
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
              child: const Text('Ya, Hapus Permanen'),
            ),
          ],
        );
      },
    );
    if (finalConfirm != true || !mounted) return;

    setState(() {
      _isDeleting = true;
      _error = null;
    });

    final err = await widget.appState.deleteAccountPermanently(
      password: requiresPassword ? password : null,
    );

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isDeleting = false;
        _error = err;
      });
      return;
    }

    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final requiresPassword = widget.appState.isFirebaseSignedIn;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Hapus Akun')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
          children: [
            Text(
              'Hapus akun dan seluruh data?',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Tindakan ini menghapus akun autentikasi, biometrik wajah, CV, riwayat tes kompetensi, dan pelacak lamaran secara permanen. Setelah dihapus, akun ini tidak dapat digunakan untuk masuk kembali.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (requiresPassword) ...[
              const SizedBox(height: 18),
              Text(
                'Konfirmasi kata sandi akun',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  hintText: 'Masukkan kata sandi akun Anda',
                ),
              ),
            ],
            const SizedBox(height: 16),
            InkWell(
              onTap: () => setState(() => _confirmed = !_confirmed),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _confirmed,
                      activeColor: AppColors.danger,
                      onChanged: (v) => setState(() => _confirmed = v == true),
                    ),
                    const Expanded(
                      child: Text(
                        'Saya memahami bahwa akun dan seluruh data saya akan dihapus permanen dan tidak bisa login lagi.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.onDangerContainer,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: (_confirmed && !_isDeleting)
                    ? _deletePermanently
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                ).copyWith(
                  backgroundBuilder: (context, states, child) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: states.contains(WidgetState.disabled)
                          ? AppColors.disabled
                          : AppColors.danger,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: child,
                  ),
                ),
                child: Text(
                  _isDeleting
                      ? 'Menghapus akun secara permanen...'
                      : 'Hapus Akun Permanen',
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _isDeleting ? null : () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
