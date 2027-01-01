import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/home/presentation/daily_quest_screen.dart';
import 'package:langkah_karier/features/home/presentation/review_h1_screen.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/profile/presentation/notifications_screen.dart';

/// Beranda Veruji sesuai desain editorial Stitch (`01_beranda`), dimulai dari
/// kondisi nol (pengguna baru tanpa data dummy).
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
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 120),
                sliver: SliverList.list(
                  children: buildEditorialStaggerChildren([
                    _TopBrandBar(
                      hasNotification: widget.appState.notifications.isNotEmpty,
                      onOpenSettings: () => _showRuleAndMotionSheet(context),
                      onOpenNotifications: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                NotificationsScreen(appState: widget.appState),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    if (showH1Card) ...[
                      _InterviewPrepCard(
                        application: upcomingInterview,
                        onSkip: () => setState(() => _dismissedH1Banner = true),
                        onReview: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ReviewH1Screen(
                                appState: widget.appState,
                                application: upcomingInterview,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 28),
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
                      // 1. Career Direction: Open Editorial Hero + Organic Journey Path
                      Row(
                        children: [
                          Text(
                            'Arah Karier Aktif',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: AppColors.primaryInk,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () => _showTrackPicker(context),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.appState.isTrackLocked
                                        ? Icons.lock_outline_rounded
                                        : Icons.swap_horiz_rounded,
                                    size: 14,
                                    color: AppColors.primaryInk,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    widget.appState.isTrackLocked
                                        ? 'Terkonfirmasi'
                                        : 'Ganti bidang',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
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
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                      const SizedBox(height: 14),
                      VerujiOrganicJourneyPath(
                        completedCount: completedCount ~/ 2,
                      ),
                      const SizedBox(height: 28),

                      // 2. Learning Progress: Clean White Bordered Block
                      _ActiveModuleCard(
                        currentLevel: currentLevel,
                        completedCount: completedCount,
                        progressPercent: progressPercent,
                        trackSummary: track.summary,
                        onContinue: widget.onOpenLearn,
                      ),
                      const SizedBox(height: 28),

                      // 3. Next Relevant Activity: Daily Quest (menggunakan UtcDailyQuestEngine per lowongan)
                      Builder(
                        builder: (context) {
                          final dqEligibleApps =
                              widget.appState.dailyQuestEligibleApplications();
                          final activeDqApp = dqEligibleApps.length == 1
                              ? dqEligibleApps.first
                              : null;
                          final activeDqStatus = activeDqApp != null
                              ? widget.appState.dailyQuestAvailabilityFor(
                                  applicationId: activeDqApp.id,
                                )
                              : null;
                          final hasAnyDqUnlocked = dqEligibleApps.isNotEmpty;
                          final isAllDoneToday = hasAnyDqUnlocked &&
                              dqEligibleApps.every(
                                (app) => widget.appState
                                    .dailyQuestAvailabilityFor(
                                      applicationId: app.id,
                                    )
                                    .isCompletedToday,
                              );

                          return Container(
                            padding: const EdgeInsets.only(left: 16),
                            decoration: const BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: AppColors.primary,
                                  width: 2.5,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Aktivitas Berikutnya',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: AppColors.primaryInk,
                                            fontWeight: FontWeight.w500,
                                          ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      !hasAnyDqUnlocked
                                          ? 'Terkunci'
                                          : (isAllDoneToday
                                              ? 'Selesai hari ini'
                                              : '${activeDqStatus?.recommendedQuestionCount ?? 4} soal siap'),
                                      style:
                                          Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Daily Quest Hari Ini',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  !hasAnyDqUnlocked
                                      ? 'Selesaikan Tes Kompeten (nilai >= 90) dan Wawancara terlebih dahulu. Daily Quest terbuka saat pergantian hari pukul 00.00 UTC (07.00 WIB).'
                                      : (isAllDoneToday
                                          ? 'Daily Quest hari ini selesai. Reset berikutnya pukul 00.00 UTC (07.00 WIB).'
                                          : 'Latihan personal tanpa batas waktu · Reset setiap 00.00 UTC'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: (!hasAnyDqUnlocked || isAllDoneToday)
                                      ? null
                                      : () => _openDailyQuestFromHome(
                                            context,
                                            dqEligibleApps,
                                          ),
                                  child: Text(
                                    !hasAnyDqUnlocked
                                        ? 'Daily Quest Terkunci'
                                        : (isAllDoneToday
                                            ? 'Daily Quest Selesai'
                                            : 'Kerjakan Daily Quest'),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 32),

                      // 4. Career Preparation Status (Clean Typographic Ledger)
                      Text(
                        'Status Persiapan Karier',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AppColors.border),
                            bottom: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: Column(
                          children: [
                            _LedgerRow(
                              eyebrow: 'Peta 10 Level & Tes Kompetensi',
                              title:
                                  'Level $currentLevel siap · Nilai lulus ${LevelNode.passingScore}',
                              subtitle:
                                  '$completedCount dari 10 level lulus verifikasi',
                              badgeLabel: 'Siap',
                              linkLabel: 'Buka Peta & Tes Kompetensi',
                              onTap: widget.onOpenLevelMap,
                            ),
                            const Divider(),
                            _LedgerRow(
                              eyebrow: 'Analisis CV & Penilaian Karier',
                              title: widget.appState.latestRecommendation != null
                                  ? widget.appState.latestRecommendation!
                                      .sourceLabel
                                  : 'Unggah CV atau Tes Minat',
                              subtitle: widget.appState.uploadedCvName ??
                                  'Belum ada berkas CV diunggah',
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CvAnalysisScreen(
                                      appState: widget.appState,
                                    ),
                                  ),
                                );
                              },
                            ),
                            const Divider(),
                            _LedgerRow(
                              eyebrow: 'Wawancara Verbal AI',
                              title: widget.appState.interviewEligibleApplications
                                      .isNotEmpty
                                  ? 'Latihan Wawancara Berkamera'
                                  : 'Wawancara Terkunci',
                              subtitle: widget.appState
                                      .interviewEligibleApplications.isNotEmpty
                                  ? 'Evaluasi isi jawaban, kelancaran, & kontak mata'
                                  : 'Selesaikan Tes Kompeten (nilai minimal 90) untuk membuka wawancara',
                              onTap: () => _openInterviewFromHome(context),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openInterviewFromHome(BuildContext context) async {
    final eligible = widget.appState.interviewEligibleApplications;
    if (eligible.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selesaikan Tes Kompeten dengan nilai minimal 90 untuk membuka wawancara pada lowongan ini.',
          ),
        ),
      );
      return;
    }

    JobApplication? selected;
    if (eligible.length == 1) {
      selected = eligible.first;
    } else {
      selected = await showModalBottomSheet<JobApplication>(
        context: context,
        builder: (sheetCtx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pilih Lowongan untuk Wawancara',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                for (final app in eligible)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(app.position),
                    subtitle: Text(app.companyName),
                    onTap: () => Navigator.of(sheetCtx).pop(app),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (selected == null || !context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Wawancara Verbal')),
          body: InterviewScreen(
            appState: widget.appState,
            jobApplicationId: selected!.id,
          ),
        ),
      ),
    );
  }

  Future<void> _openDailyQuestFromHome(
    BuildContext context,
    List<JobApplication> eligibleApps,
  ) async {
    JobApplication? selected;
    if (eligibleApps.length == 1) {
      selected = eligibleApps.first;
    } else if (eligibleApps.length > 1) {
      selected = await showModalBottomSheet<JobApplication>(
        context: context,
        builder: (sheetCtx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pilih Lowongan untuk Daily Quest',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                for (final app in eligibleApps)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(app.position),
                    subtitle: Text(app.companyName),
                    onTap: () => Navigator.of(sheetCtx).pop(app),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (selected == null || !context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DailyQuestScreen(
          appState: widget.appState,
          applicationId: selected!.id,
        ),
      ),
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
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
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
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: track == widget.appState.selectedTrack
                            ? AppColors.softGreen
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: track == widget.appState.selectedTrack
                              ? AppColors.primary
                              : AppColors.border,
                          width: track == widget.appState.selectedTrack
                              ? 1.5
                              : 1.0,
                        ),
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
                              Icons.check_circle_rounded,
                              color: AppColors.primaryInk,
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

  Future<void> _showRuleAndMotionSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: widget.appState,
          builder: (context, _) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aturan belajar & tampilan',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Bidang dapat diganti selama progres masih 0%. Setelah mulai mengerjakan Level 1, bidang terkunci hingga 10 level selesai.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    const Divider(),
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
        Text(
          'Langkah pertama',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppColors.primaryInk,
                fontWeight: FontWeight.w500,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          'Mulai perjalanan\nkarier IT Anda.',
          style: Theme.of(context).textTheme.displaySmall,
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
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Progres perjalanan',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '0%',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          color: AppColors.primaryInk,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const VerujiGradientProgressBar(progress: 0),
              const SizedBox(height: 10),
              Text(
                'Selama progres masih 0%, bidang dapat diganti kapan saja sebelum mulai mengerjakan Level 1.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              VerujiGradientButton(
                label: 'Analisis CV & Tes Minat',
                onPressed: onOpenCvAnalysis,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onPickTrackManually,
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
        const VerujiLogoMark(size: 28, showContainer: false),
        const SizedBox(width: 6),
        Text(
          'VERUJI',
          style: AppTypography.brandWordmark(fontSize: 16),
        ),
        const Spacer(),
        VerujiCircleIconButton(
          icon: Icons.info_outline_rounded,
          tooltip: 'Informasi aturan belajar & kurangi gerakan',
          onPressed: onOpenSettings,
        ),
        const SizedBox(width: 8),
        VerujiCircleIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Notifikasi',
          showBadgeDot: hasNotification,
          onPressed: onOpenNotifications,
        ),
      ],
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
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
                    Text(
                      'Persiapan H-1 Wawancara',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.primaryInk,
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
              TextButton(
                onPressed: onSkip,
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.surfaceSubtle,
                  foregroundColor: AppColors.textSecondary,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: const StadiumBorder(),
                ),
                child: const Text('Lewati'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          VerujiGradientButton(
            label: 'Tinjau Materi & Latihan',
            minHeight: 48,
            onPressed: onReview,
          ),
        ],
      ),
    );
  }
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
        borderRadius: BorderRadius.circular(12),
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
                    Text(
                      'Level $currentLevel dari 10 · $completedCount selesai',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.primaryInk,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trackSummary,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$progressPercent%',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: AppColors.primaryInk,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          VerujiGradientProgressBar(progress: progressPercent / 100),
          const SizedBox(height: 10),
          Text(
            'Materi fondasi & evaluasi · Min. skor ${LevelNode.passingScore}.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          VerujiGradientButton(
            label: 'Lanjutkan Belajar',
            onPressed: onContinue,
          ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeLabel,
    this.linkLabel,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badgeLabel;
  final String? linkLabel;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          eyebrow,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                      if (badgeLabel != null)
                        VerujiStatusPill(label: badgeLabel!),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (linkLabel != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      linkLabel!,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: AppColors.primaryInk,
                            decoration: TextDecoration.underline,
                            decorationColor: AppColors.primaryInk,
                          ),
                    ),
                  ],
                ],
              ),
            ),
            if (linkLabel == null) ...[
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
