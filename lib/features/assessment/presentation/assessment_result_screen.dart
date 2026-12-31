import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar Hasil Tes (`hasil_tes.png`), Tes Ditutup (`tes_ditutup.png`),
/// dan navigasi ke Layar Ajukan Banding (`banding.png`) sesuai Figma Veruji.
class AssessmentResultScreen extends StatelessWidget {
  const AssessmentResultScreen({
    super.key,
    required this.appState,
    required this.result,
  });

  final AppState appState;
  final AssessmentResult result;

  @override
  Widget build(BuildContext context) {
    final retrainTopics = result.retrainTopics;
    final String appBarTitle =
        result.terminatedByViolation ? 'Tes Ditutup' : 'Hasil Tes';
    final String subtitle;

    if (result.terminatedByViolation) {
      subtitle = 'Terdeteksi 3 kali pelanggaran pengawasan.';
    } else if (result.passed) {
      subtitle = result.level < 10
          ? 'Level ${result.level + 1} terbuka.'
          : 'Seluruh 10 level selesai (100%). Bidang dapat diganti kembali.';
    } else {
      subtitle =
          'Belum mencapai nilai lulus ${LevelNode.passingScore}. Ulangi setelah melatih topik yang perlu diperkuat.';
    }

    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final alreadyAppealed = appState.hasAppealedLevel(result.level);

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: Text(appBarTitle),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                Text(
                  'Skor ${result.score}',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                        fontSize: 32,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                if (result.terminatedByViolation)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: alreadyAppealed
                          ? null
                          : () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _AppealScreen(
                                    onSubmit: () {
                                      appState.submitViolationAppeal(
                                        result.level,
                                      );
                                    },
                                  ),
                                ),
                              );
                            },
                      child: Text(
                        alreadyAppealed
                            ? 'Banding Sudah Dikirim'
                            : 'Ajukan Banding',
                      ),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(
                                title: const Text('Wawancara Verbal'),
                              ),
                              body: InterviewScreen(appState: appState),
                            ),
                          ),
                        );
                      },
                      child: const Text('Lanjut Wawancara'),
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Kembali ke Beranda'),
                  ),
                ),
                if (!result.terminatedByViolation) ...[
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      'Penyesuaian adaptif berikutnya: ${result.nextRecommendedDifficulty.label} '
                      '(timer ${result.nextRecommendedDifficulty.timeLimitSeconds} dtk/soal)',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
                if (result.records.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Catatan waktu pengerjaan',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < result.records.length; i++) ...[
                    _RecordRow(index: i + 1, record: result.records[i]),
                    if (i != result.records.length - 1)
                      const SizedBox(height: 8),
                  ],
                ],
                if (retrainTopics.isNotEmpty &&
                    !result.terminatedByViolation) ...[
                  const SizedBox(height: 22),
                  Text(
                    'Topik untuk dilatih lagi',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: retrainTopics
                        .map(
                          (topic) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              topic,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AppealScreen extends StatefulWidget {
  const _AppealScreen({required this.onSubmit});

  final VoidCallback onSubmit;

  @override
  State<_AppealScreen> createState() => _AppealScreenState();
}

class _AppealScreenState extends State<_AppealScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Ajukan Banding')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            children: [
              TextField(
                controller: _controller,
                minLines: 6,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: 'Jelaskan kondisi Anda saat tes...',
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    widget.onSubmit();
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Banding berhasil dikirim untuk ditinjau.'),
                      ),
                    );
                  },
                  child: const Text('Kirim Banding'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.index,
    required this.record,
  });

  final int index;
  final QuestionAnswerRecord record;

  @override
  Widget build(BuildContext context) {
    final statusLabel = record.timedOut
        ? 'Habis waktu'
        : (!record.isCorrect
            ? 'Perlu diperbaiki'
            : (record.isSlow ? 'Tepat · Lambat' : 'Tepat'));

    final aiAdvice = (record.aiFeedback ?? '').trim().isNotEmpty
        ? record.aiFeedback!.trim()
        : (record.isCorrect
            ? null
            : 'Perlu penguatan pada topik ${record.question.topic}. Petunjuk: ${record.question.hint}');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: record.isCorrect ? AppColors.border : AppColors.dangerSoft,
        ),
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
                      'Soal $index · ${record.question.topic}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${record.question.difficulty.label} · ${record.question.type.label} · $statusLabel',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: record.isCorrect
                                ? AppColors.textSecondary
                                : AppColors.danger,
                          ),
                    ),
                  ],
                ),
              ),
              Text(
                formatStopwatch(record.elapsed),
                style: AppTypography.timer(),
              ),
            ],
          ),
          if (aiAdvice != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: record.isCorrect
                    ? AppColors.surfaceSubtle
                    : AppColors.dangerSoft.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.isCorrect ? 'Catatan AI' : 'Saran Perbaikan AI',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: record.isCorrect
                          ? AppColors.primaryInk
                          : AppColors.onDangerContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    aiAdvice,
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
