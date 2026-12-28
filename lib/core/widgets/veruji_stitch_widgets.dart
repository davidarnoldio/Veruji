import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Tombol utama khas VERUJI Stitch dengan gradien lime-horizon
/// (`#A9BF52` -> `#EAF5A1`) dan teks charcoal `#20251E`.
class VerujiGradientButton extends StatelessWidget {
  const VerujiGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = true,
    this.minHeight = 48,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final button = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: Ink(
        decoration: BoxDecoration(
          gradient: enabled ? AppColors.primaryGradient : null,
          color: enabled ? null : AppColors.disabled,
          borderRadius: BorderRadius.circular(999),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            constraints: BoxConstraints(minHeight: minHeight),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 18,
                    color: enabled
                        ? AppColors.onPrimary
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: enabled
                              ? AppColors.onPrimary
                              : AppColors.textSecondary,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (expand) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }
}

/// Progress bar horizontal dengan isian gradien lime-horizon Stitch.
class VerujiGradientProgressBar extends StatelessWidget {
  const VerujiGradientProgressBar({
    super.key,
    required this.progress,
    this.height = 8,
  });

  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return Container(
      width: double.infinity,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.border,
        borderRadius: BorderRadius.circular(999),
      ),
      clipBehavior: Clip.antiAlias,
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: clamped,
        child: Container(
          decoration: BoxDecoration(
            gradient: AppColors.primaryGradient,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

/// Lencana status lembut (`#DCE8B5` + border lime tipis) ala Stitch.
class VerujiStatusPill extends StatelessWidget {
  const VerujiStatusPill({
    super.key,
    required this.label,
    this.isPositive = true,
    this.isWarning = false,
  });

  final String label;
  final bool isPositive;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color border;
    final Color fg;
    if (isWarning) {
      bg = AppColors.warningSoft;
      border = AppColors.warning.withValues(alpha: 0.28);
      fg = AppColors.onWarningContainer;
    } else if (isPositive) {
      bg = AppColors.softGreen;
      border = AppColors.primary.withValues(alpha: 0.35);
      fg = AppColors.textPrimary;
    } else {
      bg = AppColors.surfaceSubtle;
      border = AppColors.border;
      fg = AppColors.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w500,
            ),
      ),
    );
  }
}

/// Visualisasi jalur perjalanan organik 5 tahap di Beranda sesuai Stitch.
class VerujiOrganicJourneyPath extends StatelessWidget {
  const VerujiOrganicJourneyPath({
    super.key,
    required this.completedCount,
    this.totalNodes = 5,
    this.labels = const ['M1', 'M2', 'M3', 'M4', 'M5'],
  });

  /// Jumlah tahap yang sudah selesai (`0..totalNodes`).
  final int completedCount;
  final int totalNodes;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final safeCompleted = completedCount.clamp(0, totalNodes);
    final activeIndex =
        safeCompleted < totalNodes ? safeCompleted : totalNodes - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          width: double.infinity,
          child: CustomPaint(
            painter: _OrganicJourneyPainter(
              completedCount: safeCompleted,
              totalNodes: totalNodes,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(totalNodes, (i) {
            final base = i < labels.length ? labels[i] : 'M${i + 1}';
            final isDone = i < safeCompleted;
            final isActive = i == activeIndex && safeCompleted < totalNodes;
            final text = isDone
                ? '$base Lulus'
                : isActive
                    ? '$base Aktif'
                    : base;
            return Text(
              text,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: isActive || isDone
                        ? AppColors.primaryInk
                        : AppColors.textSecondary,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                  ),
            );
          }),
        ),
      ],
    );
  }
}

class _OrganicJourneyPainter extends CustomPainter {
  const _OrganicJourneyPainter({
    required this.completedCount,
    required this.totalNodes,
  });

  final int completedCount;
  final int totalNodes;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    Offset p(double vx, double vy) => Offset(
          (vx / 350.0) * w,
          (vy / 44.0) * h,
        );

    final trackPath = Path()
      ..moveTo(p(16, 24).dx, p(16, 24).dy)
      ..cubicTo(
        p(65, 10).dx,
        p(65, 10).dy,
        p(110, 34).dx,
        p(110, 34).dy,
        p(175, 22).dx,
        p(175, 22).dy,
      )
      ..cubicTo(
        p(240, 10).dx,
        p(240, 10).dy,
        p(285, 34).dx,
        p(285, 34).dy,
        p(334, 20).dx,
        p(334, 20).dy,
      );

    final bgPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(trackPath, bgPaint);

    final metrics = trackPath.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;

    final progressFraction = totalNodes <= 1
        ? 0.0
        : (completedCount / (totalNodes - 1)).clamp(0.0, 1.0);

    if (progressFraction > 0) {
      final activePath = metric.extractPath(0, metric.length * progressFraction);
      final activePaint = Paint()
        ..shader = AppColors.primaryGradient.createShader(
          Rect.fromLTWH(0, 0, w, h),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(activePath, activePaint);
    }

    for (var i = 0; i < totalNodes; i++) {
      final t = totalNodes <= 1 ? 0.0 : i / (totalNodes - 1);
      final tangent = metric.getTangentForOffset(metric.length * t);
      if (tangent == null) continue;
      final center = tangent.position;

      if (i < completedCount) {
        canvas.drawCircle(
          center,
          5,
          Paint()..color = AppColors.primary,
        );
      } else if (i == completedCount) {
        canvas.drawCircle(
          center,
          7,
          Paint()..color = AppColors.surface,
        );
        canvas.drawCircle(
          center,
          7,
          Paint()
            ..color = AppColors.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
        canvas.drawCircle(
          center,
          2.6,
          Paint()..color = AppColors.primary,
        );
      } else {
        canvas.drawCircle(
          center,
          4,
          Paint()..color = AppColors.border,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OrganicJourneyPainter oldDelegate) {
    return oldDelegate.completedCount != completedCount ||
        oldDelegate.totalNodes != totalNodes;
  }
}

/// Tombol ikon bulat putih dengan border tipis khas header Stitch.
class VerujiCircleIconButton extends StatelessWidget {
  const VerujiCircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.showBadgeDot = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool showBadgeDot;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.surface,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 20, color: AppColors.textPrimary),
                if (showBadgeDot)
                  Positioned(
                    top: 11,
                    right: 11,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.primaryGradient,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
