import 'package:flutter/material.dart';

/// Monogram logo Veruji (squircle lembut + tanda V/centang dengan titik ujung)
/// mendukung [drawProgress] (0.0..1.0) untuk animasi garis pada entrance screen.
class VerujiLogoMark extends StatelessWidget {
  const VerujiLogoMark({
    super.key,
    this.size = 86,
    this.drawProgress = 1.0,
    this.dotScale = 1.0,
  });

  final double size;
  final double drawProgress;
  final double dotScale;

  static const Color squircleColor = Color(0xFFF2F3EE);
  static const Color strokePrimary = Color(0xFF53694F);
  static const Color strokeAccent = Color(0xFF7B9076);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: squircleColor,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: CustomPaint(
        painter: _VerujiMarkPainter(
          drawProgress: drawProgress.clamp(0.0, 1.0),
          dotScale: dotScale.clamp(0.0, 1.2),
        ),
      ),
    );
  }
}

class _VerujiMarkPainter extends CustomPainter {
  const _VerujiMarkPainter({
    required this.drawProgress,
    required this.dotScale,
  });

  final double drawProgress;
  final double dotScale;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeWidth = w * 0.068;

    // Garis utama huruf V yang naik menjadi tanda centang ke kanan atas.
    final start = Offset(w * 0.34, h * 0.42);
    final vertex = Offset(w * 0.48, h * 0.65);
    final end = Offset(w * 0.67, h * 0.36);

    final mainPath = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(vertex.dx, vertex.dy)
      ..lineTo(end.dx, end.dy);

    final mainPaint = Paint()
      ..color = VerujiLogoMark.strokePrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Aksen lengkung halus di sisi kiri bawah (seperti pada logo referensi).
    final accentPath = Path()
      ..moveTo(w * 0.32, h * 0.54)
      ..quadraticBezierTo(w * 0.42, h * 0.57, vertex.dx, vertex.dy);

    final accentPaint = Paint()
      ..color = VerujiLogoMark.strokeAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.72
      ..strokeCap = StrokeCap.round;

    if (drawProgress > 0) {
      for (final metric in mainPath.computeMetrics()) {
        final extracted = metric.extractPath(0, metric.length * drawProgress);
        canvas.drawPath(extracted, mainPaint);
      }

      if (drawProgress > 0.35) {
        final accentProgress = ((drawProgress - 0.35) / 0.45).clamp(0.0, 1.0);
        for (final metric in accentPath.computeMetrics()) {
          final extracted =
              metric.extractPath(0, metric.length * accentProgress);
          canvas.drawPath(extracted, accentPaint);
        }
      }
    }

    // Titik bundar penanda terverifikasi di ujung kanan atas.
    if (dotScale > 0) {
      final dotPaint = Paint()
        ..color = VerujiLogoMark.strokePrimary
        ..style = PaintingStyle.fill;
      canvas.drawCircle(end, w * 0.056 * dotScale, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _VerujiMarkPainter oldDelegate) {
    return oldDelegate.drawProgress != drawProgress ||
        oldDelegate.dotScale != dotScale;
  }
}
