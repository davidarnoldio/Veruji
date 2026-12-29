import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';
import 'package:langkah_karier/features/auth/presentation/otp_verification_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_brand_icons.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Langkah 1 Registrasi — Daftar akun VERUJI menggunakan akun Google + OTP Gmail.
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
  final VerujiOtpService _otpService = VerujiOtpService();

  bool _isSubmitting = false;
  String? _error;

  Future<void> _handleContinue() async {
    if (_isSubmitting) return;
    setState(() {
      _error = null;
      _isSubmitting = true;
    });

    final googleResult = await widget.appState.authenticateWithGoogle();
    if (!mounted) return;

    if (googleResult.error != null) {
      setState(() {
        _isSubmitting = false;
        _error = googleResult.error;
      });
      return;
    }

    final verifiedEmail = googleResult.email?.trim();
    if (verifiedEmail == null || verifiedEmail.isEmpty) {
      setState(() {
        _isSubmitting = false;
        _error =
            'Pemilihan akun Google belum tersedia pada perangkat ini. Pastikan akun Google aktif.';
      });
      return;
    }

    // Cek apakah email Google ini sudah pernah terdaftar di VERUJI.
    final alreadyRegistered =
        await widget.appState.checkCurrentAccountAlreadyRegistered();
    if (!mounted) return;
    if (alreadyRegistered) {
      await widget.appState.signOutSilently();
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showEmailAlreadyUsedDialog(verifiedEmail);
      return;
    }

    final otpRes = await _otpService.requestOtp(
      method: AuthMethod.google,
      target: verifiedEmail,
      isRegistration: true,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (otpRes.error != null || otpRes.challenge == null) {
      setState(
        () => _error =
            otpRes.error ?? 'Gagal mengirim kode verifikasi ke email Anda.',
      );
      return;
    }

    Navigator.of(context).push(
      AuthPageTransition<void>(
        builder: (_) => OtpVerificationScreen(
          appState: widget.appState,
          otpService: _otpService,
          initialChallenge: otpRes.challenge!,
          isRegistration: true,
          prefilledName: googleResult.displayName,
          prefilledEmail: verifiedEmail,
        ),
      ),
    );
  }

  Future<void> _showEmailAlreadyUsedDialog(String email) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Email Sudah Digunakan'),
          content: Text(
            'Email $email sudah digunakan pada akun VERUJI. Silakan login menggunakan email dan kata sandi Anda.',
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
                    builder: (_) => LoginScreen(
                      appState: widget.appState,
                      initialEmail: email,
                    ),
                  ),
                );
              },
              child: const Text('Silakan Login'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: const AuthHeader(title: 'Daftar Akun'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AuthProgressIndicator(currentStep: 1, totalSteps: 4),
          const SizedBox(height: 28),
          Text(
            'Buat akun VERUJI',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: AppColors.authTextPrimary,
                  height: 1.18,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Verifikasi akun Google Anda untuk memulai pendaftaran.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 15,
                  height: 1.45,
                ),
          ),
          const SizedBox(height: 28),
          AuthMethodCard(
            icon: const GoogleBrandIcon(size: 22),
            title: 'Google',
            description: 'Verifikasi melalui akun Google & OTP Gmail',
            selected: true,
            onTap: _handleContinue,
          ),
          const SizedBox(height: 14),
          Text(
            'Kami akan mengirimkan kode verifikasi 6 digit ke Gmail Anda.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 13,
                ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            AuthInlineMessage(message: _error!, tone: AuthMessageTone.error),
          ],
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryActionButton(
            label: 'Lanjutkan',
            showArrow: true,
            isLoading: _isSubmitting,
            onPressed: _handleContinue,
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Sudah punya akun? ',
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
                                LoginScreen(appState: widget.appState),
                          ),
                        );
                      },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.authPrimaryDark,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(48, 48),
                ),
                child: const Text(
                  'Masuk',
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
