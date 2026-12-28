import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Menggambar jalur berkelok 10 level dan animasi jalur terisi saat level terbuka.
class LevelPathPainter extends CustomPainter {
  const LevelPathPainter({
    required this.nodeCenters,
    required this.filledSegments,
    required this.activeFillProgress,
  });

  /// Koordinat pusat simpul dari Level 1 (indeks 0) hingga Level 10 (indeks 9).
  final List<Offset> nodeCenters;

  /// Jumlah segmen yang sudah terbuka sepenuhnya (mis. 0 jika baru Level 1).
  final int filledSegments;

  /// Progres animasi (0..1) untuk segmen terakhir yang baru terbuka.
  final double activeFillProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (nodeCenters.length < 2) return;

    final trackPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    final gradientShader = AppColors.primaryGradient.createShader(
      Rect.fromLTWH(0, 0, size.width, size.height),
    );

    final completedPaint = Paint()
      ..shader = gradientShader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..shader = gradientShader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < nodeCenters.length - 1; i++) {
      final start = nodeCenters[i];
      final end = nodeCenters[i + 1];
      final segmentPath = _buildCurve(start, end);

      // Jalur dasar (belum terisi)
      canvas.drawPath(segmentPath, trackPaint);

      if (i < filledSegments - 1) {
        // Segmen lama yang sudah dilewati -> hijau selesai
        canvas.drawPath(segmentPath, completedPaint);
      } else if (i == filledSegments - 1) {
        // Segmen terbaru menuju level aktif -> terisi animasi warna biru
        final metrics = segmentPath.computeMetrics();
        for (final metric in metrics) {
          final extractLength =
              metric.length * activeFillProgress.clamp(0.0, 1.0);
          final animatedPath = metric.extractPath(0, extractLength);
          canvas.drawPath(animatedPath, activePaint);
        }
      }
    }
  }

  Path _buildCurve(Offset start, Offset end) {
    final midY = (start.dy + end.dy) / 2;
    return Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(start.dx, midY, end.dx, midY, end.dx, end.dy);
  }

  @override
  bool shouldRepaint(covariant LevelPathPainter oldDelegate) {
    return oldDelegate.filledSegments != filledSegments ||
        oldDelegate.activeFillProgress != activeFillProgress ||
        oldDelegate.nodeCenters.length != nodeCenters.length;
  }
}
