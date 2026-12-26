import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/home/data/home_mock_data.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Beranda Veruji dimulai dari kondisi nol (pengguna baru tanpa data dummy).
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.appState,
    required this.onOpenLearn,
    required this.onOpenLevelMap,
  });

  final AppState appState;
  final VoidCallback onOpenLearn;
  final VoidCallback onOpenLevelMap;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _dismissedH1Banner = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final track = widget.appState.selectedTrack;
        final upcomingInterview = widget.appState.nextInterviewApplication;
        final showH1Card = upcomingInterview != null && !_dismissedH1Banner;
        final completedCount = widget.appState.completedLevelCount;
        final currentLevel = widget.appState.unlockedLevel;
        final progressPercent = ((completedCount / 10) * 100).round();

        return SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                sliver: SliverList.list(
                  children: [
                    _TopBrandBar(
                      hasNotification: upcomingInterview != null,
                      onOpenSettings: () => _showAccessibilitySheet(context),
                      onOpenNotifications: () =>
                          _showNotificationsSheet(context, upcomingInterview),
                    ),
                    const SizedBox(height: 20),
                    if (showH1Card) ...[
                      _InterviewPrepCard(
                        application: upcomingInterview,
                        onSkip: () =>
                            setState(() => _dismissedH1Banner = true),
                        onReview: () {
                          if (track != null) {
                            _showDailyQuestSheet(
                              context,
                              HomeMockData.dailyQuestFor(track),
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (track == null)
                      _FreshUserHero(
                        onOpenCvAnalysis: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CvAnalysisScreen(appState: widget.appState),
                            ),
                          );
                        },
                        onPickTrackManually: () => _showTrackPicker(context),
                      )
                    else ...[
                      Row(
                        children: [
                          const Text(
                            'Arah Karier Aktif',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () => _showTrackPicker(context),
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.appState.isTrackLocked
                                        ? Icons.lock_outline
                                        : Icons.swap_horiz_rounded,
                                    size: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    widget.appState.isTrackLocked
                                        ? 'Terkonfirmasi'
                                        : 'Ganti bidang',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        track.fullName,
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                      const SizedBox(height: 16),
                      _HorizontalJourneyTrack(
                        completedStageCount: completedCount ~/ 2,
                        activeStageIndex:
                            ((currentLevel - 1) ~/ 2).clamp(0, 4),
                      ),
                      const SizedBox(height: 22),
                      _ActiveModuleCard(
                        currentLevel: currentLevel,
                        completedCount: completedCount,
                        progressPercent: progressPercent,
                        trackSummary: track.summary,
                        onContinue: widget.onOpenLearn,
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Container(
                            width: 2.5,
                            height: 18,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Aktivitas Berikutnya',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${widget.appState.dailyQuestCompleted ? 1 : 0} dari 4 selesai',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _ActivityTile(
                        title: 'Analisis CV & Penilaian Karier',
                        subtitle: widget.appState.latestRecommendation != null
                            ? widget.appState.latestRecommendation!.sourceLabel
                            : 'Unggah CV (PDF/JPG) atau tes minat & bakat',
                        actionLabel: 'Buka',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CvAnalysisScreen(appState: widget.appState),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _ActivityTile(
                        title: 'Peta 10 Level',
                        subtitle:
                            'Level $currentLevel siap · Nilai lulus ${LevelNode.passingScore}',
                        actionLabel: 'Buka Peta',
                        onTap: widget.onOpenLevelMap,
                      ),
                      const SizedBox(height: 10),
                      _ActivityTile(
                        title: 'Daily Quest',
                        subtitle: widget.appState.dailyQuestCompleted &&
                                widget.appState.lastDailyQuestDuration != null
                            ? 'Selesai · Waktu tercatat ${formatStopwatch(widget.appState.lastDailyQuestDuration!)}'
                            : 'Tanpa batas waktu · Waktu pengerjaan tetap dicatat',
                        actionLabel: widget.appState.dailyQuestCompleted
                            ? 'Selesai'
                            : 'Mulai',
                        highlighted: widget.appState.dailyQuestCompleted,
                        onTap: widget.appState.dailyQuestCompleted
                            ? null
                            : () => _showDailyQuestSheet(
                                  context,
                                  HomeMockData.dailyQuestFor(track),
                                ),
                      ),
                      const SizedBox(height: 10),
                      _ActivityTile(
                        title: 'Wawancara Verbal',
                        subtitle:
                            'Latih isi jawaban, kelancaran, kepercayaan diri, & tatap kamera',
                        actionLabel: 'Latih',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: const Text('Wawancara Verbal'),
                                ),
                                body: InterviewScreen(appState: widget.appState),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showTrackPicker(BuildContext context) async {
    if (widget.appState.isTrackLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Bidang sudah terkunci sampai 10 level selesai (100%).',
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pilih bidang karier',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Bidang masih bisa diganti selama progres masih 0%.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                for (final track in CareerTrack.values) ...[
                  InkWell(
                    onTap: () {
                      widget.appState.selectTrack(track);
                      Navigator.of(sheetContext).pop();
                    },
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: track == widget.appState.selectedTrack
                            ? AppColors.mintSoft
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: track == widget.appState.selectedTrack
                            ? Border.all(color: AppColors.primary, width: 1.4)
                            : null,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.fullName,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.summary,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (track == widget.appState.selectedTrack)
                            const Icon(
                              Icons.check_circle,
                              color: AppColors.primary,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (track != CareerTrack.values.last)
                    const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showDailyQuestSheet(
    BuildContext context,
    DailyQuestItem quest,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return _DailyQuestSessionSheet(
          quest: quest,
          onComplete: (elapsed) {
            widget.appState.completeDailyQuest(elapsed);
            Navigator.of(sheetContext).pop();
          },
        );
      },
    );
  }

  Future<void> _showAccessibilitySheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: widget.appState,
          builder: (context, _) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preferensi tampilan',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Kurangi gerakan'),
                      subtitle: const Text(
                        'Matikan animasi jalur level dan transisi layar.',
                      ),
                      value: widget.appState.reduceMotion,
                      activeTrackColor: AppColors.primary,
                      onChanged: widget.appState.setReduceMotion,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showNotificationsSheet(
    BuildContext context,
    JobApplication? upcomingInterview,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifikasi',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (upcomingInterview == null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Text(
                      'Belum ada notifikasi. Pengingat Review H-1 akan muncul saat ada lamaran berstatus Wawancara.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Persiapan Wawancara · ${upcomingInterview.companyName}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Posisi ${upcomingInterview.position}. Review H-1 tersedia secara opsional.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FreshUserHero extends StatelessWidget {
  const _FreshUserHero({
    required this.onOpenCvAnalysis,
    required this.onPickTrackManually,
  });

  final VoidCallback onOpenCvAnalysis;
  final VoidCallback onPickTrackManually;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Langkah pertama',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Mulai perjalanan\nkarier IT Anda.',
          style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontSize: 30,
              ),
        ),
        const SizedBox(height: 10),
        Text(
          'Belum ada bidang belajar aktif. Unggah CV atau ikuti tes minat & bakat untuk memetakan arah karier yang paling sesuai.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Progres perjalanan: 0%',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Selama progres masih 0%, bidang dapat diganti kapan saja sebelum mulai mengerjakan Level 1.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onOpenCvAnalysis,
                  child: const Text('Analisis CV & Tes Minat'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onPickTrackManually,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.background,
                  ),
                  child: const Text('Pilih Bidang Sendiri'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopBrandBar extends StatelessWidget {
  const _TopBrandBar({
    required this.hasNotification,
    required this.onOpenSettings,
    required this.onOpenNotifications,
  });

  final bool hasNotification;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const VerujiLogoMark(size: 32),
        const SizedBox(width: 8),
        Text(
          'VERUJI',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppColors.textPrimary,
          ),
        ),
        const Spacer(),
        _CircleIconButton(
          icon: Icons.info_outline_rounded,
          tooltip: 'Preferensi & kurangi gerakan',
          onTap: onOpenSettings,
        ),
        const SizedBox(width: 8),
        Stack(
          children: [
            _CircleIconButton(
              icon: Icons.notifications_none_rounded,
              tooltip: 'Notifikasi',
              onTap: onOpenNotifications,
            ),
            if (hasNotification)
              Positioned(
                right: 9,
                top: 9,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: AppColors.textPrimary),
        ),
      ),
    );
  }
}

class _InterviewPrepCard extends StatelessWidget {
  const _InterviewPrepCard({
    required this.application,
    required this.onSkip,
    required this.onReview,
  });

  final JobApplication application;
  final VoidCallback onSkip;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Persiapan H-1 Wawancara',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      application.companyName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${application.position} · Opsional',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: onSkip,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: AppColors.background,
                    shape: BoxShape.circle,
                  ),
                  child: const Text(
                    'Lewati',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onReview,
              child: const Text('Tinjau Materi & Latihan'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HorizontalJourneyTrack extends StatelessWidget {
  const _HorizontalJourneyTrack({
    required this.completedStageCount,
    required this.activeStageIndex,
  });

  final int completedStageCount;
  final int activeStageIndex;

  @override
  Widget build(BuildContext context) {
    final labels = List.generate(5, (i) {
      if (i < completedStageCount) return 'M${i + 1} Lulus';
      if (i == activeStageIndex) return 'M${i + 1} Aktif';
      return 'M${i + 1}';
    });

    return Column(
      children: [
        SizedBox(
          height: 26,
          width: double.infinity,
          child: CustomPaint(
            painter: _WaveJourneyPainter(activeIndex: activeStageIndex),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(labels.length, (i) {
            final isActive = i == activeStageIndex;
            return Text(
              labels[i],
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                color: isActive ? AppColors.primary : AppColors.textSecondary,
              ),
            );
          }),
        ),
      ],
    );
  }
}

class _WaveJourneyPainter extends CustomPainter {
  const _WaveJourneyPainter({required this.activeIndex});

  final int activeIndex;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 5;
    final points = List<Offset>.generate(count, (i) {
      final x = 10 + (size.width - 20) * (i / (count - 1));
      final y = size.height / 2 + (i.isEven ? 2.5 : -2.5);
      return Offset(x, y);
    });

    final inactiveLine = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final activeLine = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    for (var i = 0; i < count - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      final midX = (p1.dx + p2.dx) / 2;
      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..cubicTo(midX, p1.dy - 4, midX, p2.dy + 4, p2.dx, p2.dy);
      canvas.drawPath(path, i < activeIndex ? activeLine : inactiveLine);
    }

    for (var i = 0; i < count; i++) {
      final center = points[i];
      if (i == activeIndex) {
        canvas.drawCircle(center, 7, Paint()..color = AppColors.background);
        canvas.drawCircle(
          center,
          7,
          Paint()
            ..color = AppColors.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        canvas.drawCircle(center, 3, Paint()..color = AppColors.primary);
      } else if (i < activeIndex) {
        canvas.drawCircle(center, 4.5, Paint()..color = AppColors.primary);
      } else {
        canvas.drawCircle(center, 4, Paint()..color = AppColors.border);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WaveJourneyPainter oldDelegate) =>
      oldDelegate.activeIndex != activeIndex;
}

class _ActiveModuleCard extends StatelessWidget {
  const _ActiveModuleCard({
    required this.currentLevel,
    required this.completedCount,
    required this.progressPercent,
    required this.trackSummary,
    required this.onContinue,
  });

  final int currentLevel;
  final int completedCount;
  final int progressPercent;
  final String trackSummary;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$completedCount dari 10 level selesai · Level $currentLevel siap',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Perjalanan Kompetensi',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
              ),
              Text(
                '$progressPercent%',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progressPercent / 100,
              minHeight: 7,
              backgroundColor: AppColors.border,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.primary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '$trackSummary Evaluasi min. skor 85.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onContinue,
              child: const Text('Lanjutkan Belajar'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
    this.highlighted = false,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: highlighted ? AppColors.mintSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              actionLabel,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyQuestSessionSheet extends StatefulWidget {
  const _DailyQuestSessionSheet({
    required this.quest,
    required this.onComplete,
  });

  final DailyQuestItem quest;
  final ValueChanged<Duration> onComplete;

  @override
  State<_DailyQuestSessionSheet> createState() =>
      _DailyQuestSessionSheetState();
}

class _DailyQuestSessionSheetState extends State<_DailyQuestSessionSheet> {
  final TextEditingController _answerController = TextEditingController();
  Duration _elapsed = Duration.zero;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _elapsed += const Duration(seconds: 1);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _answerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Daily Quest',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Tanpa batas waktu',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text(
                  'Waktu pengerjaan tetap dicatat',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  formatStopwatch(_elapsed),
                  style: AppTypography.timer(fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.quest.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _answerController,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      fillColor: AppColors.background,
                      hintText: 'Tulis jawaban ringkas Anda...',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => widget.onComplete(_elapsed),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.mintSoft,
                  foregroundColor: AppColors.textPrimary,
                ),
                child: const Text('Simpan & Selesaikan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
