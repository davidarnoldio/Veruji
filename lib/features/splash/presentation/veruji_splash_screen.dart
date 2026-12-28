import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';

/// Layar pembuka (entrance animation) Veruji:
/// langsung menganimasikan logo sejak frame pertama (tanpa jeda kosong)
/// dan menahannya sedikit lebih lama agar identitas merek terasa jelas.
class VerujiSplashScreen extends StatefulWidget {
  const VerujiSplashScreen({
    super.key,
    required this.reduceMotion,
    required this.onFinished,
  });

  final bool reduceMotion;
  final VoidCallback onFinished;

  @override
  State<VerujiSplashScreen> createState() => _VerujiSplashScreenState();
}

class _VerujiSplashScreenState extends State<VerujiSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _squircleScale;
  late final Animation<double> _squircleOpacity;
  late final Animation<double> _logoReveal;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<Offset> _wordmarkSlide;
  late final Animation<double> _arcDraw;

  Timer? _finishTimer;
  bool _precached = false;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.reduceMotion
          ? const Duration(milliseconds: 1)
          : const Duration(milliseconds: 2200),
    );

    // Langsung muncul sejak t = 0 tanpa jeda kosong.
    _squircleScale = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOutBack),
      ),
    );
    _squircleOpacity = Tween<double>(begin: 0.25, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.18, curve: Curves.easeOut),
      ),
    );
    _logoReveal = Tween<double>(begin: 0.15, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.56, curve: Curves.easeOutCubic),
      ),
    );
    _arcDraw = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.05, 0.70, curve: Curves.easeOutCubic),
      ),
    );
    _wordmarkOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.32, 0.72, curve: Curves.easeOut),
      ),
    );
    _wordmarkSlide = Tween<Offset>(
      begin: const Offset(0, 0.20),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.32, 0.76, curve: Curves.easeOutCubic),
      ),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _finishTimer = Timer(
          widget.reduceMotion
              ? const Duration(milliseconds: 700)
              : const Duration(milliseconds: 1800),
          () {
            if (mounted) widget.onFinished();
          },
        );
      }
    });

    _controller.forward();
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
    _finishTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _SplashBackdropPainter(
                    arcProgress: widget.reduceMotion ? 1.0 : _arcDraw.value,
                  ),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Opacity(
                      opacity:
                          widget.reduceMotion ? 1.0 : _squircleOpacity.value,
                      child: Transform.scale(
                        scale: widget.reduceMotion ? 1.0 : _squircleScale.value,
                        child: VerujiLogoMark(
                          size: 96,
                          drawProgress:
                              widget.reduceMotion ? 1.0 : _logoReveal.value,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity:
                          widget.reduceMotion ? 1.0 : _wordmarkOpacity.value,
                      child: SlideTransition(
                        position: widget.reduceMotion
                            ? const AlwaysStoppedAnimation<Offset>(Offset.zero)
                            : _wordmarkSlide,
                        child: Text(
                          'VERUJI',
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  const _SplashBackdropPainter({required this.arcProgress});

  final double arcProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final softBlobPaint = Paint()
      ..color = AppColors.surfaceSubtle.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(
      Offset(size.width * 0.90, size.height * 0.08),
      size.width * 0.28,
      softBlobPaint,
    );

    canvas.drawCircle(
      Offset(size.width * 0.06, size.height * 0.96),
      size.width * 0.26,
      softBlobPaint,
    );

    if (arcProgress > 0) {
      final arcPath = Path()
        ..moveTo(size.width * 0.54, size.height * 0.19)
        ..quadraticBezierTo(
          size.width * 0.72,
          size.height * 0.07,
          size.width * 1.02,
          size.height * 0.07,
        );

      final arcPaint = Paint()
        ..color = AppColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;

      for (final metric in arcPath.computeMetrics()) {
        final extracted = metric.extractPath(0, metric.length * arcProgress);
        canvas.drawPath(extracted, arcPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SplashBackdropPainter oldDelegate) {
    return oldDelegate.arcProgress != arcProgress;
  }
}
