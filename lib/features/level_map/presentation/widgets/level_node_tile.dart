import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class LevelNodeTile extends StatelessWidget {
  const LevelNodeTile({
    super.key,
    required this.node,
    required this.alignLabelRight,
    required this.onTap,
  });

  final LevelNode node;
  final bool alignLabelRight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLocked = node.status == LevelStatus.locked;
    final isCompleted = node.status == LevelStatus.completed;
    final isUnlocked = node.status == LevelStatus.unlocked;

    final Color circleColor;
    final Color borderColor;
    final Color numberColor;

    if (isCompleted) {
      circleColor = AppColors.emerald;
      borderColor = AppColors.emerald;
      numberColor = Colors.white;
    } else if (isUnlocked) {
      circleColor = AppColors.blue;
      borderColor = AppColors.navy;
      numberColor = Colors.white;
    } else {
      circleColor = AppColors.surface;
      borderColor = AppColors.border;
      numberColor = AppColors.textMuted;
    }

    final badge = GestureDetector(
      onTap: onTap,
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: circleColor,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: isUnlocked ? 3 : 2),
        ),
        alignment: Alignment.center,
        child: isCompleted
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${node.level}',
                    style: TextStyle(
                      color: numberColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                    ),
                  ),
                  const Icon(Icons.check, color: Colors.white, size: 14),
                ],
              )
            : Text(
                '${node.level}',
                style: TextStyle(
                  color: numberColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );

    final label = GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 196),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isUnlocked ? AppColors.surface : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isUnlocked
                ? AppColors.blue
                : (isCompleted ? AppColors.emerald : AppColors.border),
            width: isUnlocked ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Level ${node.level} · ${node.questionCount} soal',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isLocked
                    ? AppColors.textMuted
                    : (isCompleted ? AppColors.emerald : AppColors.blue),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              node.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: isLocked ? AppColors.textMuted : AppColors.navy,
                height: 1.3,
              ),
            ),
            if (isCompleted && node.bestScore != null) ...[
              const SizedBox(height: 3),
              Text(
                'Nilai terbaik ${node.bestScore}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ] else if (isUnlocked) ...[
              const SizedBox(height: 3),
              const Text(
                'Ketuk untuk mulai',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: alignLabelRight
          ? [badge, const SizedBox(width: 12), label]
          : [label, const SizedBox(width: 12), badge],
    );
  }
}
