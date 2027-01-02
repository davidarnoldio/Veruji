import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/web_proctor_bridge.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _InterviewAnswerEntry {
  const _InterviewAnswerEntry({
    required this.question,
    required this.transcript,
    required this.duration,
  });

  final String question;
  final String transcript;
  final Duration duration;
}

/// Wawancara Verbal 5 soal acak sesuai bidang & job requirements lowongan:
/// - Tanpa batas waktu hitung mundur; durasi menjawab tiap soal dicatat (stopwatch)
/// - Kamera depan aktif + pencocokan wajah terdaftar + pengawasan mata tidak boleh kemana-mana
/// - Transkrip suara otomatis yang peka (Android/iOS `speech_to_text` + Web Speech API)
class InterviewScreen extends StatefulWidget {
  const InterviewScreen({
    super.key,
    required this.appState,
    this.jobApplicationId,
  });

  final AppState appState;
  final String? jobApplicationId;

  @override
  State<InterviewScreen> createState() => _InterviewScreenState();
}

class _InterviewScreenState extends State<InterviewScreen> {
  static const int _totalQuestions = 5;
  static const List<int> _stageMaxDurationSeconds = <int>[
    120, // Q1: Self Introduction (2 menit)
    180, // Q2: Behavioral Interview (3 menit)
    300, // Q3: Technical Interview (5 menit)
    300, // Q4: Problem Solving (5 menit)
    300, // Q5: Adaptive Follow-Up (5 menit)
  ];
  static const List<String> _stageLabels = <String>[
    'Self Introduction (maks. 2 mnt)',
    'Behavioral Interview (maks. 3 mnt)',
    'Technical Interview (maks. 5 mnt)',
    'Problem Solving (maks. 5 mnt)',
    'Adaptive Follow-Up (maks. 5 mnt)',
  ];

  late final CbtFaceProctoringController _proctoringController;
  final SpeechToText _speech = SpeechToText();

  List<String> _questions = const <String>[];
  int _currentIndex = 0;
  final List<_InterviewAnswerEntry> _completedAnswers =
      <_InterviewAnswerEntry>[];

  bool _speechAvailable = false;
  String? _resolvedLocaleId;
  static const int _maxWarnings = 3;

  bool _isRecording = false;
  bool _isTerminated = false;
  bool _isEvaluating = false;
  bool _isDialogOpen = false;
  bool _hasReceivedObstructionAlert = false;
  int _gazeWarningCount = 0;

  String _finalTranscript = '';
  String _partialTranscript = '';
  String? _speechNotice;
  String? _liveGazeWarning;
  double _soundLevel = 0.0;

  Duration _answerElapsed = Duration.zero;
  Timer? _stopwatchTimer;
  Timer? _webSpeechPollTimer;
  Timer? _restartListenTimer;

  int _totalFocusFrames = 0;
  int _focusedFrames = 0;

  bool get _supportsLiveCamera =>
      kIsWeb || Platform.isAndroid || Platform.isIOS;

  String get _combinedTranscript {
    final parts = <String>[
      if (_finalTranscript.trim().isNotEmpty) _finalTranscript.trim(),
      if (_partialTranscript.trim().isNotEmpty) _partialTranscript.trim(),
    ];
    return parts.join(' ').trim();
  }

  bool _isEligible = false;
  String? _interviewSessionId;
  bool _isStartingSession = false;
  bool _isSubmittingStage = false;

  @override
  void initState() {
    super.initState();
    _isEligible = widget.appState.isInterviewUnlockedForApplication(
      widget.jobApplicationId,
    );
    _proctoringController = CbtFaceProctoringController(
      enableViolationTrigger: true,
      registeredProfile: widget.appState.registeredFaceProfile,
      onViolationTriggered: _handleGazeOrIdentityViolation,
      onCameraObstructedTriggered: _handleCameraObstructed,
    );
    if (!_isEligible) {
      return;
    }
    _prepareOrderedCategoryQuestions();
    _startServerInterviewSession();
    _proctoringController.addListener(_onCameraTelemetry);
    _proctoringController.initialize();
    if (!kIsWeb) {
      _initNativeSpeech();
    } else {
      _speechAvailable = true;
    }
  }

  /// SEC-008: Memulai sesi wawancara 5 tahap yang dikelola server.
  Future<void> _startServerInterviewSession() async {
    final appId = widget.jobApplicationId;
    if (appId == null || appId.isEmpty) return;
    final track = widget.appState.selectedTrack ?? CareerTrack.frontend;
    if (_isStartingSession || _interviewSessionId != null) return;
    _isStartingSession = true;
    try {
      final session = await widget.appState.aiRepository.startInterviewSession(
        jobApplicationId: appId,
        track: track,
      );
      if (mounted && session != null) {
        setState(() {
          _interviewSessionId = session.sessionId;
          _questions = List<String>.of(session.questions);
        });
      }
    } finally {
      _isStartingSession = false;
    }
  }

  /// Menjamin urutan 5 kategori wawancara sesuai spesifikasi:
  /// Q1 Self Introduction (2m), Q2 Behavioral (3m), Q3 Technical (5m),
  /// Q4 Problem Solving dari kelemahan Tes Kompeten (5m), Q5 Adaptive Follow-up (5m).
  void _prepareOrderedCategoryQuestions() {
    final track = widget.appState.selectedTrack ?? CareerTrack.frontend;
    final targetApp =
        widget.appState.applicationById(widget.jobApplicationId);
    final roleLabel = targetApp?.position.isNotEmpty == true
        ? targetApp!.position
        : track.fullName;
    final companyLabel = targetApp?.companyName.isNotEmpty == true
        ? ' di ${targetApp!.companyName}'
        : '';
    final reqSummary = targetApp?.requirementsSummary.trim() ?? '';
    final weakTopics = widget.appState.attemptHistory
        .where((a) => a.jobApplicationId == widget.jobApplicationId)
        .expand((a) => a.wrongItems.map((w) => w.topic))
        .toSet()
        .toList();

    final q1SelfIntro =
        'Perkenalkan diri Anda, latar belakang, pengalaman relevan, dan motivasi Anda melamar posisi $roleLabel$companyLabel.';
    final q2Behavioral =
        'Ceritakan pengalaman nyata saat Anda menghadapi konflik atau tenggat ketat dalam tim. Bagaimana Anda mengambil keputusan dan menjaga tanggung jawab hingga tuntas?';
    final q3Technical = reqSummary.isNotEmpty
        ? 'Untuk posisi $roleLabel$companyLabel dengan persyaratan "$reqSummary", jelaskan arsitektur atau implementasi teknis yang paling Anda kuasai beserta trade-off-nya.'
        : 'Jelaskan konsep teknis paling penting pada bidang ${track.fullName} yang Anda terapkan dalam proyek nyata beserta alasan pemilihannya.';
    final q4ProblemSolving = weakTopics.isNotEmpty
        ? 'Berdasarkan hasil Tes Kompeten sebelumnya pada topik ${weakTopics.take(2).join(" & ")}, uraikan langkah sistematis Anda menyelesaikan studi kasus produksi nyata yang melibatkan topik tersebut.'
        : 'Bayangkan fitur utama untuk posisi $roleLabel$companyLabel mengalami penurunan performa drastis di produksi. Bagaimana langkah analisis dan penyelesaian masalah Anda dari awal hingga tuntas?';
    const q5FollowUpPlaceholder =
        'Pertanyaan lanjutan adaptif akan disusun otomatis berdasarkan jawaban Anda pada sesi sebelumnya.';

    _questions = <String>[
      q1SelfIntro,
      q2Behavioral,
      q3Technical,
      q4ProblemSolving,
      q5FollowUpPlaceholder,
    ];
    _currentIndex = 0;
    _completedAnswers.clear();
    _answerElapsed = Duration.zero;
    _finalTranscript = '';
    _partialTranscript = '';
    _gazeWarningCount = 0;
    _totalFocusFrames = 0;
    _focusedFrames = 0;
  }

  Future<void> _initNativeSpeech() async {
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (_isRecording &&
              (status == 'done' || status == 'notListening')) {
            _restartListenTimer?.cancel();
            _restartListenTimer = Timer(const Duration(milliseconds: 240), () {
              if (mounted && _isRecording) {
                _startNativeListen();
              }
            });
          }
        },
        onError: (err) {
          if (!mounted) return;
          if (_isRecording) {
            _restartListenTimer?.cancel();
            _restartListenTimer = Timer(const Duration(milliseconds: 450), () {
              if (mounted && _isRecording) {
                _startNativeListen();
              }
            });
          }
        },
      );

      String? localeId;
      if (available) {
        try {
          final locales = await _speech.locales();
          final idLocale = locales
              .where((l) => l.localeId.toLowerCase().startsWith('id'))
              .firstOrNull;
          localeId = idLocale?.localeId;
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _speechAvailable = available;
          _resolvedLocaleId = localeId;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _speechAvailable = false);
      }
    }
  }

  void _onCameraTelemetry() {
    if (!mounted) return;
    final t = _proctoringController.telemetry;

    if (t.hasAnomaly) {
      if (_liveGazeWarning != t.anomalyReason) {
        setState(() => _liveGazeWarning = t.anomalyReason);
      }
    } else if (_liveGazeWarning != null) {
      setState(() => _liveGazeWarning = null);
    }

    if (_isRecording && _proctoringController.isCameraReady) {
      _totalFocusFrames += 1;
      if (!t.hasAnomaly && t.faceCount == 1 && t.eyesOpen) {
        _focusedFrames += 1;
      }
    }
  }

  Future<void> _handleGazeOrIdentityViolation(String reason) async {
    // Pengawasan & perhitungan peringatan aktif sepanjang sesi wawancara
    // (termasuk sebelum user mulai berbicara) untuk mencegah kecurangan.
    if (_isTerminated || _isEvaluating || _isDialogOpen || !mounted) {
      return;
    }
    _gazeWarningCount += 1;
    _proctoringController.pauseDetection();
    _isDialogOpen = true;

    if (_gazeWarningCount > _maxWarnings) {
      _isTerminated = true;
      await _stopRecording(
        reason: 'Wawancara ditutup otomatis karena melewati batas 3 peringatan.',
      );
      await _proctoringController.releaseCamera();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Wawancara Ditutup Otomatis'),
          content: Text(
            '$reason\n\n'
            'Kamu telah melewati batas maksimal $_maxWarnings peringatan pengawasan. '
            'Sesi wawancara otomatis ditutup dan kamu harus mengulang wawancara dari awal.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Ulangi Wawancara'),
            ),
          ],
        ),
      );
      _isDialogOpen = false;
      if (mounted) {
        Navigator.of(context).maybePop();
      }
      return;
    }

    final remaining = _maxWarnings - _gazeWarningCount;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('Peringatan $_gazeWarningCount dari $_maxWarnings'),
        content: Text(
          '$reason\n\n'
          'Tatap lurus ke kamera dan pastikan wajah sesuai akun terdaftar. '
          '${remaining > 0 ? 'Sisa toleransi: $remaining peringatan lagi.' : 'Pelanggaran berikutnya akan menutup wawancara secara otomatis.'}',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Mengerti & Lanjutkan'),
          ),
        ],
      ),
    );
    _isDialogOpen = false;
    if (mounted && !_isTerminated) _proctoringController.resumeDetection();
  }

  Future<void> _handleCameraObstructed() async {
    if (_isDialogOpen || !mounted) return;
    _proctoringController.pauseDetection();

    if (!_hasReceivedObstructionAlert) {
      _hasReceivedObstructionAlert = true;
      _isDialogOpen = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Kamera Terhalang!'),
          content: const Text(
            'Lensa kamera terdeteksi tertutup. Segera buka penghalang kamera. Jika tetap terhalang, sesi wawancara otomatis dihentikan.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Saya Sudah Membuka Kamera'),
            ),
          ],
        ),
      );
      _isDialogOpen = false;
      if (mounted) _proctoringController.resumeDetection();
      return;
    }

    await _stopRecording(
      reason: 'Wawancara dihentikan karena kamera tetap terhalang.',
    );
  }

  @override
  void dispose() {
    _stopwatchTimer?.cancel();
    _webSpeechPollTimer?.cancel();
    _restartListenTimer?.cancel();
    _proctoringController.removeListener(_onCameraTelemetry);
    _proctoringController.dispose();
    if (kIsWeb) {
      WebProctorBridge.stopSpeech();
    } else {
      _speech.stop();
    }
    super.dispose();
  }

  Future<void> _startNativeListen() async {
    if (!_speechAvailable || !_isRecording) return;
    try {
      await _speech.listen(
        localeId: _resolvedLocaleId,
        listenFor: const Duration(minutes: 5),
        pauseFor: const Duration(seconds: 6),
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
          autoPunctuation: true,
        ),
        onSoundLevelChange: (level) {
          if (!mounted || !_isRecording) return;
          setState(() {
            _soundLevel = ((level + 2) / 12).clamp(0.0, 1.0);
          });
        },
        onResult: (result) {
          if (!mounted) return;
          setState(() {
            _speechNotice = null;
            if (result.finalResult) {
              final spoken = result.recognizedWords.trim();
              if (spoken.isNotEmpty) {
                _finalTranscript = _finalTranscript.isEmpty
                    ? spoken
                    : '$_finalTranscript $spoken';
              }
              _partialTranscript = '';
            } else {
              _partialTranscript = result.recognizedWords;
            }
          });
        },
      );
    } catch (_) {}
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      await _stopRecording();
      return;
    }

    if (widget.jobApplicationId?.isNotEmpty == true &&
        _interviewSessionId == null) {
      await _startServerInterviewSession();
      if (!mounted) return;
      if (_interviewSessionId == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Sesi wawancara belum siap. Silakan coba lagi.'),
        ));
        return;
      }
    }

    final t = _proctoringController.telemetry;
    if (_supportsLiveCamera && !_proctoringController.isCameraReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Kamera wajib aktif terlebih dahulu sebelum memulai wawancara.',
          ),
        ),
      );
      return;
    }
    if (_proctoringController.isCameraReady &&
        (t.faceCount != 1 || t.isCameraObstructed)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pastikan kamera tidak terhalang dan tepat 1 wajah menghadap lurus.',
          ),
        ),
      );
      return;
    }
    if (t.identityMismatch) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Wajah tidak cocok dengan akun terdaftar saat pendaftaran awal.',
          ),
        ),
      );
      return;
    }

    if (!kIsWeb && !_speechAvailable) {
      await _initNativeSpeech();
    }

    String? webSpeechErr;
    if (kIsWeb) {
      webSpeechErr = WebProctorBridge.startSpeech();
    }

    setState(() {
      _isRecording = true;
      _soundLevel = 0.0;
      _speechNotice = webSpeechErr ??
          'Mendengarkan suara Anda secara langsung (tanpa batas waktu)...';
    });

    _stopwatchTimer?.cancel();
    _stopwatchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _answerElapsed += const Duration(seconds: 1);
      });
    });

    if (kIsWeb) {
      _webSpeechPollTimer?.cancel();
      _webSpeechPollTimer = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) {
          if (!mounted || !_isRecording) return;
          final data = WebProctorBridge.pollSpeech();
          if (data == null) return;
          final f = (data['finalText'] as String?) ?? '';
          final p = (data['interimText'] as String?) ?? '';
          setState(() {
            _finalTranscript = f;
            _partialTranscript = p;
            _soundLevel = p.isNotEmpty ? 0.75 : 0.25;
            if (f.isNotEmpty || p.isNotEmpty) _speechNotice = null;
          });
        },
      );
    } else if (_speechAvailable) {
      await _startNativeListen();
    }
  }

  Future<void> _stopRecording({String? reason}) async {
    _stopwatchTimer?.cancel();
    _webSpeechPollTimer?.cancel();
    _restartListenTimer?.cancel();

    if (kIsWeb) {
      WebProctorBridge.stopSpeech();
    } else {
      try {
        await _speech.stop();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      if (_partialTranscript.trim().isNotEmpty) {
        _finalTranscript = _finalTranscript.isEmpty
            ? _partialTranscript.trim()
            : '$_finalTranscript ${_partialTranscript.trim()}';
        _partialTranscript = '';
      }
      _isRecording = false;
      _soundLevel = 0.0;
      _speechNotice = reason;
    });
  }

  Future<void> _saveCurrentAndNext(CareerTrack track) async {
    if (_isSubmittingStage) return;
    setState(() => _isSubmittingStage = true);
    try {
      await _submitCurrentAndNext(track);
    } finally {
      if (mounted) setState(() => _isSubmittingStage = false);
    }
  }

  Future<void> _submitCurrentAndNext(CareerTrack track) async {
    if (_isRecording) {
      await _stopRecording();
    }

    final text = _combinedTranscript;
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Jawab soal secara lisan terlebih dahulu dengan menekan Mulai Menjawab.',
          ),
        ),
      );
      return;
    }

    final official = widget.jobApplicationId?.isNotEmpty == true;
    final sid = _interviewSessionId;
    if (official) {
      if (sid == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Sesi wawancara belum siap. Silakan coba lagi.'),
        ));
        return;
      }
      final saved = await widget.appState.aiRepository.submitInterviewStage(
        interviewSessionId: sid,
        stageIndex: _currentIndex,
        question: _questions[_currentIndex],
        transcript: text,
      );
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Jawaban belum tersimpan. Silakan coba lagi.'),
        ));
        return;
      }
    }

    final answer = _InterviewAnswerEntry(
      question: _questions[_currentIndex],
      transcript: text,
      duration: _answerElapsed,
    );
    if (_completedAnswers.length == _currentIndex) {
      _completedAnswers.add(answer);
    } else if (_completedAnswers.length > _currentIndex) {
      _completedAnswers[_currentIndex] = answer;
    }

    if (_currentIndex < _questions.length - 1) {
      final nextIndex = _currentIndex + 1;
      // Sebelum Pertanyaan 5 (Adaptive Follow-Up), hasilkan pertanyaan dinamis
      // berdasarkan jawaban kandidat pada pertanyaan 1-4.
      if (nextIndex == _totalQuestions - 1) {
        final targetApp =
            widget.appState.applicationById(widget.jobApplicationId) ??
                (widget.appState.applications.isNotEmpty
                    ? widget.appState.applications.first
                    : null);
        final dynamicFollowUp = await widget.appState.aiRepository
            .generateAdaptiveFollowUpQuestion(
          track: track,
          companyName: targetApp?.companyName,
          position: targetApp?.position,
          targetJobRequirements: targetApp?.requirementsSummary,
          jobApplicationId: widget.jobApplicationId,
          interviewSessionId: _interviewSessionId,
          previousAnswers: _completedAnswers
              .asMap()
              .entries
              .map(
                (e) => {
                  'stage': _stageLabels[e.key],
                  'question': e.value.question,
                  'transcript': e.value.transcript,
                },
              )
              .toList(),
        );
        if (!mounted) return;
        if (dynamicFollowUp != null && dynamicFollowUp.isNotEmpty) {
          _questions[nextIndex] = dynamicFollowUp;
        } else if (official) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Pertanyaan lanjutan belum siap. Silakan coba lagi.'),
          ));
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _currentIndex = nextIndex;
        _answerElapsed = Duration.zero;
        _finalTranscript = '';
        _partialTranscript = '';
        _speechNotice = null;
      });
      return;
    }

    // Semua 5 soal terjawab -> nilai keseluruhan sesi wawancara berdasarkan data aktual!
    // Jika kamera tidak merekam frame aktual, kirim null (JANGAN pakai skor buatan).
    final int? cameraFocusPercent = _totalFocusFrames > 0
        ? (((_focusedFrames / _totalFocusFrames) * 100) -
                (_gazeWarningCount * 6))
            .round()
            .clamp(0, 100)
        : null;

    final totalDurationSeconds = _completedAnswers.fold<int>(
      0,
      (sum, entry) => sum + entry.duration.inSeconds,
    );

    final combinedPrompt = _completedAnswers
        .asMap()
        .entries
        .map((e) => 'Soal ${e.key + 1} (${_stageLabels[e.key]}): ${e.value.question}')
        .join('\n');
    final combinedResponse = _completedAnswers
        .asMap()
        .entries
        .map(
          (e) =>
              'Jawaban ${e.key + 1} (${formatStopwatch(e.value.duration)} / maks ${_stageMaxDurationSeconds[e.key]} dtk): ${e.value.transcript}',
        )
        .join('\n\n');

    setState(() => _isEvaluating = true);
    final evaluation = await widget.appState.aiRepository.evaluateInterview(
      track: track,
      question: combinedPrompt,
      transcript: combinedResponse,
      cameraFocusPercent: cameraFocusPercent,
      totalDurationSeconds: totalDurationSeconds,
      jobApplicationId: widget.jobApplicationId,
      interviewSessionId: _interviewSessionId,
    );
    if (!mounted) return;
    setState(() => _isEvaluating = false);
    final serverUtc = await widget.appState.syncServerUtcTime();
    await widget.appState.saveInterviewEvaluation(
      evaluation,
      applicationId: widget.jobApplicationId,
      serverNowUtc: serverUtc,
    );
  }

  Future<void> _retryPendingEvaluation(
    CareerTrack track,
    InterviewEvaluation pending,
  ) async {
    if (_isEvaluating) return;
    setState(() => _isEvaluating = true);
    final retried = await widget.appState.aiRepository.evaluateInterview(
      track: track,
      question: pending.question,
      transcript: pending.transcript,
      cameraFocusPercent:
          pending.cameraFocusMeasured ? pending.cameraFocusScore : null,
      totalDurationSeconds: _completedAnswers.fold<int>(
        0,
        (sum, entry) => sum + entry.duration.inSeconds,
      ),
      jobApplicationId: widget.jobApplicationId,
      interviewSessionId: _interviewSessionId,
    );
    if (!mounted) return;
    setState(() => _isEvaluating = false);
    final serverUtc = await widget.appState.syncServerUtcTime();
    await widget.appState.saveInterviewEvaluation(
      retried,
      applicationId: widget.jobApplicationId,
      serverNowUtc: serverUtc,
    );
    if (!mounted) return;
    if (!retried.isOfficiallyEvaluated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Evaluasi AI masih tertunda. Transkrip kamu tetap aman — coba lagi sebentar lagi.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.appState, _proctoringController]),
      builder: (context, _) {
        if (!_isEligible) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tes Wawancara Terkunci',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Selesaikan Tes Kompeten dengan nilai minimal 90 untuk membuka wawancara pada lowongan ini.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Kembali'),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final track = widget.appState.selectedTrack;
        if (track == null) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Pilih bidang karier terlebih dahulu di Beranda untuk memulai latihan Wawancara Verbal.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          );
        }

        if (_questions.isEmpty) _prepareOrderedCategoryQuestions();
        final currentQuestion = _questions[_currentIndex];
        final latest = widget.appState
                .getLatestInterviewForApplication(widget.jobApplicationId) ??
            widget.appState.latestInterview;
        final telemetry = _proctoringController.telemetry;
        final isLive = _proctoringController.isCameraReady;
        final targetApp =
            widget.appState.applicationById(widget.jobApplicationId);
        final isLastQuestion = _currentIndex == _questions.length - 1;
        final allFiveDone = _completedAnswers.length >= _totalQuestions;
        final hasPendingEvaluation =
            latest != null && !latest.isOfficiallyEvaluated;

        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              // Header progres 5 soal + stopwatch durasi menjawab (tanpa countdown)
              Row(
                children: [
                  VerujiStatusPill(
                    label: 'Soal ${_currentIndex + 1} dari $_totalQuestions',
                    isPositive: true,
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
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          size: 14,
                          color: AppColors.primaryInk,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Durasi ${formatStopwatch(_answerElapsed)}',
                          style: AppTypography.timer(
                            fontSize: 12,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              VerujiGradientProgressBar(
                progress: (_currentIndex + (allFiveDone ? 1 : 0)) /
                    _totalQuestions,
                height: 6,
              ),
              if (targetApp != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Disesuaikan dengan syarat ${targetApp.position} · ${targetApp.companyName}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primaryInk,
                      ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                currentQuestion,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 14),

              // Kamera depan aktif + pengawasan wajah & mata ketat
              Stack(
                children: [
                  CbtCameraFrame(
                    controller: _proctoringController,
                    height: 255,
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _isRecording
                            ? AppColors.danger
                            : AppColors.textPrimary.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isRecording
                                ? Icons.mic_rounded
                                : Icons.videocam_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _isRecording
                                ? 'Merekam · ${formatStopwatch(_answerElapsed)}'
                                : (isLive ? 'Kamera ON' : 'Memuat Kamera'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Indikator fokus mata & kecocokan wajah
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  VerujiStatusPill(
                    label: telemetry.isCameraObstructed
                        ? 'Kamera terhalang!'
                        : telemetry.identityMismatch
                            ? 'Wajah tidak sesuai akun'
                            : (isLive && !telemetry.hasAnomaly)
                                ? 'Mata & wajah fokus'
                                : (_liveGazeWarning ?? 'Arahkan mata ke kamera'),
                    isPositive: isLive && !telemetry.hasAnomaly,
                    isWarning: telemetry.hasAnomaly,
                  ),
                  if (_gazeWarningCount > 0)
                    VerujiStatusPill(
                      label: 'Peringatan mata: $_gazeWarningCount',
                      isPositive: false,
                      isWarning: true,
                    ),
                ],
              ),

              if (isLive && telemetry.hasAnomaly) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: telemetry.anomalyProgress,
                    minHeight: 5,
                    backgroundColor: AppColors.border,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(AppColors.danger),
                  ),
                ),
              ],

              if (!isLive &&
                  _supportsLiveCamera &&
                  _proctoringController.status ==
                      CbtCameraStatus.unavailable) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => _proctoringController.initialize(),
                    child: const Text('Coba Aktifkan Kamera'),
                  ),
                ),
              ],

              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _toggleRecording,
                  icon: Icon(
                    _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                    size: 18,
                  ),
                  style: _isRecording
                      ? FilledButton.styleFrom(
                          backgroundColor: AppColors.danger,
                          foregroundColor: Colors.white,
                        ).copyWith(
                          backgroundBuilder: (context, states, child) =>
                              DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.danger,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: child,
                          ),
                        )
                      : null,
                  label: Text(
                    _isRecording
                        ? 'Selesai Bicara (Jeda)'
                        : (_combinedTranscript.isEmpty
                            ? 'Mulai Menjawab (Suara)'
                            : 'Lanjut Bicara'),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Kotak Transkrip Suara User + indikator kepekaan mikrofon
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 112),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _isRecording ? AppColors.primary : AppColors.border,
                    width: _isRecording ? 1.5 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _isRecording
                              ? Icons.graphic_eq_rounded
                              : Icons.subtitles_outlined,
                          size: 16,
                          color: _isRecording
                              ? AppColors.primaryInk
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _isRecording
                                ? 'Transkrip Suara Langsung (Aktif)'
                                : 'Transkrip Jawaban Soal ${_currentIndex + 1}',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: _isRecording
                                      ? AppColors.primaryInk
                                      : AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        if (_isRecording)
                          SizedBox(
                            width: 48,
                            child: VerujiGradientProgressBar(
                              progress: _soundLevel.clamp(0.15, 1.0),
                              height: 5,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _combinedTranscript.isNotEmpty
                          ? _combinedTranscript
                          : (_speechNotice ??
                              'Tekan "Mulai Menjawab (Suara)" lalu bicaralah dengan jelas. Tidak ada hitung mundur — durasi menjawab Anda dicatat otomatis.'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: _combinedTranscript.isNotEmpty
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: (_isEvaluating || _isSubmittingStage || _combinedTranscript.isEmpty)
                      ? null
                      : () => _saveCurrentAndNext(track),
                  child: Text(
                    _isEvaluating
                        ? 'Menilai 5 jawaban wawancara AI...'
                        : isLastQuestion
                            ? 'Selesai & Nilai 5 Jawaban'
                            : 'Simpan & Soal ${_currentIndex + 2}/$_totalQuestions',
                  ),
                ),
              ),

              if (_isEvaluating) ...[
                const SizedBox(height: 24),
                Text(
                  'Menilai 5 jawaban wawancara...',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                const InterviewEvaluationSkeleton(),
              ] else if (hasPendingEvaluation) ...[
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.danger),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Evaluasi Wawancara Tertunda (PENDING_EVALUATION)',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        latest.feedback,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _isEvaluating
                              ? null
                              : () => _retryPendingEvaluation(track, latest),
                          child: const Text(
                            'Coba Evaluasi Kembali (Tanpa Ulang Wawancara)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (latest != null && allFiveDone && latest.isOfficiallyEvaluated) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Hasil 5 Soal · Skor ${latest.averageScore}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(_prepareOrderedCategoryQuestions);
                      },
                      child: const Text('Acak Sesi Baru'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MetricBar(
                        label: 'Isi jawaban',
                        score: latest.contentScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Kelancaran',
                        score: latest.fluencyScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Kepercayaan diri',
                        score: latest.confidenceScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Fokus pandangan ke kamera',
                        score: latest.cameraFocusScore,
                      ),
                      const SizedBox(height: 14),
                      const Divider(),
                      const SizedBox(height: 10),
                      Text(
                        latest.feedback,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                      ),
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 8),
                      Text(
                        'Ringkasan Durasi 5 Soal',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: AppColors.primaryInk,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 6),
                      for (var i = 0; i < _completedAnswers.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Soal ${i + 1}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              Text(
                                formatStopwatch(_completedAnswers[i].duration),
                                style: AppTypography.timer(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MetricBar extends StatelessWidget {
  const _MetricBar({
    required this.label,
    required this.score,
  });

  final String label;
  final int score;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            Text(
              '$score/100',
              style: AppTypography.timer(
                fontSize: 13,
                color: AppColors.primaryInk,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        VerujiGradientProgressBar(progress: score / 100, height: 6),
      ],
    );
  }
}
