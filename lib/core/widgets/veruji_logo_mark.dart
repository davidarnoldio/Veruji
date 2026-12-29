import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Logo resmi Veruji (`assets/images/veruji_logo.png`) yang dipakai seragam
/// di Splash Screen, Selamat Datang, Beranda, dan Profil.
/// Mendukung [drawProgress] (0.0..1.0) untuk animasi masuk di splash screen.
class VerujiLogoMark extends StatelessWidget {
  const VerujiLogoMark({
    super.key,
    this.size = 86,
    this.drawProgress = 1.0,
    this.dotScale = 1.0,
    this.showContainer = true,
  });

  final double size;
  final double drawProgress;
  final double dotScale;
  final bool? showContainer;

  static const String assetPath = 'assets/images/veruji_logo.png';
  static const Color squircleColor = AppColors.surfaceSubtle;

  @override
  Widget build(BuildContext context) {
    final hasContainer = showContainer ?? true;
    final progress = drawProgress.clamp(0.0, 1.0);
    final padding = hasContainer ? size * 0.14 : 0.0;
    final renderDim = (size - padding * 2).clamp(16.0, 512.0);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (renderDim * dpr).round().clamp(32, 512);

    Widget logo = Padding(
      padding: EdgeInsets.all(padding),
      child: Image.asset(
        assetPath,
        width: renderDim,
        height: renderDim,
        cacheWidth: cachePx,
        cacheHeight: cachePx,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      ),
    );

    if (progress < 1.0) {
      logo = ClipRect(
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: progress.clamp(0.01, 1.0),
          child: FadeTransition(
            opacity: AlwaysStoppedAnimation<double>(progress.clamp(0.0, 1.0)),
            child: logo,
          ),
        ),
      );
    }

    if (!hasContainer) {
      return SizedBox(width: size, height: size, child: logo);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: squircleColor,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: AppColors.border),
      ),
      child: logo,
    );
  }
}
