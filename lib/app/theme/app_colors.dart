import 'package:flutter/material.dart';

/// Token warna resmi Veruji sesuai desain Stitch (`Remix of VERUJI Tahap 3`).
abstract final class AppColors {
  /// Warna merek utama (lime editorial `#A9BF52`).
  static const Color primary = Color(0xFFA9BF52);

  /// Variasi tekan/hover tombol utama (`#9AB044`).
  static const Color primaryHover = Color(0xFF9AB044);

  /// Ujung gradien lime-horizon (`#EAF5A1`) untuk tombol utama & progres.
  static const Color primaryGradientEnd = Color(0xFFEAF5A1);

  /// Tinta zaitun gelap (`#4B5C12`) untuk teks & ikon aksen di atas permukaan terang.
  static const Color primaryInk = Color(0xFF4B5C12);

  /// Teks di atas tombol primer / gradien lime (`#20251E`).
  static const Color onPrimary = Color(0xFF20251E);

  /// Variasi hijau zaitun gelap.
  static const Color primaryDark = Color(0xFF24351E);

  /// Hijau lembut (`#DCE8B5`) untuk pill navigasi aktif & lencana status positif.
  static const Color softGreen = Color(0xFFDCE8B5);

  /// Aksen sage lembut.
  static const Color sageMuted = Color(0xFF87977D);

  /// Kanvas hangat utama (`#FAFAF7`).
  static const Color background = Color(0xFFFAFAF7);

  /// Permukaan kartu bersih (`#FFFFFF`).
  static const Color surface = Color(0xFFFFFFFF);

  /// Permukaan lembut sekunder / blok kode / chip (`#F2F2EC`).
  static const Color surfaceSubtle = Color(0xFFF2F2EC);
  static const Color surfaceMuted = Color(0xFFF2F2EC);

  /// Latar kapsul tab aktif pada floating bottom navigation bar (`#DCE8B5`).
  static const Color navActivePill = Color(0xFFDCE8B5);

  /// Hijau lembut untuk badge status positif & tombol aksi ringan.
  static const Color mintSoft = Color(0xFFDCE8B5);

  /// Warna utama teks judul dan konten (`#20251E`).
  static const Color textPrimary = Color(0xFF20251E);

  /// Teks sekunder (`#73786E`) dan muted (`#73786E`).
  static const Color textSecondary = Color(0xFF73786E);
  static const Color textMuted = Color(0xFF73786E);

  /// Garis pemisah tipis (`#E8EAE1`).
  static const Color border = Color(0xFFE8EAE1);

  /// Warna tombol nonaktif.
  static const Color disabled = Color(0xFFC9CCC3);

  /// Warna status peringatan (`#7A5900` / `#FEF3C7`).
  static const Color warning = Color(0xFF7A5900);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color onWarningContainer = Color(0xFF451A03);

  /// Warna status bahaya/galat (`#BA1A1A` / `#FFEDEA`).
  static const Color danger = Color(0xFFBA1A1A);
  static const Color dangerSoft = Color(0xFFFFEDEA);
  static const Color onDangerContainer = Color(0xFF410002);

  /// Permukaan bingkai kamera gelap pada Wawancara Verbal & Registrasi Wajah.
  static const Color cameraFrame = Color(0xFF20251E);

  /// Gradien lime-horizon khas VERUJI Stitch.
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [primary, primaryGradientEnd],
  );

  // Token khusus sistem desain autentikasi VERUJI (Swiss Minimalism + Editorial).
  static const Color authPrimary = Color(0xFFA8BF4F);
  static const Color authPrimaryLight = Color(0xFFE7F2A0);
  static const Color authPrimaryDark = Color(0xFF52651E);
  static const Color authSelectedSurface = Color(0xFFF2F6E4);
  static const Color authBackground = Color(0xFFF8F9F6);
  static const Color authSurface = Color(0xFFFFFFFF);
  static const Color authTextPrimary = Color(0xFF191C18);
  static const Color authTextSecondary = Color(0xFF777C73);
  static const Color authBorder = Color(0xFFE3E6DE);
  static const Color authError = Color(0xFFDC4444);
  static const Color authErrorSurface = Color(0xFFFEF2F2);
  static const Color authSuccess = Color(0xFF388E3C);
  static const Color authSuccessSurface = Color(0xFFEDF7EE);

  static const LinearGradient authPrimaryGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [authPrimary, authPrimaryLight],
  );

  // Alias kompatibilitas lintas fitur.
  static const Color navy = textPrimary;
  static const Color blue = primaryInk;
  static const Color emerald = primaryInk;
  static const Color amber = warning;
  static const Color blueSoft = softGreen;
  static const Color emeraldSoft = softGreen;
  static const Color amberSoft = warningSoft;
}
