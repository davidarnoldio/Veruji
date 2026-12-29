import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/assessment/presentation/assessment_result_screen.dart';
import 'package:langkah_karier/features/assessment/presentation/widgets/code_completion_field.dart';
import 'package:langkah_karier/features/learn/data/module_material_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/cbt_audio_proctoring_monitor.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';

/// Layar Tes CBT polos dan minim animasi:
/// - Soal dibuat & dinilai secara adaptif oleh backend Gemini API (fallback lokal jika offline)
/// - Deteksi wajah & pose kepala real-time (ML Kit) + timer anomali 3,0 detik
/// - Batas waktu per soal mengikuti tingkat kesulitan (Mudah/Sedang/Sulit)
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

  GeneratedAssessmentSession? _session;
  bool _isLoadingQuestions = true;
  bool _isGrading = false;

  late final TextEditingController _answerController;
  late final CbtFaceProctoringController _proctoringController;
  late final CbtAudioProctoringMonitor _audioMonitor;

  int _currentIndex = 0;
  int _violationCount = 0;
  bool _hasReceivedObstructionAlert = false;
  bool _isDialogOpen = false;
  bool _isFinished = false;
  Duration _remainingTime = Duration.zero;
  Duration _elapsedTime = Duration.zero;
  Timer? _questionTimer;
  String? _validationError;
  double? _initialScreenWidth;
  double? _initialScreenHeight;

  final List<QuestionAnswerRecord> _records = <QuestionAnswerRecord>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _answerController = TextEditingController();
    _proctoringController = CbtFaceProctoringController(
      enableViolationTrigger: true,
      registeredProfile: widget.appState.registeredFaceProfile,
      onViolationTriggered: (reason) => _handleViolation(reason: reason),
      onCameraObstructedTriggered: _handleCameraObstructed,
    )..initialize();
    _audioMonitor = CbtAudioProctoringMonitor(
      onSuspiciousAudio: (reason) {
        if (!_isFinished && !_isDialogOpen && !_isLoadingQuestions) {
          _handleViolation(reason: reason);
        }
      },
    )..start();
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    final targetJob = widget.appState.applications.isNotEmpty
        ? widget.appState.applications.first.requirementsSummary
        : null;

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
      mode: 'tes_kompeten',
      adaptiveDifficulty: widget.appState.adaptiveDifficulty,
      retrainTopics: widget.appState.retrainTopics,
      targetJobRequirements: targetJob,
      moduleMaterialContext: materialContext,
    );

    if (!mounted) return;
    setState(() {
      _session = session;
      _isLoadingQuestions = false;
    });
    _startQuestionTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _questionTimer?.cancel();
    _audioMonitor.dispose();
    _proctoringController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isFinished || _isDialogOpen || _isLoadingQuestions) return;
    if (state == AppLifecycleState.paused) {
      _handleViolation(
        reason: 'Kamu terdeteksi keluar dari aplikasi saat tes berlangsung.',
      );
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (_isFinished || _isDialogOpen || _isLoadingQuestions) return;
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final view = views.first;
    final logicalSize = view.physicalSize / view.devicePixelRatio;
    _initialScreenWidth ??= logicalSize.width;
    _initialScreenHeight ??= logicalSize.height;

    final widthShrunk = logicalSize.width < _initialScreenWidth! * 0.78;
    // Abaikan penyusutan karena keyboard (viewInsets.bottom); cek tinggi penuh layar.
    final heightShrunk = logicalSize.height < _initialScreenHeight! * 0.78;
    if (widthShrunk || heightShrunk) {
      _handleViolation(
        reason:
            'Mode split-screen / layar terbagi terdeteksi saat ujian berlangsung.',
      );
    }
  }

  void _startQuestionTimer() {
    final questions = _session?.questions;
    if (questions == null || questions.isEmpty) return;

    _questionTimer?.cancel();
    final limitSeconds = questions[_currentIndex].timeLimitSeconds;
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

  /// Penanganan khusus kamera terhalang:
  /// - Deteksi pertama: tampilkan notifikasi alert mendesak agar segera membuka penghalang.
  /// - Jika masih terhalang / terulang: langsung hentikan ujian & gagalkan otomatis (nilai 0).
  Future<void> _handleCameraObstructed() async {
    if (_isFinished || _isDialogOpen || !mounted) return;
    _proctoringController.pauseDetection();

    if (!_hasReceivedObstructionAlert) {
      _hasReceivedObstructionAlert = true;
      _violationCount += 1;
      setState(() {});
      _isDialogOpen = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(
                  Icons.videocam_off_rounded,
                  color: AppColors.danger,
                  size: 22,
                ),
                SizedBox(width: 8),
                Expanded(child: Text('Kamera Terhalang!')),
              ],
            ),
            content: const Text(
              'Lensa kamera terdeteksi tertutup atau terlalu gelap.\n\n'
              'Segera buka penghalang kamera sekarang. Jika kamera masih terhalang, ujian otomatis dihentikan dan dinyatakan GAGAL (nilai 0).',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Saya Sudah Membuka Kamera'),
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

    // Masih terhalang -> otomatis gagal langsung (nilai 0)
    await _terminateExamFailed();
  }

  Future<void> _terminateExamFailed() async {
    _isFinished = true;
    _questionTimer?.cancel();
    await _audioMonitor.stop();
    await _proctoringController.releaseCamera();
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

    await _terminateExamFailed();
  }

  Future<void> _submitCurrentAnswer({bool timedOut = false}) async {
    final session = _session;
    if (session == null || _isGrading) return;
    final questions = session.questions;

    final answer = _answerController.text.trim();
    if (!timedOut && answer.isEmpty) {
      setState(() {
        _validationError = 'Tulis jawabanmu terlebih dahulu sebelum lanjut.';
      });
      return;
    }

    final question = questions[_currentIndex];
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

    if (_currentIndex < questions.length - 1) {
      setState(() {
        _currentIndex += 1;
        _validationError = null;
        _answerController.clear();
      });
      _startQuestionTimer();
      return;
    }

    _isFinished = true;
    _questionTimer?.cancel();
    _proctoringController.pauseDetection();
    setState(() => _isGrading = true);

    final result = await widget.appState.aiRepository.gradeSession(
      session: session,
      records: List<QuestionAnswerRecord>.unmodifiable(_records),
      level: widget.levelNode.level,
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
    unawaited(widget.appState.aiRepository.reportQuestion(question.id));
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
    if (_isLoadingQuestions || _session == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text('Level ${widget.levelNode.level}')),
        body: const SafeArea(child: AssessmentQuestionSkeleton()),
      );
    }

    final questions = _session!.questions;
    final question = questions[_currentIndex];
    final isLastQuestion = _currentIndex == questions.length - 1;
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
            'Level ${widget.levelNode.level} · Soal ${_currentIndex + 1}/${questions.length}',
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
                        'Batas waktu ${question.timeLimitSeconds} detik (${question.difficulty.label}) · '
                        'Soal adaptif aktif.',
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
                    onPressed: _isGrading ? null : () => _submitCurrentAnswer(),
                    child: Text(
                      _isGrading
                          ? 'Menilai jawaban...'
                          : (isLastQuestion
                              ? 'Kirim Jawaban'
                              : 'Simpan & Soal Berikutnya'),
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
