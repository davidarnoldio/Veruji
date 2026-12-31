import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';
import 'package:langkah_karier/features/auth/presentation/welcome_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/track_confirmation_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Alur UI VERUJI: WelcomeScreen -> LoginScreen (PrimaryActionButton)',
    (tester) async {
      final appState = AppState();

      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeScreen(
            appState: appState,
            skipEntranceAnimation: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sudah Punya Akun? Masuk'), findsOneWidget);
      await tester.tap(find.text('Sudah Punya Akun? Masuk'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(PrimaryActionButton), findsOneWidget);
      expect(find.text('Masuk'), findsWidgets);
    },
  );

  testWidgets(
    'TrackConfirmationScreen: konfirmasi 2x + pop-up Bidang Berhasil Dikunci',
    (tester) async {
      bool? confirmedResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    confirmedResult = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => const TrackConfirmationScreen(
                          trackName: 'Frontend Development',
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka Konfirmasi'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka Konfirmasi'));
      await tester.pumpAndSettle();

      expect(find.text('Kunci bidang belajar?'), findsOneWidget);
      await tester.tap(find.text('Kunci Bidang'));
      await tester.pumpAndSettle();

      expect(find.text('Konfirmasi terakhir kunci bidang?'), findsOneWidget);
      await tester.tap(find.text('Ya, Kunci Bidang'));
      await tester.pumpAndSettle();

      expect(find.text('Bidang Berhasil Dikunci'), findsOneWidget);
      expect(find.textContaining('Frontend Development'), findsWidgets);
      await tester.tap(find.text('Mengerti & Lanjutkan'));
      await tester.pumpAndSettle();

      expect(confirmedResult, isTrue);
    },
  );
}
