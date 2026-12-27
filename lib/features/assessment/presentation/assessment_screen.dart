import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/assessment/data/question_mock_data.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/assessment/presentation/assessment_result_screen.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/code_completion_field.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';

/// Layar Tes CBT polos dan minim animasi dengan pengawasan kamera on-device presisi:
/// - Deteksi wajah & pose kepala real-time (ML Kit) + timer anomali 3,0 detik
/// - Batas waktu per soal mengikuti tingkat kesulitan (Mudah/Sedang/Sulit)
/// - Deteksi pindah aplikasi (AppLifecycleState) & batas 3 peringatan -> nilai 0
class AssessmentScreen extends StatefulWidget {
  const AssessmentScreen({
    super.key,
    required this.appState,
    required this.levelNode,
  });

  final AppState appState;
  final LevelNode levelNode;

  @override
  State<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends State<AssessmentScreen>
    with WidgetsBindingObserver {
  static const int _maxViolations = 3;

  late final List<AssessmentQuestion> _questions;
  late final TextEditingController _answerController;
  late final CbtFaceProctoringController _proctoringController;

  int _currentIndex = 0;
  int _violationCount = 0;
  bool _isDialogOpen = false;
  bool _isFinished = false;
  Duration _remainingTime = Duration.zero;
  Duration _elapsedTime = Duration.zero;
  Timer? _questionTimer;
  String? _validationError;

  final List<QuestionAnswerRecord> _records = <QuestionAnswerRecord>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _questions = QuestionMockData.questionsFor(
      track: widget.appState.selectedTrack ?? CareerTrack.frontend,
      level: widget.levelNode.level,
      adaptiveDifficulty: widget.appState.adaptiveDifficulty,
    );
    _answerController = TextEditingController();
    _proctoringController = CbtFaceProctoringController(
      enableViolationTrigger: true,
      onViolationTriggered: (reason) => _handleViolation(reason: reason),
    )..initialize();
    _startQuestionTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _questionTimer?.cancel();
    _proctoringController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isFinished || _isDialogOpen) return;
    if (state == AppLifecycleState.paused) {
      _handleViolation(
        reason: 'Kamu terdeteksi keluar dari aplikasi saat tes berlangsung.',
      );
    }
  }

  void _startQuestionTimer() {
    _questionTimer?.cancel();
    final limitSeconds = _questions[_currentIndex].timeLimitSeconds;
    _remainingTime = Duration(seconds: limitSeconds);
    _elapsedTime = Duration.zero;

    _questionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      if (_remainingTime.inSeconds <= 1) {
        _remainingTime = Duration.zero;
        _elapsedTime = Duration(seconds: limitSeconds);
        _submitCurrentAnswer(timedOut: true);
        return;
      }
      setState(() {
        _remainingTime -= const Duration(seconds: 1);
        _elapsedTime += const Duration(seconds: 1);
      });
    });
  }

  Future<void> _handleViolation({required String reason}) async {
    if (_isFinished || _isDialogOpen || !mounted) return;
    _violationCount += 1;
    _proctoringController.pauseDetection();

    if (_violationCount < _maxViolations) {
      setState(() {});
      _isDialogOpen = true;
      final remaining = _maxViolations - _violationCount;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text('Peringatan $_violationCount dari $_maxViolations'),
            content: Text(
              '$reason\n\n'
              'Tetap menghadap kamera dan berada di dalam aplikasi. '
              'Tersisa $remaining peringatan sebelum tes otomatis ditutup dengan nilai 0.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Lanjutkan tes'),
              ),
            ],
          );
        },
      );
      _isDialogOpen = false;
      if (!_isFinished) {
        _proctoringController.resumeDetection();
      }
      return;
    }

    // Setelah 3 peringatan: tes otomatis ditutup dengan nilai 0.
    _isFinished = true;
    _questionTimer?.cancel();
    final terminatedResult = AssessmentResult(
      level: widget.levelNode.level,
      score: 0,
      passed: false,
      terminatedByViolation: true,
      records: List<QuestionAnswerRecord>.unmodifiable(_records),
      nextRecommendedDifficulty: widget.appState.adaptiveDifficulty,
    );
    widget.appState.recordAssessmentResult(terminatedResult);

    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => AssessmentResultScreen(
          appState: widget.appState,
          result: terminatedResult,
        ),
      ),
    );
  }

  QuestionDifficulty _computeNextDifficulty(int score) {
    final slowOrTimeoutCount =
        _records.where((r) => r.isSlow || r.timedOut).length;
    if (score >= 90 && slowOrTimeoutCount == 0) {
      return QuestionDifficulty.hard;
    }
    if (score >= 70) {
      return QuestionDifficulty.medium;
    }
    return QuestionDifficulty.easy;
  }

  Future<void> _submitCurrentAnswer({bool timedOut = false}) async {
    final answer = _answerController.text.trim();
    if (!timedOut && answer.isEmpty) {
      setState(() {
        _validationError = 'Tulis jawabanmu terlebih dahulu sebelum lanjut.';
      });
      return;
    }

    final question = _questions[_currentIndex];
    final normalized = answer.toLowerCase();
    final matchedKeyword = answer.isNotEmpty &&
        question.expectedKeywords.any(
          (keyword) => normalized.contains(keyword.toLowerCase()),
        );

    final isCorrect = answer.isNotEmpty &&
        (question.type == QuestionType.syntaxCompletion
            ? matchedKeyword
            : (matchedKeyword || answer.length >= 25));

    final isSlow = _elapsedTime.inSeconds > question.slowThresholdSeconds;

    _records.add(
      QuestionAnswerRecord(
        question: question,
        answer: answer,
        elapsed: _elapsedTime,
        isCorrect: isCorrect,
        isSlow: isSlow,
        timedOut: timedOut,
      ),
    );

    if (_currentIndex < _questions.length - 1) {
      setState(() {
        _currentIndex += 1;
        _validationError = null;
        _answerController.clear();
      });
      _startQuestionTimer();
      return;
    }

    // Selesai seluruh soal pada level ini.
    _isFinished = true;
    _questionTimer?.cancel();
    _proctoringController.pauseDetection();
    final correctCount = _records.where((r) => r.isCorrect).length;
    final score = ((correctCount / _records.length) * 100).round();
    final nextDifficulty = _computeNextDifficulty(score);

    final result = AssessmentResult(
      level: widget.levelNode.level,
      score: score,
      passed: score >= LevelNode.passingScore,
      terminatedByViolation: false,
      records: List<QuestionAnswerRecord>.unmodifiable(_records),
      nextRecommendedDifficulty: nextDifficulty,
    );

    widget.appState.recordAssessmentResult(result);

    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => AssessmentResultScreen(
          appState: widget.appState,
          result: result,
        ),
      ),
    );
  }

  Future<void> _reportCurrentQuestion(AssessmentQuestion question) async {
    widget.appState.reportQuestion(question.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Laporan soal dicatat untuk peninjauan kualitas soal AI.'),
      ),
    );
  }

  Future<bool> _confirmExit() async {
    _isDialogOpen = true;
    _proctoringController.pauseDetection();
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Keluar dari tes?'),
          content: const Text(
            'Jawaban pada sesi ini belum disimpan dan tes tidak akan dinilai.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Tetap di tes'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('Keluar'),
            ),
          ],
        );
      },
    );
    _isDialogOpen = false;
    if (leave != true && !_isFinished) {
      _proctoringController.resumeDetection();
    }
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final question = _questions[_currentIndex];
    final isLastQuestion = _currentIndex == _questions.length - 1;
    final isReported = widget.appState.isQuestionReported(question.id);
    final isLowTime = _remainingTime.inSeconds <= 15;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldLeave = await _confirmExit();
        if (shouldLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Keluar dari tes',
            onPressed: () async {
              final shouldLeave = await _confirmExit();
              if (shouldLeave && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
          title: Text(
            'Level ${widget.levelNode.level} · Soal ${_currentIndex + 1}/${_questions.length}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Row(
                children: [
                  Icon(
                    Icons.timer_outlined,
                    size: 17,
                    color: isLowTime ? AppColors.danger : AppColors.textPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    formatStopwatch(_remainingTime),
                    style: AppTypography.timer(
                      color:
                          isLowTime ? AppColors.danger : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              CbtLiveProctoringMonitor(
                controller: _proctoringController,
                violationCount: _violationCount,
                maxViolations: _maxViolations,
                onSimulateViolation: () => _handleViolation(
                  reason:
                      'Gerakan kepala/mata melebihi 3 detik atau terdeteksi anomali kamera.',
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${question.type.label} · ${question.difficulty.label} · ${question.topic}',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(color: AppColors.primary),
                            ),
                          ),
                          TextButton(
                            onPressed: isReported
                                ? null
                                : () => _reportCurrentQuestion(question),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              isReported ? 'Dilaporkan' : 'Lapor soal',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        question.prompt,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              height: 1.45,
                            ),
                      ),
                      const SizedBox(height: 18),
                      if (question.type == QuestionType.syntaxCompletion)
                        CodeCompletionField(
                          codeBefore: question.codeBefore ?? '',
                          codeAfter: question.codeAfter ?? '',
                          controller: _answerController,
                        )
                      else
                        TextField(
                          controller: _answerController,
                          minLines: 5,
                          maxLines: 9,
                          decoration: const InputDecoration(
                            hintText: 'Tulis jawaban esai Anda...',
                            alignLabelWithHint: true,
                          ),
                        ),
                      if (_validationError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _validationError!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        'Petunjuk: ${question.hint}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Batas waktu ${question.timeLimitSeconds} detik (${question.difficulty.label}). '
                        'Jawaban & waktu menentukan tingkat kesulitan berikutnya.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: const BoxDecoration(
                  color: AppColors.background,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => _submitCurrentAnswer(),
                    child: Text(
                      isLastQuestion ? 'Kirim Jawaban' : 'Simpan & Soal Berikutnya',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
