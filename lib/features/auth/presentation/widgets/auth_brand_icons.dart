import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ikon merek Google resmi 4 warna (G mark) yang digambar vektor presisi.
class GoogleBrandIcon extends StatelessWidget {
  const GoogleBrandIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleLogoPainter()),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = w * 0.19;
    final rect = Rect.fromLTWH(
      stroke * 0.65,
      stroke * 0.65,
      w - stroke * 1.3,
      h - stroke * 1.3,
    );

    Paint arcPaint(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Merah (atas kiri -> atas kanan)
    canvas.drawArc(
      rect,
      -math.pi * 0.80,
      math.pi * 0.56,
      false,
      arcPaint(const Color(0xFFEA4335)),
    );
    // Kuning (kiri)
    canvas.drawArc(
      rect,
      math.pi * 0.78,
      math.pi * 0.44,
      false,
      arcPaint(const Color(0xFFFBBC05)),
    );
    // Hijau (bawah)
    canvas.drawArc(
      rect,
      math.pi * 0.18,
      math.pi * 0.62,
      false,
      arcPaint(const Color(0xFF34A853)),
    );
    // Biru (kanan bawah + palang tengah G)
    canvas.drawArc(
      rect,
      -math.pi * 0.04,
      math.pi * 0.28,
      false,
      arcPaint(const Color(0xFF4285F4)),
    );

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(
        w * 0.50,
        h * 0.42,
        w * 0.46,
        stroke * 0.92,
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Ikon merek WhatsApp resmi (gelembung hijau `#25D366` + gagang telepon putih).
class WhatsAppBrandIcon extends StatelessWidget {
  const WhatsAppBrandIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _WhatsAppLogoPainter()),
    );
  }
}

class _WhatsAppLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.52, h * 0.48);
    final radius = w * 0.44;

    final bubblePaint = Paint()
      ..color = const Color(0xFF25D366)
      ..style = PaintingStyle.fill;

    // Lingkaran utama + ekor sudut kiri bawah khas WhatsApp
    canvas.drawCircle(center, radius, bubblePaint);
    final tail = Path()
      ..moveTo(w * 0.16, h * 0.72)
      ..lineTo(w * 0.08, h * 0.94)
      ..lineTo(w * 0.32, h * 0.86)
      ..close();
    canvas.drawPath(tail, bubblePaint);

    // Gagang telepon putih di dalam gelembung
    final handsetPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.115
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final handset = Path()
      ..moveTo(w * 0.38, h * 0.33)
      ..quadraticBezierTo(w * 0.34, h * 0.48, w * 0.46, h * 0.58)
      ..quadraticBezierTo(w * 0.57, h * 0.67, w * 0.68, h * 0.62);
    canvas.drawPath(handset, handsetPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
