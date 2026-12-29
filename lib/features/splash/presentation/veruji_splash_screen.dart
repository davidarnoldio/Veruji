import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';

/// Entrance animation VERUJI (5 fase 120 FPS, total 6.8 detik — zero-flicker overlay):
/// Dirender langsung sebagai overlay di atas `WelcomeScreen` asli dan mengukur
/// koordinat `RenderBox` aktual logo & tombol CTA agar morph mendarat 100% presisi
/// tanpa kedip dan tanpa pergeseran tata letak saat selesai.
class VerujiSplashScreen extends StatefulWidget {
  const VerujiSplashScreen({
    super.key,
    required this.reduceMotion,
    required this.onFinished,
    this.morphIntoWelcome = true,
    this.welcomeLogoKey,
    this.welcomeCtaKey,
    this.welcomeRevealProgress,
  });

  final bool reduceMotion;
  final VoidCallback onFinished;
  final bool morphIntoWelcome;
  final GlobalKey? welcomeLogoKey;
  final GlobalKey? welcomeCtaKey;
  final ValueNotifier<double>? welcomeRevealProgress;

  @override
  State<VerujiSplashScreen> createState() => _VerujiSplashScreenState();
}

class _VerujiSplashScreenState extends State<VerujiSplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color _curtainLime = Color(0xFFDFECAE);
  static const Color _barTrackColor = Color(0xFFC5D590);

  late final AnimationController _controller;
  bool _precached = false;
  Rect? _measuredLogoRect;
  Rect? _measuredCtaRect;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.reduceMotion
          ? const Duration(milliseconds: 600)
          : Duration(milliseconds: widget.morphIntoWelcome ? 6600 : 4900),
    )..addListener(_syncWelcomeReveal);

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        widget.welcomeRevealProgress?.value = 1.0;
        widget.onFinished();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureWelcomeTargets();
    });

    _controller.forward();
  }

  void _syncWelcomeReveal() {
    final notifier = widget.welcomeRevealProgress;
    if (notifier == null || !widget.morphIntoWelcome) return;
    if (widget.reduceMotion) {
      notifier.value = 1.0;
      return;
    }
    final ms = _controller.value * 6600.0;
    // Sinkronkan fade stagger judul + daftar 01/02/03 + tombol sekunder (4950..6450ms).
    final progress = ((ms - 4950.0) / 1500.0).clamp(0.0, 1.0);
    if ((notifier.value - progress).abs() > 0.002 ||
        progress == 0.0 ||
        progress == 1.0) {
      notifier.value = progress;
    }
  }

  void _measureWelcomeTargets() {
    if (!mounted || !widget.morphIntoWelcome) return;
    final logoRect = _rectOfKey(widget.welcomeLogoKey);
    final ctaRect = _rectOfKey(widget.welcomeCtaKey);
    if (logoRect != null || ctaRect != null) {
      setState(() {
        _measuredLogoRect = logoRect ?? _measuredLogoRect;
        _measuredCtaRect = ctaRect ?? _measuredCtaRect;
      });
    }
  }

  Rect? _rectOfKey(GlobalKey? key) {
    final ctx = key?.currentContext;
    if (ctx == null) return null;
    final renderBox = ctx.findRenderObject();
    if (renderBox is! RenderBox || !renderBox.hasSize) return null;
    final topLeft = renderBox.localToGlobal(Offset.zero);
    return topLeft & renderBox.size;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      precacheImage(const AssetImage(VerujiLogoMark.assetPath), context);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncWelcomeReveal);
    _controller.dispose();
    super.dispose();
  }

  double _interval(
    double t,
    double start,
    double end, [
    Curve curve = Curves.linear,
  ]) {
    if (t <= start) return 0.0;
    if (t >= end) return 1.0;
    return curve.transform(((t - start) / (end - start)).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion) {
      return Material(
        color: AppColors.background,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VerujiLogoMark(size: 88, showContainer: false),
              const SizedBox(height: 14),
              Text('VERUJI', style: AppTypography.brandWordmark(fontSize: 28)),
              const SizedBox(height: 4),
              Text(
                "Built for What's Next",
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.2,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final media = MediaQuery.of(context);
    final size = media.size;
    final safeTop = media.padding.top;
    final safeBottom = media.padding.bottom;
    final totalMs = widget.morphIntoWelcome ? 6600.0 : 4900.0;

    // Gunakan koordinat aktual RenderBox dari WelcomeScreen asli (zero pixel shift!).
    final fallbackCtaRect = Rect.fromLTWH(
      24.0,
      size.height - (safeBottom + 28.0 + 48.0 + 10.0) - 52.0,
      size.width - 48.0,
      52.0,
    );
    final ctaRect = _measuredCtaRect ?? fallbackCtaRect;
    final fullRect = Rect.fromLTWH(0, 0, size.width, size.height);

    const logoSizeCenter = 144.0;
    const logoSizeMid = 98.0;
    final logoSizeHeader = _measuredLogoRect?.width ?? 40.0;

    final logoCenterPos = Offset(
      (size.width - logoSizeCenter) / 2,
      (size.height - logoSizeCenter) / 2,
    );
    final logoMidPos = Offset(28.0, safeTop + size.height * 0.21);
    final logoHeaderPos =
        _measuredLogoRect?.topLeft ?? Offset(24.0, safeTop + 20.0);

    return Material(
      type: MaterialType.transparency,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final ms = _controller.value * totalMs;

            // Pastikan pengukuran RenderBox tersedia sebelum fase morph dimulai.
            if (widget.morphIntoWelcome &&
                (_measuredCtaRect == null || _measuredLogoRect == null) &&
                ms >= 1000) {
              _measuredLogoRect ??= _rectOfKey(widget.welcomeLogoKey);
              _measuredCtaRect ??= _rectOfKey(widget.welcomeCtaKey);
            }

            // 1. Logo stroke/ribbon draw animation (180..1380ms)
            final logoDrawT =
                _interval(ms, 180, 1380, EditorialMotion.enterCurve);
            final logoPopT = _interval(ms, 180, 1180, Curves.easeOutBack);
            final logoScaleIn = lerpDouble(0.76, 1.0, logoPopT)!;
            final logoTiltRad = lerpDouble(
              -0.08,
              0.0,
              _interval(ms, 180, 1280, Curves.easeOutCubic),
            )!;
            final logoFadeIn = _interval(ms, 180, 420, Curves.easeOut);

            // 2. Diagonal curtain sweep (1750..2500ms)
            final sweepT =
                _interval(ms, 1750, 2500, EditorialMotion.enterCurve);

            // 3. Kinetic words & 3 progress bars (2500..4750ms)
            final wordsContainerIn = _interval(ms, 2480, 2760, Curves.easeOut);
            final wordsFadeOut =
                1.0 - _interval(ms, 4680, 4920, Curves.easeIn);
            final wordsOpacity =
                (wordsContainerIn * wordsFadeOut).clamp(0.0, 1.0);

            final bar1 = _interval(ms, 2500, 3250, Curves.easeOutCubic);
            final bar2 = _interval(ms, 3250, 4000, Curves.easeOutCubic);
            final bar3 = _interval(ms, 4000, 4750, Curves.easeOutCubic);

            final String activeWord;
            final double wordLocalT;
            if (ms < 3250) {
              activeWord = 'Kenali.';
              wordLocalT =
                  _interval(ms, 2500, 2820, EditorialMotion.enterCurve);
            } else if (ms < 4000) {
              activeWord = 'Asah.';
              wordLocalT =
                  _interval(ms, 3250, 3570, EditorialMotion.enterCurve);
            } else {
              activeWord = 'Melangkah.';
              wordLocalT =
                  _interval(ms, 4000, 4320, EditorialMotion.enterCurve);
            }

            // 4. Container morph (4850..5950ms) — tirai menyusut tepat ke tombol CTA asli
            final morphT = widget.morphIntoWelcome
                ? _interval(ms, 4850, 5950, EditorialMotion.enterCurve)
                : 0.0;

            // Backdrop kanvas hangat di bawah tirai memudar mulus mengungkap WelcomeScreen asli
            final backdropOpacity = widget.morphIntoWelcome
                ? (1.0 - _interval(ms, 4850, 5450, Curves.easeOut))
                : 1.0;

            // Fase lepas-tangan mulus (6100..6550ms): tirai & logo overlay memudar
            // tepat di atas tombol & logo asli WelcomeScreen yang identik -> ZERO kedip!
            final handoffFade = widget.morphIntoWelcome
                ? (1.0 - _interval(ms, 6100, 6550, Curves.easeOut))
                : 1.0;

            final currentCurtainRect =
                Rect.lerp(fullRect, ctaRect, morphT) ?? fullRect;
            final currentCurtainRadius = morphT < 0.02
                ? 0.0
                : lerpDouble(28.0, 999.0, morphT)!;

            final double currentLogoSize;
            final Offset currentLogoPos;
            if (morphT <= 0.001) {
              currentLogoSize =
                  lerpDouble(logoSizeCenter, logoSizeMid, sweepT)!;
              currentLogoPos =
                  Offset.lerp(logoCenterPos, logoMidPos, sweepT)!;
            } else {
              currentLogoSize =
                  lerpDouble(logoSizeMid, logoSizeHeader, morphT)!;
              currentLogoPos =
                  Offset.lerp(logoMidPos, logoHeaderPos, morphT)!;
            }

            final ctaLabelT = _interval(ms, 5650, 6080, Curves.easeOut);

            return Stack(
              children: [
                // Layer 1: Kanvas hangat solid (menutupi WelcomeScreen selama fase 1-3, lalu memudar halus)
                if (backdropOpacity > 0.001)
                  Positioned.fill(
                    child: FadeTransition(
                      opacity: AlwaysStoppedAnimation<double>(backdropOpacity),
                      child: const ColoredBox(color: AppColors.background),
                    ),
                  ),

                // Layer 2: Tirai Brand Lime (diagonal sweep -> full -> morph tepat ke tombol CTA asli)
                if (sweepT > 0.0 && handoffFade > 0.001)
                  if (morphT <= 0.001)
                    Positioned.fill(
                      child: ClipPath(
                        clipper: _DiagonalCurtainClipper(progress: sweepT),
                        child: const ColoredBox(color: _curtainLime),
                      ),
                    )
                  else
                    Positioned.fromRect(
                      rect: currentCurtainRect,
                      child: FadeTransition(
                        opacity: AlwaysStoppedAnimation<double>(handoffFade),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(currentCurtainRadius),
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Color.lerp(
                                  _curtainLime,
                                  const Color(0xFFA9BF52),
                                  morphT,
                                )!,
                                Color.lerp(
                                  _curtainLime,
                                  const Color(0xFFEAF5A1),
                                  morphT,
                                )!,
                              ],
                            ),
                          ),
                          child: Center(
                            child: FadeTransition(
                              opacity:
                                  AlwaysStoppedAnimation<double>(ctaLabelT),
                              child: Text(
                                'Mulai Perjalanan Baru',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      color: AppColors.onPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                // Layer 3: Teks kinetik "Kenali." -> "Asah." -> "Melangkah." + 3 bar progres
                if (wordsOpacity > 0.001)
                  Positioned(
                    left: 32,
                    right: 32,
                    top: safeTop + size.height * 0.45,
                    child: FadeTransition(
                      opacity: AlwaysStoppedAnimation<double>(wordsOpacity),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRect(
                            child: Transform.translate(
                              offset: Offset(0, (1 - wordLocalT) * 20),
                              child: FadeTransition(
                                opacity: AlwaysStoppedAnimation<double>(
                                  wordLocalT,
                                ),
                                child: Text(
                                  activeWord,
                                  style: GoogleFonts.bricolageGrotesque(
                                    fontSize: 44,
                                    fontWeight: FontWeight.w700,
                                    height: 1.1,
                                    letterSpacing: -0.8,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Row(
                            children: [
                              _SegmentBar(
                                fill: bar1,
                                trackColor: _barTrackColor,
                              ),
                              const SizedBox(width: 8),
                              _SegmentBar(
                                fill: bar2,
                                trackColor: _barTrackColor,
                              ),
                              const SizedBox(width: 8),
                              _SegmentBar(
                                fill: bar3,
                                trackColor: _barTrackColor,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                // Layer 4: Logo VERUJI yang meluncur tepat ke logo asli WelcomeScreen lalu lepas mulus
                if (handoffFade > 0.001)
                  Positioned(
                    left: currentLogoPos.dx,
                    top: currentLogoPos.dy,
                    child: FadeTransition(
                      opacity: AlwaysStoppedAnimation<double>(
                        (logoFadeIn * handoffFade).clamp(0.0, 1.0),
                      ),
                      child: Transform.rotate(
                        angle: logoTiltRad,
                        child: Transform.scale(
                          scale: logoScaleIn,
                          child: ClipPath(
                            clipper:
                                _LogoRibbonRevealClipper(progress: logoDrawT),
                            child: VerujiLogoMark(
                              size: currentLogoSize,
                              drawProgress: 1.0,
                              showContainer: morphT > 0.72,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Mengungkap logo VERUJI secara dinamis mulai dari lengkung bawah V -> pita kiri
/// -> menyapu ke atas kanan menuju ujung sayap & titik logo.
class _LogoRibbonRevealClipper extends CustomClipper<Path> {
  const _LogoRibbonRevealClipper({required this.progress});

  final double progress;

  @override
  Path getClip(Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p >= 0.999) {
      return Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    }
    final w = size.width;
    final h = size.height;
    final path = Path();

    final p1 = (p / 0.48).clamp(0.0, 1.0);
    final baseCenter = Offset(w * 0.42, h * 0.74);
    final baseRadius = math.max(w, h) * 0.56 * p1;
    if (baseRadius > 0.5) {
      path.addOval(Rect.fromCircle(center: baseCenter, radius: baseRadius));
    }

    if (p > 0.30) {
      final p2 = ((p - 0.30) / 0.70).clamp(0.0, 1.0);
      final wingCenter = Offset(
        lerpDouble(w * 0.36, w * 0.62, p2)!,
        lerpDouble(h * 0.72, h * 0.40, p2)!,
      );
      final wingRadius = math.max(w, h) * 0.92 * p2;
      path.addOval(Rect.fromCircle(center: wingCenter, radius: wingRadius));
    }

    return path;
  }

  @override
  bool shouldReclip(covariant _LogoRibbonRevealClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}

/// Clipper tirai diagonal menyapu dari pojok kanan-bawah ke pojok kiri-atas.
class _DiagonalCurtainClipper extends CustomClipper<Path> {
  const _DiagonalCurtainClipper({required this.progress});

  final double progress;

  @override
  Path getClip(Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p >= 0.999) {
      return Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    }
    final w = size.width;
    final h = size.height;
    final travel = (w + h) * p * 1.15;
    final topX = w - travel;
    final leftY = h - travel;

    return Path()
      ..moveTo(w, h)
      ..lineTo(topX, h)
      ..lineTo(w, leftY)
      ..close();
  }

  @override
  bool shouldReclip(covariant _DiagonalCurtainClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({
    required this.fill,
    required this.trackColor,
  });

  final double fill;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 34,
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: trackColor),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fill.clamp(0.0, 1.0),
              child: const ColoredBox(color: AppColors.primaryInk),
            ),
          ],
        ),
      ),
    );
  }
}
