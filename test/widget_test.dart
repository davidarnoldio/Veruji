import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/app.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Alur pengguna baru dari nol: Splash -> Zero-state Beranda -> Pilih bidang -> Peta Level -> Konfirmasi 2x -> Layar Tes',
    (tester) async {
      await tester.pumpWidget(const LangkahKarierApp());

      // Splash / entrance animation tampil pertama kali
      expect(find.text('VERUJI'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      // Kondisi awal nol (tanpa bidang & tanpa data dummy)
      expect(find.text('Progres perjalanan: 0%'), findsOneWidget);
      expect(find.text('Pilih Bidang Sendiri'), findsOneWidget);

      // Pengguna memilih bidang pertama kali
      await tester.tap(find.text('Pilih Bidang Sendiri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Frontend Development'));
      await tester.pumpAndSettle();

      expect(find.text('Frontend Development'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      // Pindah ke tab Progres (Peta 10 Level)
      await tester.tap(find.text('Progres'));
      await tester.pumpAndSettle();

      expect(find.text('Peta 10 Level'), findsOneWidget);
      expect(find.text('Level 1 · 3 soal'), findsOneWidget);

      await tester.tap(find.text('Level 1 · 3 soal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mulai Level 1'));
      await tester.pumpAndSettle();

      // Konfirmasi pertama & kedua
      expect(find.text('Bidang akan terkunci'), findsOneWidget);
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();

      expect(find.text('Konfirmasi terakhir'), findsOneWidget);
      await tester.tap(find.text('Kunci bidang & mulai'));
      await tester.pumpAndSettle();

      // Cek perangkat sebelum tes
      expect(find.text('Cek perangkat · Level 1'), findsOneWidget);
      await tester.tap(find.text('Tetap di dalam aplikasi selama tes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mulai sekarang'));
      await tester.pumpAndSettle();

      // Masuk ke Layar Tes
      expect(find.text('Level 1 · Soal 1/3'), findsOneWidget);
      expect(find.text('Kamera aktif'), findsOneWidget);
      expect(find.text('Mikrofon aktif'), findsOneWidget);
    },
  );
}
