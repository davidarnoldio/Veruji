import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/assessment/presentation/assessment_result_screen.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/cv_analysis_screen.dart';
import 'package:langkah_karier/features/cv_analysis/presentation/track_confirmation_screen.dart';
import 'package:langkah_karier/features/learn/presentation/chapter_test_screen.dart';
import 'package:langkah_karier/features/learn/presentation/material_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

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
              for (var i = 0;
                  i < levels.length &&
                      i < (appState.unlockedLevel + 2).clamp(4, 10);
                  i++) ...[
                _ChapterTimelineRow(
                  index: i + 1,
                  title: levels[i].title,
                  statusText: levels[i].status == LevelStatus.completed
                      ? 'Bab ${i + 1} · Lulus (${levels[i].bestScore ?? 85})'
                      : (levels[i].status == LevelStatus.unlocked
                          ? 'Bab ${i + 1} · Siap Dipelajari'
                          : 'Bab ${i + 1} · Terkunci'),
                  isCompleted: levels[i].status == LevelStatus.completed,
                  isActive: levels[i].status == LevelStatus.unlocked,
                  isLocked: levels[i].status == LevelStatus.locked,
                  onReadMaterial: () async {
                    if (!appState.isTrackLocked) {
                      final confirmed = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => TrackConfirmationScreen(
                            trackName: track.fullName,
                          ),
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      appState.lockTrackForAssessment();
                    }
                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MaterialScreen(
                          appState: appState,
                          levelNode: levels[i],
                        ),
                      ),
                    );
                  },
                  onStartTest: () async {
                    if (!appState.isTrackLocked) {
                      final confirmed = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => TrackConfirmationScreen(
                            trackName: track.fullName,
                          ),
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      appState.lockTrackForAssessment();
                    }
                    if (!context.mounted) return;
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
              if (appState.attemptHistory.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'Riwayat Pengerjaan & Saran AI',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Ketuk salah satu riwayat untuk melihat rincian nilai dan saran perbaikan dari AI.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final attempt in appState.attemptHistory.take(8)) ...[
                  _AttemptHistoryCard(
                    attempt: attempt,
                    onTap: () => _showAttemptDetailSheet(context, attempt),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ]),
          ),
        );
      },
    );
  }

  void _showAttemptDetailSheet(
    BuildContext context,
    AssessmentAttemptHistory attempt,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          maxChildSize: 0.92,
          minChildSize: 0.45,
          builder: (_, controller) {
            return ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        attempt.modeLabel,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: attempt.pendingGrading
                            ? AppColors.surfaceSubtle
                            : (attempt.passed
                                ? AppColors.softGreen
                                : AppColors.dangerSoft),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        attempt.pendingGrading
                            ? 'Pending'
                            : 'Skor ${attempt.score}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: attempt.pendingGrading
                              ? AppColors.textPrimary
                              : (attempt.passed
                                  ? AppColors.primaryInk
                                  : AppColors.onDangerContainer),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  attempt.pendingGrading
                      ? 'Penilaian tertunda. Kamu dapat mencoba kembali tanpa mengulang tes.'
                      : (attempt.passed
                          ? 'Lulus · ${attempt.items.length} soal dievaluasi'
                          : 'Belum lulus · Pelajari saran perbaikan AI di bawah'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (attempt.pendingGrading &&
                    attempt.sessionId != null &&
                    attempt.sessionId!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _HistoryRetryGradingButton(
                    appState: appState,
                    attempt: attempt,
                  ),
                ],
                const SizedBox(height: 18),
                if (attempt.items.isEmpty)
                  const Text(
                    'Tidak ada rincian soal pada sesi ini.',
                    style: TextStyle(color: AppColors.textSecondary),
                  )
                else
                  for (var i = 0; i < attempt.items.length; i++) ...[
                    _AttemptFeedbackTile(
                      index: i + 1,
                      item: attempt.items[i],
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            );
          },
        );
      },
    );
  }
}

class _HistoryRetryGradingButton extends StatefulWidget {
  const _HistoryRetryGradingButton({
    required this.appState,
    required this.attempt,
  });

  final AppState appState;
  final AssessmentAttemptHistory attempt;

  @override
  State<_HistoryRetryGradingButton> createState() =>
      _HistoryRetryGradingButtonState();
}

class _HistoryRetryGradingButtonState extends State<_HistoryRetryGradingButton> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    final sessionId = widget.attempt.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;

    setState(() => _retrying = true);
    final recovery = await widget.appState.aiRepository.recoverSessionDetailed(
      sessionId,
      userId: widget.appState.userEmail,
    );
    final rawQs = (recovery.data?['questions'] as List<dynamic>? ?? const []);
    final questions = rawQs.isNotEmpty
        ? rawQs.map((item) {
            final map = item as Map<String, dynamic>;
            final diffRaw = (map['difficulty'] as String?) ?? 'medium';
            final diff = QuestionDifficulty.values
                    .where((d) => d.name == diffRaw)
                    .firstOrNull ??
                QuestionDifficulty.medium;
            return AssessmentQuestion(
              id: (map['id'] as String?) ?? 'q',
              topic: (map['topic'] as String?) ?? 'Umum',
              type: (map['type'] as String?) == 'syntaxCompletion'
                  ? QuestionType.syntaxCompletion
                  : QuestionType.essay,
              difficulty: diff,
              prompt: (map['prompt'] as String?) ?? '',
              hint: (map['hint'] as String?) ?? '',
              expectedKeywords: const <String>[],
            );
          }).toList(growable: false)
        : widget.attempt.items
            .asMap()
            .entries
            .map(
              (e) => AssessmentQuestion(
                id: '${sessionId}_q${e.key + 1}',
                topic: e.value.topic,
                type: QuestionType.essay,
                difficulty: QuestionDifficulty.medium,
                prompt: e.value.prompt,
                hint: '',
                expectedKeywords: const <String>[],
              ),
            )
            .toList(growable: false);

    final records = questions
        .asMap()
        .entries
        .map(
          (e) => QuestionAnswerRecord(
            question: e.value,
            answer: e.key < widget.attempt.items.length
                ? widget.attempt.items[e.key].userAnswer
                : '',
            elapsed: Duration.zero,
            isCorrect: false,
            isSlow: false,
            timedOut: false,
          ),
        )
        .toList(growable: false);

    final isCompetency = widget.attempt.jobApplicationId != null ||
        widget.attempt.modeLabel.toLowerCase().contains('kompeten');
    final retried = await widget.appState.aiRepository.gradeSession(
      session: GeneratedAssessmentSession(
        sessionId: sessionId,
        questions: questions,
        isFromAiBackend: true,
      ),
      records: records,
      level: widget.attempt.level,
      isFinalCompetencyExam: isCompetency,
      jobApplicationId: widget.attempt.jobApplicationId,
      companyName: widget.attempt.companyName,
      position: widget.attempt.position,
      requirementsSnapshot: widget.attempt.requirementsSnapshot,
    );

    if (!mounted) return;
    setState(() => _retrying = false);
    if (retried.pendingGrading) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            retried.pendingMessage ??
                'Penilaian masih tertunda. Coba lagi sebentar lagi.',
          ),
        ),
      );
      return;
    }

    await widget.appState.recordAssessmentResult(retried);
    if (!mounted) return;
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AssessmentResultScreen(
          appState: widget.appState,
          result: retried,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: _retrying ? null : _retry,
        child: Text(
          _retrying
              ? 'Penilaian sedang berlangsung...'
              : 'Coba Penilaian Kembali',
        ),
      ),
    );
  }
}

class _AttemptHistoryCard extends StatelessWidget {
  const _AttemptHistoryCard({
    required this.attempt,
    required this.onTap,
  });

  final AssessmentAttemptHistory attempt;
  final VoidCallback onTap;

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$d/$m · $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final wrongItems = attempt.wrongItems;
    final firstAdvice = wrongItems.isNotEmpty
        ? wrongItems.first.aiFeedback
        : (attempt.items.isNotEmpty ? attempt.items.first.aiFeedback : '');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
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
                        attempt.modeLabel,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_formatDate(attempt.completedAt)} · ${attempt.pendingGrading ? 'Menunggu Penilaian' : (attempt.passed ? 'Lulus' : 'Belum lulus')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: attempt.passed
                        ? AppColors.softGreen
                        : AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Nilai ${attempt.score}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: attempt.passed
                          ? AppColors.primaryInk
                          : AppColors.onDangerContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (firstAdvice.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: wrongItems.isNotEmpty
                      ? AppColors.dangerSoft.withValues(alpha: 0.42)
                      : AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  wrongItems.isNotEmpty
                      ? 'Saran AI: $firstAdvice'
                      : 'Catatan AI: $firstAdvice',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AttemptFeedbackTile extends StatelessWidget {
  const _AttemptFeedbackTile({
    required this.index,
    required this.item,
  });

  final int index;
  final AttemptQuestionFeedback item;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: item.isCorrect ? AppColors.border : AppColors.dangerSoft,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                item.isCorrect
                    ? Icons.check_circle_outline_rounded
                    : Icons.error_outline_rounded,
                size: 18,
                color:
                    item.isCorrect ? AppColors.primaryInk : AppColors.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Soal $index · ${item.topic}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                item.isCorrect ? 'Benar' : 'Salah',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color:
                      item.isCorrect ? AppColors.primaryInk : AppColors.danger,
                ),
              ),
            ],
          ),
          if (item.prompt.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.prompt,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          ],
          if (item.aiFeedback.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: item.isCorrect
                    ? AppColors.surfaceSubtle
                    : AppColors.dangerSoft.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.isCorrect ? 'Catatan AI' : 'Saran Perbaikan AI',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: item.isCorrect
                          ? AppColors.primaryInk
                          : AppColors.onDangerContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.aiFeedback,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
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
