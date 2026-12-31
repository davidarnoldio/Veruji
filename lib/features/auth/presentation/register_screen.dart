import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';
import 'package:langkah_karier/features/auth/presentation/otp_verification_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_brand_icons.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Langkah 1 Registrasi — Daftar akun VERUJI menggunakan Email (langsung OTP Gmail,
/// kompatibel 100% di iPhone/iOS, Android, & Web) atau opsi cepat akun Google.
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
  final TextEditingController _emailController = TextEditingController();

  bool _isSubmitting = false;
  bool _isGoogleSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  /// Alur utama lintas perangkat (termasuk iPhone Safari & PWA):
  /// input email -> cek duplikasi -> kirim OTP 6 digit ke Gmail -> lanjut verifikasi.
  Future<void> _handleEmailContinue() async {
    if (_isSubmitting || _isGoogleSubmitting) return;
    final email = _emailController.text.trim().toLowerCase();
    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Masukkan alamat email Gmail yang valid.');
      return;
    }

    setState(() {
      _error = null;
      _isSubmitting = true;
    });

    final alreadyRegistered =
        await widget.appState.isEmailAlreadyRegistered(email);
    if (!mounted) return;
    if (alreadyRegistered) {
      setState(() => _isSubmitting = false);
      await _showEmailAlreadyUsedDialog(email);
      return;
    }

    final otpRes = await _otpService.requestOtp(
      method: AuthMethod.google,
      target: email,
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
          prefilledEmail: email,
        ),
      ),
    );
  }

  /// Opsi cepat via Google Account Picker (Android & Desktop Web).
  Future<void> _handleGoogleContinue() async {
    if (_isSubmitting || _isGoogleSubmitting) return;
    setState(() {
      _error = null;
      _isGoogleSubmitting = true;
    });

    final googleResult = await widget.appState.authenticateWithGoogle();
    if (!mounted) return;

    if (googleResult.error != null) {
      setState(() {
        _isGoogleSubmitting = false;
        _error =
            '${googleResult.error} Anda dapat memasukkan email langsung pada kolom di atas.';
      });
      return;
    }

    final verifiedEmail = googleResult.email?.trim().toLowerCase();
    if (verifiedEmail == null || verifiedEmail.isEmpty) {
      setState(() {
        _isGoogleSubmitting = false;
        _error =
            'Pemilihan akun Google tidak tersedia pada perangkat ini. Masukkan alamat email Anda langsung di kolom atas.';
      });
      return;
    }

    final alreadyRegistered =
        await widget.appState.checkCurrentAccountAlreadyRegistered();
    if (!mounted) return;
    if (alreadyRegistered) {
      await widget.appState.signOutSilently();
      if (!mounted) return;
      setState(() => _isGoogleSubmitting = false);
      await _showEmailAlreadyUsedDialog(verifiedEmail);
      return;
    }

    final otpRes = await _otpService.requestOtp(
      method: AuthMethod.google,
      target: verifiedEmail,
      isRegistration: true,
    );

    if (!mounted) return;
    setState(() => _isGoogleSubmitting = false);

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
    final busy = _isSubmitting || _isGoogleSubmitting;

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
            'Masukkan email Anda untuk menerima kode verifikasi 6 digit.',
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
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            enabled: !busy,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _handleEmailContinue(),
            decoration: const InputDecoration(
              hintText: 'nama@gmail.com',
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(child: Divider(color: AppColors.authBorder)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'atau',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.authTextSecondary,
                        fontSize: 12.5,
                      ),
                ),
              ),
              const Expanded(child: Divider(color: AppColors.authBorder)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton(
              onPressed: busy ? null : _handleGoogleContinue,
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.authSurface,
                side: const BorderSide(color: AppColors.authBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: _isGoogleSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.authPrimaryDark,
                      ),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GoogleBrandIcon(size: 20),
                        SizedBox(width: 10),
                        Text(
                          'Lanjutkan dengan Google',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.authTextPrimary,
                          ),
                        ),
                      ],
                    ),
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
            onPressed: busy ? null : _handleEmailContinue,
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
                onPressed: busy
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
