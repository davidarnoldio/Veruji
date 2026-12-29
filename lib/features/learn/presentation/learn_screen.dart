import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/learn/presentation/chapter_test_screen.dart';
import 'package:langkah_karier/features/learn/presentation/material_screen.dart';

/// Pusat Pembelajaran dalam kondisi awal bersih (zero-state bila belum memilih bidang).
class LearnScreen extends StatelessWidget {
  const LearnScreen({
    super.key,
    required this.appState,
    required this.onOpenLevelMap,
  });

  final AppState appState;
  final VoidCallback onOpenLevelMap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final track = appState.selectedTrack;
        if (track == null) {
          return SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 116),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: buildEditorialStaggerChildren([
                  const Text(
                    'Pusat Pembelajaran',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Belum ada bidang aktif',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Tentukan bidang belajar melalui Analisis CV atau Tes Minat & Bakat terlebih dahulu untuk membuka modul dan tes bab.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                CvAnalysisScreen(appState: appState),
                          ),
                        );
                      },
                      child: const Text('Tentukan Arah Karier'),
                    ),
                  ),
                ]),
              ),
            ),
          );
        }

        final levels = appState.levels;
        final completedCount = appState.completedLevelCount;

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 116),
            children: buildEditorialStaggerChildren([
              Row(
                children: [
                  const Text(
                    'Pusat Pembelajaran',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Level ${appState.unlockedLevel} dari 10',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                track.fullName,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 12),
              Row(
                children: List.generate(5, (i) {
                  final filled = i < (completedCount ~/ 2);
                  return Expanded(
                    child: Container(
                      height: 5,
                      margin: EdgeInsets.only(right: i == 4 ? 0 : 6),
                      decoration: BoxDecoration(
                        gradient: filled ? AppColors.primaryGradient : null,
                        color: filled ? null : AppColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Skor min. 85 per bab · Soal berganti tiap percobaan.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      'Level Aktif: ${levels[(appState.unlockedLevel - 1).clamp(0, 9)].title}',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${((completedCount / 10) * 100).round()}%',
                    style: GoogleFonts.bricolageGrotesque(
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < 4; i++) ...[
                _ChapterTimelineRow(
                  index: i + 1,
                  title: levels[i].title,
                  statusText: i < completedCount
                      ? 'Bab ${i + 1} · Lulus (${levels[i].bestScore ?? 85})'
                      : (i == completedCount
                          ? 'Bab ${i + 1} · Siap Dipelajari'
                          : 'Bab ${i + 1} · Terkunci'),
                  isCompleted: i < completedCount,
                  isActive: i == completedCount,
                  isLocked: i > completedCount,
                  onReadMaterial: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MaterialScreen(
                          appState: appState,
                          levelNode: levels[i],
                        ),
                      ),
                    );
                  },
                  onStartTest: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChapterTestScreen(
                          appState: appState,
                          levelNode: levels[i],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}

class _ChapterTimelineRow extends StatelessWidget {
  const _ChapterTimelineRow({
    required this.index,
    required this.title,
    required this.statusText,
    required this.isCompleted,
    required this.isActive,
    required this.isLocked,
    required this.onReadMaterial,
    required this.onStartTest,
  });

  final int index;
  final String title;
  final String statusText;
  final bool isCompleted;
  final bool isActive;
  final bool isLocked;
  final VoidCallback onReadMaterial;
  final VoidCallback onStartTest;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? AppColors.primary
                        : (isActive ? AppColors.background : AppColors.border),
                    shape: BoxShape.circle,
                    border: isActive
                        ? Border.all(color: AppColors.primary, width: 2.2)
                        : null,
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 1.4,
                    color: AppColors.border,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              statusText,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              title,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    color: isLocked
                                        ? AppColors.textSecondary
                                        : AppColors.textPrimary,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        isLocked
                            ? Icons.lock_outline
                            : (isActive
                                ? Icons.keyboard_arrow_up
                                : Icons.chevron_right),
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                  if (isActive) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: onReadMaterial,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: AppColors.background,
                              ),
                              child: const Text('Baca Materi'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: onStartTest,
                              child: Text('Tes Bab $index'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
