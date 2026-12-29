import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';
import 'package:langkah_karier/features/auth/presentation/forgot_password_screen.dart';
import 'package:langkah_karier/features/auth/presentation/register_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Layar Masuk VERUJI — masukkan Email & Kata Sandi manual, dicocokkan langsung
/// dengan database akun (Firebase Auth + Cloud Firestore) untuk memuat progres pengguna.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.appState,
    this.initialEmail,
  });

  final AppState appState;
  final String? initialEmail;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _emailController;
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_isSubmitting) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Masukkan alamat email yang valid.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Masukkan kata sandi akun Anda.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final result = await widget.appState.signInWithFirebaseDetailed(
      email: email,
      password: password,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result.status == FirebaseSignInStatus.accountNotFound) {
      await _showAccountNotFoundDialog(email);
      return;
    }

    if (!result.isSuccess) {
      setState(() => _error = result.message ?? 'Gagal masuk ke akun Anda.');
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _showAccountNotFoundDialog(String email) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Akun Tidak Ditemukan'),
          content: Text(
            'Akun dengan email $email tidak ditemukan. Silakan daftarkan terlebih dahulu.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                Navigator.of(context).pushReplacement(
                  AuthPageTransition<void>(
                    builder: (_) => RegisterScreen(appState: widget.appState),
                  ),
                );
              },
              child: const Text('Daftar Sekarang'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: const AuthHeader(title: 'Masuk'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Text(
            'Masuk ke VERUJI',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: AppColors.authTextPrimary,
                  height: 1.18,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Masukkan email dan kata sandi untuk melanjutkan progres belajar Anda.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 15,
                  height: 1.45,
                ),
          ),
          const SizedBox(height: 28),
          Text(
            'Email',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: const InputDecoration(
              hintText: 'nama@gmail.com',
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Kata sandi',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _handleLogin(),
            decoration: InputDecoration(
              hintText: 'Masukkan kata sandi',
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                  color: AppColors.authTextSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () {
                      Navigator.of(context).push(
                        AuthPageTransition<void>(
                          builder: (_) => ForgotPasswordScreen(
                            appState: widget.appState,
                            initialEmail: _emailController.text.trim(),
                          ),
                        ),
                      );
                    },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.authPrimaryDark,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(48, 44),
              ),
              child: const Text(
                'Lupa kata sandi?',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            AuthInlineMessage(message: _error!, tone: AuthMessageTone.error),
          ],
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryActionButton(
            label: 'Masuk',
            showArrow: true,
            isLoading: _isSubmitting,
            onPressed: _handleLogin,
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Belum punya akun? ',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.authTextSecondary,
                      fontSize: 14,
                    ),
              ),
              TextButton(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        Navigator.of(context).pushReplacement(
                          AuthPageTransition<void>(
                            builder: (_) =>
                                RegisterScreen(appState: widget.appState),
                          ),
                        );
                      },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.authPrimaryDark,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(48, 48),
                ),
                child: const Text(
                  'Daftar',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
