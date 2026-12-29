import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/app.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Alur lengkap Veruji: Splash -> Selamat Datang -> Masuk -> Beranda 0% -> Pilih bidang -> Peta Level -> Konfirmasi 2x -> Persiapan -> Layar Tes',
    (tester) async {
      await tester.pumpWidget(const LangkahKarierApp());

      // 1. Splash screen (tepat 4 detik)
      expect(find.text('VERUJI'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();

      // 2. Layar Selamat Datang (sesuai Figma 8:605 & 8:622)
      expect(find.text('Mulai Perjalanan Baru'), findsOneWidget);
      expect(find.text('Sudah Punya Akun? Masuk'), findsOneWidget);
      expect(find.text('Pemetaan Arah & CV'), findsOneWidget);

      await tester.tap(find.text('Sudah Punya Akun? Masuk'));
      await tester.pumpAndSettle();

      // 3. Layar Masuk
      await tester.enterText(
        find.byType(TextField).at(0),
        'pengguna@veruji.id',
      );
      await tester.enterText(
        find.byType(TextField).at(1),
        'rahasia123',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
      await tester.pumpAndSettle();

      // 4. Beranda kondisi nol (0%)
      expect(find.text('Progres perjalanan'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      await tester.tap(find.text('Pilih Bidang Sendiri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Frontend Development'));
      await tester.pumpAndSettle();

      expect(find.text('Frontend Development'), findsOneWidget);

      // 5. Peta 10 Level -> Level 1 -> Konfirmasi Bidang (2x) -> Persiapan -> Layar Tes
      await tester.tap(find.text('Progres'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Level 1 · 3 soal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mulai Level 1'));
      await tester.pumpAndSettle();

      // Layar Konfirmasi Bidang (2 langkah)
      expect(find.text('Kunci bidang belajar?'), findsOneWidget);
      await tester.tap(find.text('Kunci Bidang'));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi terakhir kunci bidang?'), findsOneWidget);
      await tester.tap(find.text('Ya, Kunci Bidang'));
      await tester.pumpAndSettle();

      // Layar Persiapan Sebelum Tes (tes_kompetensi_wawancara)
      expect(
        find.text('Pemeriksaan kamera, mikrofon, dan pencahayaan'),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();

      // Masuk ke Layar Tes
      expect(find.text('Level 1 · Soal 1/3'), findsOneWidget);
      expect(find.text('Kamera aktif · Mikrofon aktif'), findsOneWidget);
    },
  );
}
