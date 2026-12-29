import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';

enum _ForgotPasswordStep {
  enterEmail,
  verifyOtp,
  resetSent,
}

/// Layar Lupa Kata Sandi dengan Verifikasi OTP Gmail:
/// 1. Masukkan Gmail terdaftar -> kirim kode OTP 6 digit ke Gmail.
/// 2. Verifikasi 6 kotak OTP (berlaku 5 menit, maks 5 percobaan).
/// 3. Setelah OTP valid, kirim tautan pengaturan ulang kata sandi resmi ke Gmail.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.appState,
    this.initialEmail,
    this.otpService,
  });

  final AppState appState;
  final String? initialEmail;
  final VerujiOtpService? otpService;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final VerujiOtpService _otpService;
  late final TextEditingController _emailController;
  final GlobalKey<OtpInputFieldState> _otpFieldKey =
      GlobalKey<OtpInputFieldState>();

  _ForgotPasswordStep _step = _ForgotPasswordStep.enterEmail;
  OtpChallenge? _challenge;
  int _remainingAttempts = VerujiOtpService.maxAttempts;
  String _currentCode = '';
  int _shakeRevision = 0;
  bool _isBusy = false;
  bool _isResending = false;
  String? _error;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _otpService = widget.otpService ?? VerujiOtpService();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _emailController.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Duration get _timeLeft {
    final c = _challenge;
    if (c == null) return Duration.zero;
    final diff = c.expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get _resendWaitSeconds {
    final c = _challenge;
    if (c == null) return 0;
    final diff = c.resendAvailableAt.difference(DateTime.now());
    return diff.isNegative ? 0 : diff.inSeconds;
  }

  bool get _isExpired => _challenge != null && _timeLeft == Duration.zero;
  bool get _isLockedOut => _remainingAttempts <= 0;

  Future<void> _requestOtp() async {
    if (_isBusy) return;
    final email = _emailController.text.trim().toLowerCase();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Masukkan alamat email Gmail yang valid.');
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final res = await _otpService.requestOtp(
      method: AuthMethod.google,
      target: email,
      isRegistration: false,
      purposeOverride: 'forgot_password',
    );

    if (!mounted) return;
    setState(() => _isBusy = false);

    if (res.error != null || res.challenge == null) {
      setState(
        () => _error =
            res.error ?? 'Gagal mengirim kode verifikasi ke Gmail Anda.',
      );
      return;
    }

    _startCountdown();
    setState(() {
      _challenge = res.challenge;
      _remainingAttempts = res.challenge!.remainingAttempts;
      _currentCode = '';
      _step = _ForgotPasswordStep.verifyOtp;
    });
  }

  Future<void> _verifyOtp([String? overrideCode]) async {
    final challenge = _challenge;
    if (_isBusy || challenge == null) return;
    final code = overrideCode ?? _currentCode;
    if (code.length != 6) {
      setState(() {
        _error = 'Masukkan 6 digit kode verifikasi.';
        _shakeRevision += 1;
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final verifyRes = await _otpService.verifyOtp(
      challengeId: challenge.challengeId,
      code: code,
    );

    if (!mounted) return;
    setState(() => _remainingAttempts = verifyRes.remainingAttempts);

    if (!verifyRes.verified) {
      setState(() {
        _isBusy = false;
        _error = verifyRes.errorMessage ?? 'Kode verifikasi tidak sesuai.';
        _shakeRevision += 1;
      });
      return;
    }

    // OTP Gmail terverifikasi -> kirim tautan atur ulang kata sandi resmi Firebase Auth.
    final resetError =
        await widget.appState.sendPasswordResetFirebase(challenge.target);
    if (!mounted) return;
    setState(() => _isBusy = false);

    if (resetError != null) {
      setState(() => _error = resetError);
      return;
    }

    _tickTimer?.cancel();
    setState(() => _step = _ForgotPasswordStep.resetSent);
  }

  Future<void> _resendOtp() async {
    final challenge = _challenge;
    if (_isResending || _resendWaitSeconds > 0 || challenge == null) return;
    setState(() {
      _isResending = true;
      _error = null;
    });

    final res = await _otpService.requestOtp(
      method: AuthMethod.google,
      target: challenge.target,
      isRegistration: false,
      purposeOverride: 'forgot_password',
    );

    if (!mounted) return;
    setState(() => _isResending = false);
    if (res.error != null || res.challenge == null) {
      setState(() => _error = res.error ?? 'Gagal mengirim ulang kode.');
      return;
    }

    _otpFieldKey.currentState?.clear();
    setState(() {
      _challenge = res.challenge;
      _remainingAttempts = res.challenge!.remainingAttempts;
      _currentCode = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = _challenge?.target ?? _emailController.text.trim();
    final maskedEmail = maskAuthDestination(email, isEmail: true);

    if (_step == _ForgotPasswordStep.resetSent) {
      return AuthScaffold(
        header: const AuthHeader(title: 'Lupa Kata Sandi'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: AppColors.authSelectedSurface,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.mark_email_read_outlined,
                color: AppColors.authPrimaryDark,
                size: 28,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Periksa Gmail Anda',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppColors.authTextPrimary,
                    height: 1.2,
                  ),
            ),
            const SizedBox(height: 10),
            Text(
              'Verifikasi OTP berhasil. Kami telah mengirim tautan untuk menetapkan kata sandi baru ke $maskedEmail. Setelah mengganti kata sandi, silakan masuk kembali.',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: AppColors.authTextSecondary,
                    fontSize: 15,
                    height: 1.5,
                  ),
            ),
          ],
        ),
        footer: PrimaryActionButton(
          label: 'Kembali ke Masuk',
          onPressed: () => Navigator.of(context).pop(),
        ),
      );
    }

    if (_step == _ForgotPasswordStep.verifyOtp && _challenge != null) {
      final challenge = _challenge!;
      final canResend = !_isResending &&
          _resendWaitSeconds == 0 &&
          challenge.resendCount < challenge.maxResends;

      return AuthScaffold(
        header: AuthHeader(
          title: 'Verifikasi OTP',
          onBack: () {
            _tickTimer?.cancel();
            setState(() {
              _step = _ForgotPasswordStep.enterEmail;
              _error = null;
            });
          },
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Text(
              'Verifikasi email Anda',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppColors.authTextPrimary,
                    height: 1.2,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Masukkan kode 6 digit yang kami kirim ke $maskedEmail untuk mengatur ulang kata sandi.',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: AppColors.authTextSecondary,
                    fontSize: 15,
                    height: 1.45,
                  ),
            ),
            const SizedBox(height: 28),
            OtpInputField(
              key: _otpFieldKey,
              hasError: _error != null,
              shakeRevision: _shakeRevision,
              enabled: !_isBusy && !_isExpired && !_isLockedOut,
              onChanged: (v) {
                setState(() {
                  _currentCode = v;
                  if (_error != null) _error = null;
                });
              },
              onCompleted: (v) => _verifyOtp(v),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: _isExpired
                      ? AppColors.authError
                      : AppColors.authTextSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  _isExpired
                      ? 'Kode kedaluwarsa'
                      : 'Berlaku ${formatStopwatch(_timeLeft)}',
                  style: AppTypography.timer(
                    fontSize: 13,
                    color: _isExpired
                        ? AppColors.authError
                        : AppColors.authTextSecondary,
                  ),
                ),
                const Spacer(),
                if (_remainingAttempts < challenge.maxAttempts)
                  Text(
                    'Sisa $_remainingAttempts/${challenge.maxAttempts} percobaan',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: _isLockedOut
                              ? AppColors.authError
                              : AppColors.authTextSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
              ],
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
              label: 'Verifikasi',
              isLoading: _isBusy,
              onPressed: (_isExpired ||
                      _isLockedOut ||
                      _currentCode.length != 6)
                  ? null
                  : _verifyOtp,
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: canResend ? _resendOtp : null,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.authPrimaryDark,
                  disabledForegroundColor: AppColors.authTextSecondary,
                ),
                child: Text(
                  challenge.resendCount >= challenge.maxResends
                      ? 'Batas kirim ulang tercapai'
                      : _resendWaitSeconds > 0
                          ? 'Kirim ulang kode ($_resendWaitSeconds dtk)'
                          : 'Kirim ulang kode',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return AuthScaffold(
      header: const AuthHeader(title: 'Lupa Kata Sandi'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Text(
            'Atur ulang kata sandi',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.authTextPrimary,
                  height: 1.2,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Masukkan alamat Gmail akun Anda. Kami akan mengirimkan kode OTP 6 digit untuk verifikasi.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 15,
                  height: 1.45,
                ),
          ),
          const SizedBox(height: 28),
          Text(
            'Email terdaftar',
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
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _requestOtp(),
            decoration: const InputDecoration(hintText: 'nama@gmail.com'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            AuthInlineMessage(message: _error!, tone: AuthMessageTone.error),
          ],
        ],
      ),
      footer: PrimaryActionButton(
        label: 'Kirim Kode Verifikasi',
        showArrow: true,
        isLoading: _isBusy,
        onPressed: _requestOtp,
      ),
    );
  }
}
