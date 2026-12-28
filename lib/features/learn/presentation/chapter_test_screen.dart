import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/code_completion_field.dart';
import 'package:langkah_karier/features/learn/data/module_material_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar penuh Tes Bab (`tes_bab.png`) & Hasil Bab (`hasil_bab.png`).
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
  final TextEditingController _controller = TextEditingController();
  int _index = 0;
  int _correctCount = 0;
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
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final questions = _session?.questions;
    if (questions == null || questions.isEmpty) return;

    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Tulis jawabanmu terlebih dahulu.');
      return;
    }

    final q = questions[_index];
    final matched = q.expectedKeywords.any(
      (k) => text.toLowerCase().contains(k.toLowerCase()),
    );
    if (matched || (q.type == QuestionType.essay && text.length >= 20)) {
      _correctCount += 1;
    }

    if (_index < questions.length - 1) {
      setState(() {
        _index += 1;
        _error = null;
        _controller.clear();
      });
      return;
    }

    final score = ((_correctCount / questions.length) * 100).round();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ChapterResultScreen(
          chapterNumber: widget.levelNode.level,
          score: score,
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
                color: AppColors.primary,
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
                onPressed: _submit,
                child: Text(isLast ? 'Kirim Jawaban' : 'Soal Berikutnya'),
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
    required this.score,
  });

  final int chapterNumber;
  final int score;

  @override
  Widget build(BuildContext context) {
    final passed = score >= LevelNode.passingScore;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Hasil Bab $chapterNumber')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Skor $score',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontSize: 32,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                passed
                    ? 'Bab $chapterNumber lulus (minimal ${LevelNode.passingScore}). Anda siap melanjutkan ke bab berikutnya.'
                    : 'Belum mencapai skor minimal ${LevelNode.passingScore}. Soal akan berganti otomatis pada percobaan berikutnya.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Kembali ke Belajar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
