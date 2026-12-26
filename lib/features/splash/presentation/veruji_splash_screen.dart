import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';

/// Layar pembuka (entrance animation) Veruji yang mengikuti komposisi logo:
/// latar putih bersih, aksen lingkaran organik halus, animasi garis logo V,
/// dan kemunculan wordmark VERUJI sebelum masuk ke Beranda.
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
  late final Animation<double> _strokeDraw;
  late final Animation<double> _dotScale;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<Offset> _wordmarkSlide;
  late final Animation<double> _arcDraw;

  Timer? _finishTimer;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.reduceMotion
          ? const Duration(milliseconds: 1)
          : const Duration(milliseconds: 1450),
    );

    _squircleScale = Tween<double>(begin: 0.86, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.34, curve: Curves.easeOutCubic),
      ),
    );
    _squircleOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.28, curve: Curves.easeOut),
      ),
    );
    _arcDraw = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.10, 0.72, curve: Curves.easeOutCubic),
      ),
    );
    _strokeDraw = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.24, 0.68, curve: Curves.easeInOutCubic),
      ),
    );
    _dotScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.62, 0.82, curve: Curves.easeOutBack),
      ),
    );
    _wordmarkOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.64, 0.94, curve: Curves.easeOut),
      ),
    );
    _wordmarkSlide = Tween<Offset>(
      begin: const Offset(0, 0.24),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.64, 0.96, curve: Curves.easeOutCubic),
      ),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _finishTimer = Timer(
          widget.reduceMotion
              ? const Duration(milliseconds: 250)
              : const Duration(milliseconds: 480),
          () {
            if (mounted) widget.onFinished();
          },
        );
      }
    });

    _controller.forward();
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
      backgroundColor: Colors.white,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Stack(
            children: [
              // Aksen lingkaran & garis lengkung organik kanan atas + kiri bawah.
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
                      opacity: widget.reduceMotion ? 1.0 : _squircleOpacity.value,
                      child: Transform.scale(
                        scale: widget.reduceMotion ? 1.0 : _squircleScale.value,
                        child: VerujiLogoMark(
                          size: 86,
                          drawProgress:
                              widget.reduceMotion ? 1.0 : _strokeDraw.value,
                          dotScale: widget.reduceMotion ? 1.0 : _dotScale.value,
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
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: const Color(0xFF1F2320),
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
      ..color = const Color(0xFFF7F8F4)
      ..style = PaintingStyle.fill;

    // Lingkaran halus kanan atas
    canvas.drawCircle(
      Offset(size.width * 0.90, size.height * 0.08),
      size.width * 0.28,
      softBlobPaint,
    );

    // Lingkaran halus kiri bawah
    canvas.drawCircle(
      Offset(size.width * 0.06, size.height * 0.96),
      size.width * 0.26,
      softBlobPaint,
    );

    // Garis lengkung tipis di kanan atas yang menggambar halus saat masuk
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
        ..color = const Color(0xFFE5E7E1)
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
