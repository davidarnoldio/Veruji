import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_theme.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/forgot_password_screen.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';
import 'package:langkah_karier/features/auth/presentation/otp_verification_screen.dart';
import 'package:langkah_karier/features/auth/presentation/register_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'RegisterScreen: input Email langsung (kompatibel iOS/Android/Web) + opsi Google, navigasi ke Masuk',
    (tester) async {
      final appState = AppState();
      addTearDown(appState.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: RegisterScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daftar Akun'), findsOneWidget);
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      expect(find.text('Buat akun VERUJI'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Lanjutkan dengan Google'), findsOneWidget);
      expect(find.text('WhatsApp'), findsNothing);
      expect(find.text('Lanjutkan'), findsOneWidget);
      expect(find.text('Sudah punya akun? '), findsOneWidget);

      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle();
      expect(find.text('Masuk ke VERUJI'), findsOneWidget);
    },
  );

  testWidgets(
    'LoginScreen: input Email & Kata sandi manual + navigasi Lupa kata sandi',
    (tester) async {
      final appState = AppState();
      addTearDown(appState.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: LoginScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk ke VERUJI'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Kata sandi'), findsOneWidget);
      expect(find.text('Lupa kata sandi?'), findsOneWidget);
      expect(find.text('WhatsApp'), findsNothing);

      // Validasi email kosong
      await tester.tap(find.widgetWithText(InkWell, 'Masuk'));
      await tester.pump();
      expect(find.text('Masukkan alamat email yang valid.'), findsOneWidget);

      // Buka layar Lupa Kata Sandi
      await tester.tap(find.text('Lupa kata sandi?'));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      expect(find.text('Atur ulang kata sandi'), findsOneWidget);
      expect(find.text('Kirim Kode Verifikasi'), findsOneWidget);
    },
  );

  testWidgets(
    'OtpVerificationScreen: 6 kotak input Gmail, masking email, countdown, tanpa bocorkan OTP',
    (tester) async {
      final appState = AppState();
      addTearDown(appState.dispose);
      final now = DateTime.now();
      final challenge = OtpChallenge(
        challengeId: 'test-challenge-id',
        method: AuthMethod.google,
        target: 'kandidat@gmail.com',
        expiresAt: now.add(const Duration(minutes: 5)),
        resendAvailableAt: now.add(const Duration(seconds: 60)),
        maxAttempts: 5,
        remainingAttempts: 5,
        resendCount: 1,
        maxResends: 3,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OtpVerificationScreen(
            appState: appState,
            otpService: VerujiOtpService(),
            initialChallenge: challenge,
            isRegistration: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Langkah 2 dari 4'), findsOneWidget);
      expect(find.text('Verifikasi akun Anda'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(6));
      expect(find.textContaining('@gmail.com'), findsOneWidget);
      expect(find.textContaining('kandidat@gmail.com'), findsNothing);
      expect(find.text('Verifikasi'), findsOneWidget);
      expect(find.textContaining('Kode OTP Anda'), findsNothing);
    },
  );
}
