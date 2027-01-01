import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/complete_profile_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Langkah 2 — Layar Verifikasi OTP 6 kotak ke Gmail (Swiss Minimalism + Editorial).
class OtpVerificationScreen extends StatefulWidget {
  const OtpVerificationScreen({
    super.key,
    required this.appState,
    required this.otpService,
    required this.initialChallenge,
    required this.isRegistration,
    this.prefilledName,
    this.prefilledEmail,
  });

  final AppState appState;
  final VerujiOtpService otpService;
  final OtpChallenge initialChallenge;
  final bool isRegistration;
  final String? prefilledName;
  final String? prefilledEmail;

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  final GlobalKey<OtpInputFieldState> _otpFieldKey =
      GlobalKey<OtpInputFieldState>();

  late OtpChallenge _challenge;
  late int _remainingAttempts;
  String _currentCode = '';
  bool _isVerifying = false;
  bool _isVerified = false;
  bool _isResending = false;
  int _shakeRevision = 0;
  String? _error;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _challenge = widget.initialChallenge;
    _remainingAttempts = _challenge.remainingAttempts;
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Duration get _timeLeft {
    final diff = _challenge.expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get _resendWaitSeconds {
    final diff = _challenge.resendAvailableAt.difference(DateTime.now());
    return diff.isNegative ? 0 : diff.inSeconds;
  }

  bool get _isExpired => _timeLeft == Duration.zero;
  bool get _isLockedOut => _remainingAttempts <= 0;

  Future<void> _verify([String? overrideCode]) async {
    if (_isVerifying || _isVerified) return;
    final code = overrideCode ?? _currentCode;
    if (code.length != 6) {
      setState(() {
        _error = 'Masukkan 6 digit kode verifikasi.';
        _shakeRevision += 1;
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _error = null;
    });

    final result = await widget.otpService.verifyOtp(
      challengeId: _challenge.challengeId,
      code: code,
      target: _challenge.target,
      purpose: widget.isRegistration ? 'register' : 'forgot_password',
    );

    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      _remainingAttempts = result.remainingAttempts;
    });

    if (!result.verified) {
      setState(() {
        _error = result.errorMessage ?? 'Kode verifikasi tidak sesuai.';
        _shakeRevision += 1;
      });
      return;
    }

    if (result.verificationProof != null &&
        result.verificationProof!.isNotEmpty) {
      widget.appState.setPendingEmailVerificationProof(result.verificationProof);
    }

    setState(() => _isVerified = true);
    await Future<void>.delayed(const Duration(milliseconds: 520));
    if (!mounted) return;

    final verifiedEmail = widget.prefilledEmail ?? _challenge.target;
    if (widget.isRegistration) {
      Navigator.of(context).pushReplacement(
        AuthPageTransition<void>(
          builder: (_) => CompleteProfileScreen(
            appState: widget.appState,
            authMethod: AuthMethod.google,
            prefilledName: widget.prefilledName,
            prefilledEmail: verifiedEmail,
          ),
        ),
      );
      return;
    }

    widget.appState.signIn(
      email: verifiedEmail,
      name: widget.prefilledName,
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _resendOtp() async {
    if (_isResending || _resendWaitSeconds > 0 || _isVerified) return;
    setState(() {
      _isResending = true;
      _error = null;
    });

    final res = await widget.otpService.requestOtp(
      method: AuthMethod.google,
      target: _challenge.target,
      isRegistration: widget.isRegistration,
    );

    if (!mounted) return;
    setState(() => _isResending = false);
    if (res.error != null || res.challenge == null) {
      setState(() => _error = res.error ?? 'Gagal mengirim ulang kode.');
      return;
    }

    _otpFieldKey.currentState?.clear();
    setState(() {
      _challenge = res.challenge!;
      _remainingAttempts = _challenge.remainingAttempts;
      _currentCode = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final maskedTarget = maskAuthDestination(
      _challenge.target,
      isEmail: true,
    );
    final canResend = !_isResending &&
        !_isVerified &&
        _resendWaitSeconds == 0 &&
        _challenge.resendCount < _challenge.maxResends;

    return AuthScaffold(
      header: AuthHeader(
        title: widget.isRegistration ? 'Daftar Akun' : 'Masuk',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.isRegistration) ...[
            const AuthProgressIndicator(currentStep: 2, totalSteps: 4),
            const SizedBox(height: 28),
          ] else
            const SizedBox(height: 12),
          Text(
            'Verifikasi akun Anda',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.authTextPrimary,
                  height: 1.2,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Masukkan kode 6 digit yang kami kirim ke $maskedTarget.',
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
            enabled:
                !_isVerifying && !_isVerified && !_isExpired && !_isLockedOut,
            onChanged: (v) {
              setState(() {
                _currentCode = v;
                if (_error != null) _error = null;
              });
            },
            onCompleted: (v) => _verify(v),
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
              if (_remainingAttempts < _challenge.maxAttempts)
                Text(
                  'Sisa $_remainingAttempts/${_challenge.maxAttempts} percobaan',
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
          if (_isVerified) ...[
            const SizedBox(height: 20),
            const AuthLoadingState(
              label: 'Verifikasi berhasil',
              isSuccess: true,
            ),
          ] else if (_error != null) ...[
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
            isLoading: _isVerifying,
            onPressed: (_isVerified ||
                    _isExpired ||
                    _isLockedOut ||
                    _currentCode.length != 6)
                ? null
                : _verify,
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
                _challenge.resendCount >= _challenge.maxResends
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
}
