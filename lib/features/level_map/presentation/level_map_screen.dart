import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/features/assessment/presentation/competency_prep_screen.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/track_confirmation_screen.dart';
import 'package:langkah_karier/features/learn/presentation/material_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/level_map/presentation/widgets/level_node_tile.dart';
import 'package:langkah_karier/features/level_map/presentation/widgets/level_path_painter.dart';

class LevelMapScreen extends StatefulWidget {
  const LevelMapScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<LevelMapScreen> createState() => _LevelMapScreenState();
}

class _LevelMapScreenState extends State<LevelMapScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pathFillController;
  late final Animation<double> _pathFillAnimation;
  int _lastHandledRevision = 0;

  static const double _stepHeight = 118;
  static const double _topPadding = 44;
  static const double _bottomPadding = 128;

  @override
  void initState() {
    super.initState();
    _pathFillController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
    _pathFillAnimation = CurvedAnimation(
      parent: _pathFillController,
      curve: Curves.easeInOutCubic,
    );
    _lastHandledRevision = widget.appState.recentUnlockRevision;
    widget.appState.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.appState.removeListener(_onStateChanged);
    _pathFillController.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    final revision = widget.appState.recentUnlockRevision;
    if (revision != _lastHandledRevision) {
      _lastHandledRevision = revision;
      if (widget.appState.reduceMotion) {
        _pathFillController.value = 1.0;
      } else {
        _pathFillController
          ..value = 0.0
          ..forward();
      }
    }
  }

  Future<void> _openFinalCompetencySheet(BuildContext context) async {
    final targetApp = widget.appState.applications.isNotEmpty
        ? widget.appState.applications.first
        : null;
    final existingReq = targetApp?.requirementsSummary ?? '';
    final reqController = TextEditingController(text: existingReq);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tes Kompeten (8 Soal · 90 Menit)',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                '2 Mudah (10 mnt, bobot 10%) · 4 Sedang (30 mnt, bobot 30%) · 2 Sulit (50 mnt, bobot 60%). Passing grade 90 + bonus kecepatan per jawaban benar.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reqController,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText:
                      'Tempel atau tulis kriteria lowongan kerja target (mis. Flutter, REST API, state management, unit testing)...',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    final req = reqController.text.trim();
                    if (req.isEmpty) {
                      ScaffoldMessenger.of(sheetContext).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Masukkan kriteria lowongan kerja terlebih dahulu sebelum memulai Tes Kompeten.',
                          ),
                        ),
                      );
                      return;
                    }
                    Navigator.of(sheetContext).pop();
                    final levels = widget.appState.levels;
                    final node = levels.isNotEmpty
                        ? levels.last
                        : const LevelNode(
                            level: 6,
                            title: 'Tes Kompeten',
                            topicSummary: 'Kriteria Lowongan Kerja',
                            status: LevelStatus.unlocked,
                          );
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CompetencyPrepScreen(
                          appState: widget.appState,
                          levelNode: node,
                          isFinalCompetencyExam: true,
                          customJobRequirements: req,
                          jobApplicationId: targetApp?.id,
                          companyName: targetApp?.companyName,
                          position: targetApp?.position,
                        ),
                      ),
                    );
                  },
                  child: const Text('Lanjut Cek Perangkat & Mulai Ujian'),
                ),
              ),
            ],
          ),
        );
      },
    );
    reqController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final track = widget.appState.selectedTrack;
        if (track == null) {
          return SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 116),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: buildEditorialStaggerChildren([
                  Text(
                    'Peta 10 Level',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Pilih bidang karier terlebih dahulu agar peta 10 level dan soal kompetensimu dapat disiapkan.',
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
                                CvAnalysisScreen(appState: widget.appState),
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

        final levels = widget.appState.levels;
        final filledSegments = (widget.appState.unlockedLevel - 1).clamp(0, 9);

        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EditorialStaggerItem(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Peta 10 Level',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${track.fullName} · Nilai lulus ${LevelNode.passingScore}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                child: _FinalCompetencyGateCard(
                  unlocked: widget.appState.isFinalCompetencyUnlocked,
                  completedCount: widget.appState.completedLevelCount,
                  onStartFinalExam: () => _openFinalCompetencySheet(context),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final mapWidth = constraints.maxWidth;
                    final mapHeight =
                        _topPadding +
                        (levels.length - 1) * _stepHeight +
                        _bottomPadding;

                    final xFractions = <double>[
                      0.24,
                      0.76,
                      0.24,
                      0.76,
                      0.24,
                      0.76,
                      0.24,
                      0.76,
                      0.24,
                      0.24,
                    ];

                    final nodeCenters = List<Offset>.generate(levels.length, (
                      i,
                    ) {
                      final dx = mapWidth * xFractions[i];
                      final dy = mapHeight - _bottomPadding - (i * _stepHeight);
                      return Offset(dx, dy);
                    });

                    return SingleChildScrollView(
                      reverse: true,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: SizedBox(
                        width: mapWidth,
                        height: mapHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: AnimatedBuilder(
                                  animation: _pathFillAnimation,
                                  builder: (context, _) {
                                    return CustomPaint(
                                      isComplex: true,
                                      willChange:
                                          _pathFillController.isAnimating,
                                      painter: LevelPathPainter(
                                        nodeCenters: nodeCenters,
                                        filledSegments: filledSegments,
                                        activeFillProgress:
                                            widget.appState.reduceMotion
                                            ? 1.0
                                            : _pathFillAnimation.value,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            for (var i = 0; i < levels.length; i++)
                              _PositionedLevelTile(
                                center: nodeCenters[i],
                                mapWidth: mapWidth,
                                node: levels[i],
                                alignLabelRight: xFractions[i] <= 0.5,
                                onTap: () =>
                                    _handleLevelTap(context, levels[i]),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _handleLevelTap(BuildContext context, LevelNode node) async {
    if (node.status == LevelStatus.locked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Selesaikan Level ${node.level - 1} dengan nilai minimal '
            '${LevelNode.passingScore} untuk membuka Level ${node.level}.',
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
                  'Level ${node.level}: ${node.title}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  node.topicSummary,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                _RuleLine(
                  icon: Icons.edit_note,
                  text:
                      '${node.questionCount} soal esai & lengkapi sintaks (tanpa pilihan ganda).',
                ),
                const SizedBox(height: 8),
                const _RuleLine(
                  icon: Icons.timer_outlined,
                  text: 'Timer per soal mengikuti tingkat kesulitan (Mudah 60 dtk, Sedang 90 dtk, Sulit 120 dtk). Jawaban & waktu menentukan kesulitan berikutnya.',
                ),
                const SizedBox(height: 8),
                const _RuleLine(
                  icon: Icons.videocam_outlined,
                  text: 'Kamera & mikrofon wajib aktif dan tetap di aplikasi. Setelah 3 peringatan, tes ditutup dengan nilai 0.',
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      Navigator.of(sheetContext).pop();
                      await _startLevelAssessment(context, node);
                    },
                    child: Text('Mulai Level ${node.level}'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MaterialScreen(
                            appState: widget.appState,
                            levelNode: node,
                            openedFromLevelMap: true,
                          ),
                        ),
                      );
                    },
                    child: const Text('Baca Materi Fondasi Dulu'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _startLevelAssessment(
    BuildContext context,
    LevelNode node,
  ) async {
    final track = widget.appState.selectedTrack;
    if (track == null) return;

    if (!widget.appState.isTrackLocked) {
      final confirmed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => TrackConfirmationScreen(trackName: track.fullName),
        ),
      );
      if (confirmed != true || !context.mounted) return;
      widget.appState.lockTrackForAssessment();
    }

    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CompetencyPrepScreen(appState: widget.appState, levelNode: node),
      ),
    );
  }
}

class _PositionedLevelTile extends StatelessWidget {
  const _PositionedLevelTile({
    required this.center,
    required this.mapWidth,
    required this.node,
    required this.alignLabelRight,
    required this.onTap,
  });

  final Offset center;
  final double mapWidth;
  final LevelNode node;
  final bool alignLabelRight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const circleRadius = 29.0;
    return Positioned(
      top: center.dy - circleRadius - 8,
      left: alignLabelRight ? center.dx - circleRadius : null,
      right: alignLabelRight ? null : (mapWidth - center.dx - circleRadius),
      child: LevelNodeTile(
        node: node,
        alignLabelRight: alignLabelRight,
        onTap: onTap,
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.textPrimary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _FinalCompetencyGateCard extends StatelessWidget {
  const _FinalCompetencyGateCard({
    required this.unlocked,
    required this.completedCount,
    required this.onStartFinalExam,
  });

  final bool unlocked;
  final int completedCount;
  final VoidCallback onStartFinalExam;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: unlocked ? AppColors.softGreen : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: unlocked ? AppColors.primary : AppColors.border,
          width: unlocked ? 1.4 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                unlocked
                    ? Icons.workspace_premium_rounded
                    : Icons.lock_outline_rounded,
                size: 20,
                color: unlocked ? AppColors.primaryDark : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tes Kompeten (8 Soal · 90 Menit)',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: unlocked
                      ? AppColors.primaryDark
                      : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  unlocked ? 'Terbuka' : '$completedCount/6 Bab',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: unlocked ? Colors.white : AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            unlocked
                ? 'Minimal 6 bab tuntas (60%)! 2 Mudah (10 mnt) · 4 Sedang (30 mnt) · 2 Sulit (50 mnt) dengan passing grade 90. Bab 7–10 tetap bisa dilanjutkan kapan saja.'
                : 'Selesaikan minimal 6 bab (60%) untuk membuka Tes Kompeten (8 soal · 90 menit, passing grade 90). Pergantian bidang tetap menunggu 10/10 bab.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (unlocked) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onStartFinalExam,
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Mulai Tes Kompeten'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
