import 'dart:convert';

import 'package:http/http.dart' as http;

enum AuthMethod {
  google(
    label: 'Google',
    channelKey: 'google_email',
  );

  const AuthMethod({
    required this.label,
    required this.channelKey,
  });

  final String label;
  final String channelKey;
}

class OtpChallenge {
  const OtpChallenge({
    required this.challengeId,
    required this.method,
    required this.target,
    required this.expiresAt,
    required this.resendAvailableAt,
    required this.maxAttempts,
    required this.remainingAttempts,
    required this.resendCount,
    required this.maxResends,
  });

  final String challengeId;
  final AuthMethod method;
  final String target;
  final DateTime expiresAt;
  final DateTime resendAvailableAt;
  final int maxAttempts;
  final int remainingAttempts;
  final int resendCount;
  final int maxResends;
}

class OtpVerifyResult {
  const OtpVerifyResult({
    required this.verified,
    required this.remainingAttempts,
    this.verificationProof,
    this.errorMessage,
    this.isExpired = false,
    this.isLockedOut = false,
  });

  final bool verified;
  final int remainingAttempts;
  final String? verificationProof;
  final String? errorMessage;
  final bool isExpired;
  final bool isLockedOut;
}

/// Layanan OTP Gmail VERUJI dengan kebijakan keamanan ketat:
/// - Berlaku tepat 5 menit (300 detik)
/// - Maksimal 5 percobaan verifikasi per kode
/// - Cooldown kirim ulang 60 detik & maksimal 3× kirim ulang per sesi
/// - Kode OTP dikirim langsung ke Gmail terdaftar melalui backend VERUJI
class VerujiOtpService {
  VerujiOtpService({
    String? baseUrl,
    http.Client? client,
  })  : _baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'VERUJI_API_BASE_URL',
                  defaultValue: 'https://backend-nine-flame-69.vercel.app',
                ))
            .trim()
            .replaceAll(RegExp(r'/$'), ''),
        _client = client ?? http.Client();

  static const Duration otpLifetime = Duration(minutes: 5);
  static const Duration resendCooldown = Duration(seconds: 60);
  static const int maxAttempts = 5;
  static const int maxResends = 3;

  final String _baseUrl;
  final http.Client _client;
  final Map<String, int> _resendCounters = <String, int>{};
  final Map<String, DateTime> _lastSentAt = <String, DateTime>{};

  bool get _isRemoteConfigured => _baseUrl.isNotEmpty;

  /// Meminta pengiriman kode OTP 6 digit baru ke Gmail dengan pembatasan resend.
  Future<({OtpChallenge? challenge, String? error})> requestOtp({
    AuthMethod method = AuthMethod.google,
    required String target,
    required bool isRegistration,
    String? purposeOverride,
  }) async {
    final normalizedTarget = target.trim().toLowerCase();
    final purpose =
        purposeOverride ?? (isRegistration ? 'register' : 'forgot_password');
    final rateKey = '${method.channelKey}:$purpose:$normalizedTarget';
    final now = DateTime.now();

    final lastSent = _lastSentAt[rateKey];
    if (lastSent != null) {
      final elapsed = now.difference(lastSent);
      if (elapsed < resendCooldown) {
        final waitSec = (resendCooldown - elapsed).inSeconds.clamp(1, 60);
        return (
          challenge: null,
          error: 'Tunggu $waitSec detik sebelum meminta kode OTP baru.',
        );
      }
    }

    final currentResends = _resendCounters[rateKey] ?? 0;
    if (currentResends >= maxResends) {
      return (
        challenge: null,
        error:
            'Batas pengiriman ulang OTP ($maxResends kali) telah tercapai. Coba lagi nanti.',
      );
    }

    if (!_isRemoteConfigured) {
      return (
        challenge: null,
        error: 'Server pengiriman OTP Gmail belum terhubung.',
      );
    }

    try {
      final res = await _client
          .post(
            Uri.parse('$_baseUrl/api/auth/otp/request'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'channel': method.channelKey,
              'target': normalizedTarget,
              'purpose': purpose,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && body['challengeId'] != null) {
        _lastSentAt[rateKey] = now;
        _resendCounters[rateKey] = currentResends + 1;
        final ttlSec = (body['expiresInSeconds'] as num?)?.toInt() ?? 300;
        final cdSec = (body['resendCooldownSeconds'] as num?)?.toInt() ?? 60;
        return (
          challenge: OtpChallenge(
            challengeId: body['challengeId'] as String,
            method: method,
            target: normalizedTarget,
            expiresAt: now.add(Duration(seconds: ttlSec)),
            resendAvailableAt: now.add(Duration(seconds: cdSec)),
            maxAttempts: maxAttempts,
            remainingAttempts: maxAttempts,
            resendCount: currentResends + 1,
            maxResends: maxResends,
          ),
          error: null,
        );
      }
      return (
        challenge: null,
        error: (body['error'] as String?) ??
            'Gagal mengirim kode verifikasi ke Gmail.',
      );
    } catch (_) {
      return (
        challenge: null,
        error:
            'Tidak dapat menghubungi server pengiriman OTP. Periksa koneksi jaringan Anda.',
      );
    }
  }

  /// Memverifikasi kode OTP 6 digit (cek kedaluwarsa 5 menit, maksimal 5 percobaan,
  /// serta kecocokan target email & purpose di server).
  Future<OtpVerifyResult> verifyOtp({
    required String challengeId,
    required String code,
    String? target,
    String? purpose,
  }) async {
    final cleaned = code.replaceAll(RegExp(r'\D'), '');
    if (cleaned.length != 6) {
      return const OtpVerifyResult(
        verified: false,
        remainingAttempts: maxAttempts,
        errorMessage: 'Masukkan 6 digit kode OTP.',
      );
    }

    if (!_isRemoteConfigured) {
      return const OtpVerifyResult(
        verified: false,
        remainingAttempts: 0,
        errorMessage: 'Server verifikasi OTP belum terhubung.',
      );
    }

    try {
      final res = await _client
          .post(
            Uri.parse('$_baseUrl/api/auth/otp/verify'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'challengeId': challengeId,
              'code': cleaned,
              if (target != null && target.trim().isNotEmpty)
                'target': target.trim().toLowerCase(),
              if (purpose != null && purpose.trim().isNotEmpty)
                'purpose': purpose.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return OtpVerifyResult(
        verified: body['verified'] == true,
        remainingAttempts: (body['remainingAttempts'] as num?)?.toInt() ?? 0,
        verificationProof: body['verificationProof'] as String?,
        errorMessage: body['error'] as String?,
        isExpired: body['expired'] == true,
        isLockedOut: body['lockedOut'] == true,
      );
    } catch (_) {
      return const OtpVerifyResult(
        verified: false,
        remainingAttempts: maxAttempts,
        errorMessage: 'Gagal menghubungi server verifikasi OTP. Coba lagi.',
      );
    }
  }
}
