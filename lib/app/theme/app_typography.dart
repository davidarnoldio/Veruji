import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Skala tipografi resmi Veruji sesuai desain Stitch (`Remix of VERUJI Tahap 3`):
/// - Display, judul besar, wordmark, dan angka: Bricolage Grotesque
/// - Teks isi, judul kartu, label, dan tombol: Onest
/// - Kode dan pencatat waktu: JetBrains Mono
abstract final class AppTypography {
  static TextTheme buildTextTheme() {
    return TextTheme(
      displayLarge: GoogleFonts.bricolageGrotesque(
        fontSize: 36,
        fontWeight: FontWeight.w600,
        height: 42 / 36,
        letterSpacing: -0.5,
        color: AppColors.textPrimary,
      ),
      displaySmall: GoogleFonts.bricolageGrotesque(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        height: 34 / 28,
        letterSpacing: -0.4,
        color: AppColors.textPrimary,
      ),
      headlineLarge: GoogleFonts.bricolageGrotesque(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        height: 34 / 28,
        letterSpacing: -0.4,
        color: AppColors.textPrimary,
      ),
      headlineMedium: GoogleFonts.bricolageGrotesque(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        height: 30 / 24,
        letterSpacing: -0.25,
        color: AppColors.textPrimary,
      ),
      headlineSmall: GoogleFonts.bricolageGrotesque(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 24 / 17,
        letterSpacing: 0,
        color: AppColors.textPrimary,
      ),
      titleLarge: GoogleFonts.bricolageGrotesque(
        fontSize: 20,
        fontWeight: FontWeight.w500,
        height: 26 / 20,
        letterSpacing: -0.15,
        color: AppColors.textPrimary,
      ),
      titleMedium: GoogleFonts.onest(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 22 / 15,
        color: AppColors.textPrimary,
      ),
      titleSmall: GoogleFonts.onest(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 20 / 14,
        color: AppColors.textPrimary,
      ),
      bodyLarge: GoogleFonts.onest(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 23 / 15,
        color: AppColors.textPrimary,
      ),
      bodyMedium: GoogleFonts.onest(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 21 / 14,
        color: AppColors.textSecondary,
      ),
      bodySmall: GoogleFonts.onest(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 18 / 12,
        color: AppColors.textSecondary,
      ),
      labelLarge: GoogleFonts.onest(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 20 / 14,
        color: AppColors.textPrimary,
      ),
      labelMedium: GoogleFonts.onest(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 16 / 12,
        letterSpacing: 0.1,
        color: AppColors.textSecondary,
      ),
      labelSmall: GoogleFonts.onest(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 14 / 12,
        letterSpacing: 0.2,
        color: AppColors.textSecondary,
      ),
    );
  }

  /// Wordmark merek VERUJI (`Bricolage Grotesque` SemiBold).
  static TextStyle brandWordmark({double fontSize = 18}) {
    return GoogleFonts.bricolageGrotesque(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.25,
      letterSpacing: -0.35,
      color: AppColors.textPrimary,
    );
  }

  /// Nomor urut pilar perjalanan (`01`, `02`, `03`) dengan tinta zaitun Stitch.
  static TextStyle pillarNumber() {
    return GoogleFonts.bricolageGrotesque(
      fontSize: 20,
      fontWeight: FontWeight.w500,
      height: 26 / 20,
      letterSpacing: -0.15,
      color: AppColors.primaryInk,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Gaya teks kode untuk soal lengkapi sintaks.
  static TextStyle code({
    double fontSize = 13.5,
    Color color = AppColors.textPrimary,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      height: 1.6,
      fontWeight: fontWeight,
      color: color,
    );
  }

  /// Gaya angka pencatat waktu dengan lebar angka seragam (tabular figures).
  static TextStyle timer({
    double fontSize = 14,
    Color color = AppColors.textPrimary,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
