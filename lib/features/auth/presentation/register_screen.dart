import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/auth/presentation/face_registration_screen.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';

/// Layar Daftar Akun (`daftar_akun.png`).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _privacyAccepted = false;
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _continueToFaceRegistration() async {
    if (_isSubmitting) return;
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (name.isEmpty) {
      setState(() => _error = 'Masukkan nama lengkap Anda.');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Masukkan alamat email yang valid.');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'Kata sandi minimal 6 karakter.');
      return;
    }
    if (!_privacyAccepted) {
      setState(
        () => _error =
            'Setujui persetujuan privasi data wajah dan CV untuk melanjutkan.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final authError = await widget.appState.registerWithFirebase(
      name: name,
      email: email,
      password: password,
    );
    if (!mounted) return;
    if (authError != null) {
      setState(() {
        _isSubmitting = false;
        _error = authError;
      });
      return;
    }

    setState(() => _isSubmitting = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FaceRegistrationScreen(
          appState: widget.appState,
          pendingName: name,
          pendingEmail: email,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Daftar Akun')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Text(
              'Buat akun baru',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Setelah mengisi data dasar, Anda akan diarahkan untuk registrasi wajah (1 wajah untuk 1 akun).',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(hintText: 'Nama lengkap'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'Alamat email'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Kata sandi (min. 6 karakter)',
              ),
            ),
            const SizedBox(height: 14),
            InkWell(
              onTap: () => setState(() => _privacyAccepted = !_privacyAccepted),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: _privacyAccepted,
                      activeColor: AppColors.primary,
                      onChanged: (v) =>
                          setState(() => _privacyAccepted = v == true),
                    ),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'Saya menyetujui pengolahan data wajah, suara, dan CV secara terenkripsi. Saya dapat menghapus akun beserta datanya kapan saja.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _isSubmitting ? null : _continueToFaceRegistration,
                child: Text(
                  _isSubmitting
                      ? 'Mendaftarkan akun...'
                      : 'Lanjut Registrasi Wajah',
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Sudah punya akun? ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => LoginScreen(appState: widget.appState),
                      ),
                    );
                  },
                  child: const Text('Masuk'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
