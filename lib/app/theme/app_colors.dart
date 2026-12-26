import 'package:flutter/material.dart';

/// Token warna resmi Veruji sesuai desain Figma (sage botanical minimalism).
abstract final class AppColors {
  /// Warna utama tombol pill, aksen aktif, dan garis jalur progres.
  static const Color primary = Color(0xFF556B4E);

  /// Warna utama teks judul dan konten dengan kontras tinggi.
  static const Color textPrimary = Color(0xFF222720);

  /// Latar permukaan utama bersih (putih).
  static const Color background = Color(0xFFFFFFFF);

  /// Permukaan kartu, input teks, dan tombol sekunder (sage sangat lembut).
  static const Color surface = Color(0xFFF3F4EE);

  /// Permukaan sekunder / blok kode.
  static const Color surfaceMuted = Color(0xFFECEEE7);

  /// Latar kapsul tab aktif pada floating bottom navigation bar.
  static const Color navActivePill = Color(0xFFDCE2D8);

  /// Hijau mint lembut untuk badge status positif & tombol aksi ringan.
  static const Color mintSoft = Color(0xFFE1F3D8);

  /// Warna tombol nonaktif.
  static const Color disabled = Color(0xFFC3C8BE);

  /// Garis pemisah tipis.
  static const Color border = Color(0xFFE4E6DF);

  /// Teks sekunder dan muted.
  static const Color textSecondary = Color(0xFF5F685D);
  static const Color textMuted = Color(0xFF8B9288);

  /// Warna status peringatan & bahaya (lembut dan tenang sesuai Figma).
  static const Color warning = Color(0xFFB37B1F);
  static const Color warningSoft = Color(0xFFFAF2DF);
  static const Color danger = Color(0xFF8E332D);
  static const Color dangerSoft = Color(0xFFFCE9E7);

  /// Permukaan bingkai kamera gelap pada Wawancara Verbal.
  static const Color cameraFrame = Color(0xFF272B26);

  // Alias kompatibilitas agar seluruh fitur memakai palet Figma secara seragam.
  static const Color navy = textPrimary;
  static const Color blue = primary;
  static const Color emerald = primary;
  static const Color amber = warning;
  static const Color blueSoft = navActivePill;
  static const Color emeraldSoft = mintSoft;
  static const Color amberSoft = warningSoft;
}
