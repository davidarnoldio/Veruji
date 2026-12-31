import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/code_completion_field.dart';
import 'package:langkah_karier/features/learn/data/module_material_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar penuh Tes Bab — dinilai oleh AI (dengan saran perbaikan per soal),
/// otomatis membuka bab/level berikutnya saat lulus (>= 85), dan menyimpan
/// riwayat pengerjaan ke Cloud Firestore.
class ChapterTestScreen extends StatefulWidget {
  const ChapterTestScreen({
    super.key,
    required this.appState,
    required this.levelNode,
  });

  final AppState appState;
  final LevelNode levelNode;

  @override
  State<ChapterTestScreen> createState() => _ChapterTestScreenState();
}

class _ChapterTestScreenState extends State<ChapterTestScreen> {
  GeneratedAssessmentSession? _session;
  bool _isLoading = true;
  bool _isGrading = false;
  final TextEditingController _controller = TextEditingController();
  final List<QuestionAnswerRecord> _records = <QuestionAnswerRecord>[];
  DateTime _questionStartedAt = DateTime.now();
  int _index = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    final track = widget.appState.selectedTrack ?? CareerTrack.frontend;
    final materialContext = ModuleMaterialData.materialFor(
      track: track,
      level: widget.levelNode.level,
      fallbackTitle: widget.levelNode.title,
      fallbackSummary: widget.levelNode.topicSummary,
    ).toAiContext();

    final session = await widget.appState.aiRepository.generateSession(
      track: track,
      level: widget.levelNode.level,
      mode: 'tes_bab',
      adaptiveDifficulty: widget.appState.adaptiveDifficulty,
      retrainTopics: widget.appState.retrainTopics,
      moduleMaterialContext: materialContext,
    );
    if (!mounted) return;
    setState(() {
      _session = session;
      _isLoading = false;
      _questionStartedAt = DateTime.now();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final session = _session;
    final questions = session?.questions;
    if (session == null || questions == null || questions.isEmpty || _isGrading) {
      return;
    }

    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Tulis jawabanmu terlebih dahulu.');
      return;
    }

    final q = questions[_index];
    final elapsed = DateTime.now().difference(_questionStartedAt);
    final localMatch = q.expectedKeywords.isNotEmpty
        ? q.expectedKeywords
            .any((k) => text.toLowerCase().contains(k.toLowerCase()))
        : (q.type == QuestionType.essay && text.length >= 20);

    _records.add(
      QuestionAnswerRecord(
        question: q,
        answer: text,
        elapsed: elapsed,
        isCorrect: localMatch,
        isSlow: elapsed.inSeconds > q.slowThresholdSeconds,
      ),
    );

    if (_index < questions.length - 1) {
      setState(() {
        _index += 1;
        _error = null;
        _controller.clear();
        _questionStartedAt = DateTime.now();
      });
      return;
    }

    setState(() {
      _isGrading = true;
      _error = null;
    });

    final result = await widget.appState.aiRepository.gradeSession(
      session: session,
      records: _records,
      level: widget.levelNode.level,
    );

    if (!mounted) return;
    // Simpan skor, buka Bab/Level berikutnya otomatis jika lulus (>= 85),
    // dan catat riwayat + saran AI ke Firestore.
    widget.appState.recordAssessmentResult(
      result,
      modeLabel: 'Tes Bab ${widget.levelNode.level}',
    );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ChapterResultScreen(
          chapterNumber: widget.levelNode.level,
          result: result,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading || _session == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text('Tes Bab ${widget.levelNode.level}')),
        body: const SafeArea(child: AssessmentQuestionSkeleton()),
      );
    }

    final questions = _session!.questions;
    final question = questions[_index];
    final isLast = _index == questions.length - 1;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Tes Bab ${widget.levelNode.level} · ${_index + 1}/${questions.length}',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(
              '${question.type.label} · ${question.topic}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryInk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              question.prompt,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 18),
            if (question.type == QuestionType.syntaxCompletion)
              CodeCompletionField(
                codeBefore: question.codeBefore ?? '',
                codeAfter: question.codeAfter ?? '',
                controller: _controller,
              )
            else
              TextField(
                controller: _controller,
                minLines: 5,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: 'Tulis jawaban esai Anda...',
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 13, color: AppColors.danger),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _isGrading ? null : _submit,
                child: _isGrading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.onPrimary,
                        ),
                      )
                    : Text(isLast ? 'Kirim & Nilai Jawaban' : 'Soal Berikutnya'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChapterResultScreen extends StatelessWidget {
  const ChapterResultScreen({
    super.key,
    required this.chapterNumber,
    required this.result,
  });

  final int chapterNumber;
  final AssessmentResult result;

  @override
  Widget build(BuildContext context) {
    final passed = result.passed;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Hasil Bab $chapterNumber')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(
              'Skor ${result.score}',
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontSize: 32,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              passed
                  ? (chapterNumber < 10
                      ? 'Bab $chapterNumber lulus (minimal ${LevelNode.passingScore}). Bab ${chapterNumber + 1} kini sudah terbuka!'
                      : 'Selamat! Seluruh 10 bab telah selesai.')
                  : 'Belum mencapai skor minimal ${LevelNode.passingScore}. Pelajari saran AI di bawah lalu coba lagi dengan soal baru.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Kembali ke Belajar'),
              ),
            ),
            if (result.records.isNotEmpty) ...[
              const SizedBox(height: 26),
              Text(
                'Evaluasi & Saran AI',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < result.records.length; i++) ...[
                _ChapterFeedbackCard(
                  index: i + 1,
                  record: result.records[i],
                ),
                if (i != result.records.length - 1) const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChapterFeedbackCard extends StatelessWidget {
  const _ChapterFeedbackCard({
    required this.index,
    required this.record,
  });

  final int index;
  final QuestionAnswerRecord record;

  @override
  Widget build(BuildContext context) {
    final feedbackText = (record.aiFeedback ?? '').trim().isNotEmpty
        ? record.aiFeedback!.trim()
        : (record.isCorrect
            ? 'Jawaban sudah sesuai dengan konsep ${record.question.topic}.'
            : 'Perlu penguatan pada topik ${record.question.topic}. Petunjuk: ${record.question.hint}');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: record.isCorrect ? AppColors.border : AppColors.dangerSoft,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                record.isCorrect
                    ? Icons.check_circle_outline_rounded
                    : Icons.error_outline_rounded,
                size: 18,
                color:
                    record.isCorrect ? AppColors.primaryInk : AppColors.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Soal $index · ${record.question.topic}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                record.isCorrect ? 'Benar' : 'Perlu Perbaikan',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: record.isCorrect
                      ? AppColors.primaryInk
                      : AppColors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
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
                  feedbackText,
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
      ),
    );
  }
}
