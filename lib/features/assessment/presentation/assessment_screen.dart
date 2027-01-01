import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/data/pending_sync_storage.dart';
import 'package:langkah_karier/features/assessment/domain/competency_scoring.dart';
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
    this.isFinalCompetencyExam = false,
    this.customJobRequirements,
    this.jobApplicationId,
    this.companyName,
    this.position,
  });

  final AppState appState;
  final LevelNode levelNode;
  final bool isFinalCompetencyExam;
  final String? customJobRequirements;
  final String? jobApplicationId;
  final String? companyName;
  final String? position;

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
  CbtAudioProctoringMonitor? _audioMonitor;

  int _currentIndex = 0;
  int _violationCount = 0;
  bool _hasReceivedObstructionAlert = false;
  bool _isDialogOpen = false;
  bool _isFinished = false;
  bool _isSyncingGroupTimer = false;
  bool _isSubmittingGroup = false;
  bool _isGroupLockedLocally = false;
  bool _pendingGroupSync = false;
  bool _pendingTimedOutSubmit = false;
  String? _groupSyncError;
  Duration _remainingTime = Duration.zero;
  Duration _elapsedTime = Duration.zero;
  QuestionDifficulty? _activeGroupDifficulty;
  DateTime? _groupEndsAt;
  final Stopwatch _groupMonotonicWatch = Stopwatch();
  Duration _groupInitialRemaining = Duration.zero;
  Timer? _questionTimer;
  Timer? _heartbeatTimer;
  int _heartbeatSeq = 0;
  String? _validationError;
  String? _loadErrorMessage;
  String? _requirementsSnapshot;
  String _autosaveStatus = '';
  int _draftRevision = 0;
  Timer? _autosaveDebounce;
  ({
    String sessionId,
    String questionId,
    int questionIndex,
    String answer,
    int revision,
  })? _pendingDraftSnapshot;
  final PendingSyncStorage _pendingSyncStorage = const PendingSyncStorage();
  final List<PendingIncidentItem> _pendingIncidents = <PendingIncidentItem>[];
  double? _initialScreenWidth;
  double? _initialScreenHeight;

  bool get _isInputLocked =>
      _isGrading ||
      _isSyncingGroupTimer ||
      _isSubmittingGroup ||
      _isGroupLockedLocally ||
      _pendingGroupSync;

  final List<QuestionAnswerRecord> _records = <QuestionAnswerRecord>[];
  final Map<int, String> _draftAnswers = <int, String>{};
  final Map<QuestionDifficulty, int> _groupElapsedMs =
      <QuestionDifficulty, int>{};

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
    // Sesuai spesifikasi: jangan jalankan deteksi suara mencurigakan pada Tes Kompeten tertulis.
    if (!widget.isFinalCompetencyExam) {
      _audioMonitor = CbtAudioProctoringMonitor(
        onSuspiciousAudio: (reason) {
          if (!_isFinished && !_isDialogOpen && !_isLoadingQuestions) {
            _handleViolation(reason: reason);
          }
        },
      )..start();
    }
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    final targetJob = (widget.customJobRequirements != null &&
            widget.customJobRequirements!.trim().isNotEmpty)
        ? widget.customJobRequirements!.trim()
        : (widget.appState.applications.isNotEmpty
            ? widget.appState.applications.first.requirementsSummary
            : null);
    _requirementsSnapshot = targetJob;

    // SESSION RECOVERY PERSISTEN: Periksa cache AppState DAN query backend
    // `/api/assessment/sessions/active` agar sesi tetap pulih setelah force close / ganti perangkat.
    if (widget.isFinalCompetencyExam) {
      var existingId =
          widget.appState.activeSessionIdForJob(widget.jobApplicationId);
      if (existingId == null || existingId.isEmpty) {
        final serverActive =
            await widget.appState.aiRepository.fetchActiveSessions(
          mode: 'competency',
          jobApplicationId: widget.jobApplicationId,
          userId: widget.appState.userEmail,
        );
        if (serverActive.isNotEmpty) {
          existingId = serverActive.first['sessionId'] as String?;
          if (existingId != null && existingId.isNotEmpty) {
            widget.appState.setActiveCompetencySession(
              widget.jobApplicationId,
              existingId,
            );
          }
        }
      }

      if (existingId != null && existingId.isNotEmpty) {
        final recovery = await widget.appState.aiRepository
            .recoverSessionDetailed(
          existingId,
          userId: widget.appState.userEmail,
        );
        if (!mounted) return;

        // Jangan membuat 8 soal baru ketika recovery gagal akibat gangguan jaringan / auth!
        if (recovery.state == SessionRecoveryState.networkError ||
            recovery.state == SessionRecoveryState.unauthorized) {
          setState(() {
            _isLoadingQuestions = false;
            _loadErrorMessage = recovery.errorMessage ??
                'Gagal memulihkan sesi tes aktif. Periksa koneksi lalu ketuk Coba Lagi.';
          });
          return;
        }

        if (recovery.state == SessionRecoveryState.notFound) {
          widget.appState.setActiveCompetencySession(
            widget.jobApplicationId,
            null,
          );
        }

        final recovered = recovery.data;
        if (recovered != null) {
          final status = (recovered['status'] as String?) ?? '';
          if (status == 'GRADED' || status == 'DISQUALIFIED') {
            widget.appState.setActiveCompetencySession(
              widget.jobApplicationId,
              null,
            );
          } else if (status == 'PENDING_GRADING' || status == 'GRADING') {
            setState(() {
              _isLoadingQuestions = false;
              _loadErrorMessage = status == 'GRADING'
                  ? 'Penilaian sesi sebelumnya sedang berlangsung. Tunggu sebentar lalu ketuk Coba Lagi.'
                  : 'Penilaian sesi sebelumnya masih tertunda. Buka halaman Riwayat untuk mencoba penilaian kembali tanpa mengulang tes.';
            });
            return;
          } else if ((status == 'READY' || status == 'IN_PROGRESS') &&
              (recovered['questions'] as List<dynamic>? ?? const []).length ==
                  CompetencyExamConfig.questionCount) {
            final rawQs = recovered['questions'] as List<dynamic>;
            final recoveredQuestions = rawQs.map((item) {
              final map = item as Map<String, dynamic>;
              final diffRaw = (map['difficulty'] as String?) ?? 'medium';
              final diff = QuestionDifficulty.values
                      .where((d) => d.name == diffRaw)
                      .firstOrNull ??
                  QuestionDifficulty.medium;
              return AssessmentQuestion(
                id: (map['id'] as String?) ?? 'rec_q',
                topic: (map['topic'] as String?) ?? 'Umum',
                type: (map['type'] as String?) == 'syntaxCompletion'
                    ? QuestionType.syntaxCompletion
                    : QuestionType.essay,
                difficulty: diff,
                prompt: (map['prompt'] as String?) ?? '',
                hint: (map['hint'] as String?) ?? '',
                expectedKeywords: const <String>[],
                codeBefore: map['codeBefore'] as String?,
                codeAfter: map['codeAfter'] as String?,
              );
            }).toList(growable: false);

            final draftsMap =
                (recovered['drafts'] as Map<String, dynamic>?) ?? const {};
            int maxRev = 0;
            for (var i = 0; i < recoveredQuestions.length; i++) {
              final d = draftsMap[recoveredQuestions[i].id];
              if (d is Map<String, dynamic>) {
                _draftAnswers[i] = (d['answer'] as String?) ?? '';
                final rev = (d['revision'] as num?)?.toInt() ?? 0;
                if (rev > maxRev) maxRev = rev;
              }
            }
            _draftRevision = maxRev;
            _violationCount =
                (recovered['warningCount'] as num?)?.toInt() ?? 0;

            // Pulihkan durasi & record kelompok yang sudah dikunci sebelumnya.
            final groupsMap =
                (recovered['groups'] as Map<String, dynamic>?) ?? const {};
            _records.clear();
            for (final diff in const [
              QuestionDifficulty.easy,
              QuestionDifficulty.medium,
              QuestionDifficulty.hard,
            ]) {
              final g = groupsMap[diff.name];
              if (g is Map<String, dynamic> && g['locked'] == true) {
                final elapsedMs = (g['officialElapsedMs'] as num?)?.toInt() ??
                    CompetencyExamConfig.groupFor(diff).durationSeconds * 1000;
                _groupElapsedMs[diff] = elapsedMs;
                final groupQs = recoveredQuestions
                    .asMap()
                    .entries
                    .where((e) => e.value.difficulty == diff)
                    .toList();
                for (final entry in groupQs) {
                  _records.add(
                    QuestionAnswerRecord(
                      question: entry.value,
                      answer: (_draftAnswers[entry.key] ?? '').trim(),
                      elapsed: Duration(
                        milliseconds:
                            groupQs.isEmpty ? 0 : elapsedMs ~/ groupQs.length,
                      ),
                      isCorrect: false,
                      isSlow: g['timedOut'] == true,
                      timedOut: g['timedOut'] == true,
                    ),
                  );
                }
              }
            }

            // Validasi currentQuestionIndex agar tidak menunjuk ke kelompok yang sudah dikunci.
            var recIdx =
                ((recovered['currentQuestionIndex'] as num?)?.toInt() ?? 0)
                    .clamp(0, recoveredQuestions.length - 1);
            final firstUnlockedIdx = recoveredQuestions.indexWhere((q) {
              final g = groupsMap[q.difficulty.name];
              return !(g is Map<String, dynamic> && g['locked'] == true);
            });
            if (firstUnlockedIdx == -1) {
              // Semua kelompok sudah terkunci -> langsung lanjutkan grading resmi!
              final recSession = GeneratedAssessmentSession(
                sessionId: existingId,
                questions: recoveredQuestions,
                isFromAiBackend: true,
              );
              setState(() {
                _session = recSession;
                _isLoadingQuestions = false;
                _loadErrorMessage = null;
              });
              await _finishAndGrade(recSession);
              return;
            }
            final recDiff = recoveredQuestions[recIdx].difficulty;
            final recGroup = groupsMap[recDiff.name];
            if (recGroup is Map<String, dynamic> && recGroup['locked'] == true) {
              recIdx = firstUnlockedIdx;
            }

            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (dCtx) => AlertDialog(
                title: const Text('Tes Kompeten belum selesai'),
                content: const Text(
                  'Jawaban terakhir kamu sudah tersimpan. Lanjutkan pengerjaan sesuai sisa waktu yang tersedia.',
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.of(dCtx).pop(),
                    child: const Text('Lanjutkan Tes'),
                  ),
                ],
              ),
            );
            if (!mounted) return;
            // Pulihkan pending draft & pending incident yang tersimpan lokal sebelum force close.
            final persistedPending = await _pendingSyncStorage.loadForSession(
              existingId,
              uid: widget.appState.currentUserId,
            );
            for (final d in persistedPending.drafts) {
              if (d.questionIndex >= 0 &&
                  d.questionIndex < recoveredQuestions.length) {
                _draftAnswers[d.questionIndex] = d.answer;
                if (d.revision > _draftRevision) _draftRevision = d.revision;
              }
            }
            for (final inc in persistedPending.incidents) {
              if (!_pendingIncidents.any((e) => e.incidentId == inc.incidentId)) {
                _pendingIncidents.add(inc);
              }
            }
            if (!mounted) return;
            setState(() {
              _session = GeneratedAssessmentSession(
                sessionId: existingId,
                questions: recoveredQuestions,
                isFromAiBackend: true,
              );
              _currentIndex = recIdx;
              _answerController.text = _draftAnswers[recIdx] ?? '';
              _isLoadingQuestions = false;
              _loadErrorMessage = null;
            });
            for (final d in persistedPending.drafts) {
              unawaited(
                _flushDraftSnapshot((
                  sessionId: d.sessionId,
                  questionId: d.questionId,
                  questionIndex: d.questionIndex,
                  answer: d.answer,
                  revision: d.revision,
                )),
              );
            }
            unawaited(_flushPendingIncidents());
            _startQuestionTimer();
            return;
          }
        }
      }
    }

    final track = widget.appState.selectedTrack ?? CareerTrack.frontend;
    final materialContext = widget.isFinalCompetencyExam
        ? null
        : ModuleMaterialData.materialFor(
            track: track,
            level: widget.levelNode.level,
            fallbackTitle: widget.levelNode.title,
            fallbackSummary: widget.levelNode.topicSummary,
          ).toAiContext();

    final session = await widget.appState.aiRepository.generateSession(
      track: track,
      level: widget.levelNode.level,
      mode: widget.isFinalCompetencyExam ? 'competency' : 'tes_belajar',
      adaptiveDifficulty: widget.appState.adaptiveDifficulty,
      retrainTopics: widget.appState.retrainTopics,
      targetJobRequirements: targetJob,
      moduleMaterialContext: materialContext,
      jobApplicationId: widget.jobApplicationId,
      userId: widget.appState.userEmail,
    );

    if (!mounted) return;
    if (!session.hasValidQuestions) {
      setState(() {
        _session = session;
        _isLoadingQuestions = false;
        _loadErrorMessage = session.errorMessage ??
            'Soal ujian belum berhasil disiapkan secara lengkap. Silakan coba kembali.';
      });
      return;
    }

    if (widget.isFinalCompetencyExam && session.sessionId != null) {
      widget.appState.setActiveCompetencySession(
        widget.jobApplicationId,
        session.sessionId,
      );
    }

    setState(() {
      _session = session;
      _isLoadingQuestions = false;
      _loadErrorMessage = null;
    });
    _startQuestionTimer();
  }

  /// Mengambil snapshot immutable (sessionId, questionId, questionIndex, answer, revision)
  /// SEBELUM timer debounce berjalan agar perpindahan soal cepat tidak pernah menukar draft antarsoal.
  void _scheduleAutosaveDraft() {
    if (_isInputLocked) return;
    final sessionId = _session?.sessionId;
    final questions = _session?.questions;
    if (sessionId == null ||
        questions == null ||
        _currentIndex >= questions.length) {
      return;
    }
    _draftRevision += 1;
    final snapshot = (
      sessionId: sessionId,
      questionId: questions[_currentIndex].id,
      questionIndex: _currentIndex,
      answer: _answerController.text,
      revision: _draftRevision,
    );
    _pendingDraftSnapshot = snapshot;
    _draftAnswers[snapshot.questionIndex] = snapshot.answer;
    if (_autosaveStatus != 'Sedang menyinkronkan jawaban.') {
      setState(() => _autosaveStatus = 'Sedang menyinkronkan jawaban.');
    }

    _autosaveDebounce?.cancel();
    _autosaveDebounce = Timer(const Duration(milliseconds: 900), () {
      unawaited(_flushDraftSnapshot(snapshot));
    });
  }

  Future<void> _persistPendingQueues() async {
    final sessionId = _session?.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;
    final drafts = <PendingDraftItem>[
      if (_pendingDraftSnapshot != null)
        PendingDraftItem(
          sessionId: _pendingDraftSnapshot!.sessionId,
          questionId: _pendingDraftSnapshot!.questionId,
          questionIndex: _pendingDraftSnapshot!.questionIndex,
          answer: _pendingDraftSnapshot!.answer,
          revision: _pendingDraftSnapshot!.revision,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
    ];
    await _pendingSyncStorage.saveForSession(
      sessionId: sessionId,
      drafts: drafts,
      incidents: _pendingIncidents,
      uid: widget.appState.currentUserId,
    );
  }

  Future<void> _flushDraftSnapshot(
    ({
      String sessionId,
      String questionId,
      int questionIndex,
      String answer,
      int revision,
    }) snapshot,
  ) async {
    await _persistPendingQueues();
    final outcome = await widget.appState.aiRepository.saveAnswerDraft(
      sessionId: snapshot.sessionId,
      questionId: snapshot.questionId,
      answer: snapshot.answer,
      revision: snapshot.revision,
      currentQuestionIndex: snapshot.questionIndex,
      userId: widget.appState.userEmail,
    );
    if (!mounted) return;
    // Jangan hapus pending snapshot sebelum backend mengonfirmasi bahwa data diterima!
    if (outcome.isConfirmed) {
      if (_pendingDraftSnapshot?.revision == snapshot.revision) {
        _pendingDraftSnapshot = null;
      }
      await _persistPendingQueues();
      if (!mounted) return;
      setState(() {
        _autosaveStatus = outcome.savedPermanently
            ? 'Tersimpan permanen'
            : 'Tersinkron ke server';
      });
    } else if (outcome.status == DraftSaveStatus.groupLocked ||
        outcome.status == DraftSaveStatus.deadlinePassed) {
      if (_pendingDraftSnapshot?.revision == snapshot.revision) {
        _pendingDraftSnapshot = null;
      }
      await _persistPendingQueues();
      if (!mounted) return;
      setState(() {
        _isGroupLockedLocally = true;
        _autosaveStatus = outcome.status == DraftSaveStatus.deadlinePassed
            ? 'Batas waktu kelompok telah berakhir'
            : 'Kelompok sudah dikunci';
      });
      if (outcome.status == DraftSaveStatus.deadlinePassed &&
          !_isSubmittingGroup &&
          !_isFinished) {
        unawaited(_handleGroupTimedOut());
      }
    } else {
      setState(() {
        _autosaveStatus =
            'Jawaban belum terkonfirmasi oleh server. Coba lagi.';
      });
    }
  }

  Future<void> _flushPendingDraftNow() async {
    _autosaveDebounce?.cancel();
    final pending = _pendingDraftSnapshot;
    if (pending != null) {
      await _flushDraftSnapshot(pending);
    }
  }

  Future<void> _flushPendingIncidents() async {
    if (_pendingIncidents.isEmpty) return;
    final copy = List.of(_pendingIncidents);
    for (final inc in copy) {
      final ack = await widget.appState.aiRepository.recordProctoringIncident(
        sessionId: inc.sessionId,
        incidentId: inc.incidentId,
        reason: inc.reason,
        durationMs: inc.durationMs,
        userId: widget.appState.userEmail,
      );
      if (ack != null) {
        _pendingIncidents.removeWhere((e) => e.incidentId == inc.incidentId);
        await _persistPendingQueues();
        if (mounted && ack.warningCount > _violationCount) {
          setState(() => _violationCount = ack.warningCount);
        }
        if (ack.disqualified && !_isFinished) {
          await _terminateExamFailed();
          return;
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autosaveDebounce?.cancel();
    _questionTimer?.cancel();
    _heartbeatTimer?.cancel();
    _audioMonitor?.dispose();
    _proctoringController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isFinished || _isLoadingQuestions) return;
    if (state == AppLifecycleState.inactive) {
      unawaited(_flushPendingDraftNow());
      return;
    }
    if (state == AppLifecycleState.paused) {
      unawaited(_flushPendingDraftNow());
      if (!_isDialogOpen) {
        _handleViolation(
          reason: 'Kamu terdeteksi keluar dari aplikasi saat tes berlangsung.',
        );
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_flushPendingDraftNow());
      unawaited(_flushPendingIncidents());
      if (widget.isFinalCompetencyExam && _activeGroupDifficulty != null) {
        unawaited(_syncActiveGroupTimerWithServer(_activeGroupDifficulty!));
      }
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

  List<int> _indicesInGroup(QuestionDifficulty diff) {
    final questions = _session?.questions ?? const <AssessmentQuestion>[];
    final result = <int>[];
    for (var i = 0; i < questions.length; i++) {
      if (questions[i].difficulty == diff) result.add(i);
    }
    return result;
  }

  void _switchQuestionInActiveGroup(int targetIndex) {
    if (!widget.isFinalCompetencyExam || _session == null) return;
    final activeDiff = _activeGroupDifficulty;
    if (activeDiff == null) return;
    if (_session!.questions[targetIndex].difficulty != activeDiff) return;
    unawaited(_flushPendingDraftNow());
    _draftAnswers[_currentIndex] = _answerController.text;
    setState(() {
      _currentIndex = targetIndex;
      _validationError = null;
      _answerController.text = _draftAnswers[targetIndex] ?? '';
    });
  }

  Future<void> _syncActiveGroupTimerWithServer(
    QuestionDifficulty diff,
  ) async {
    final sessionId = _session?.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;

    setState(() {
      _isSyncingGroupTimer = true;
      _groupSyncError = null;
    });

    final timing = await widget.appState.aiRepository.startCompetencyGroup(
      sessionId: sessionId,
      difficulty: diff,
      userId: widget.appState.userEmail,
    );
    if (!mounted || _isFinished) return;

    if (!timing.ok || timing.deadline == null || timing.serverNow == null) {
      setState(() {
        _isSyncingGroupTimer = false;
        _groupSyncError =
            'Gagal menyinkronkan waktu resmi server. Periksa koneksi lalu ketuk Coba Lagi.';
      });
      return;
    }

    final remaining = timing.remainingMs != null
        ? Duration(milliseconds: timing.remainingMs!)
        : timing.deadline!.difference(timing.serverNow!);
    final clamped = remaining.isNegative ? Duration.zero : remaining;

    _activeGroupDifficulty = diff;
    _groupInitialRemaining = clamped;
    _groupMonotonicWatch
      ..reset()
      ..start();
    _groupEndsAt = DateTime.now().add(clamped);

    // SEC-005: Progressive disclosure — perbarui slot soal kelompok ini dengan soal resmi dari server.
    if (timing.disclosedQuestions.isNotEmpty && _session != null) {
      final byId = <String, AssessmentQuestion>{
        for (final q in timing.disclosedQuestions) q.id: q,
      };
      final merged = _session!.questions
          .map((q) => byId[q.id] ?? q)
          .toList(growable: false);
      _session = GeneratedAssessmentSession(
        sessionId: _session!.sessionId,
        sessionToken: _session!.sessionToken,
        questions: merged,
        isFromAiBackend: _session!.isFromAiBackend,
        serverStartedAtUtc: _session!.serverStartedAtUtc,
      );
    }

    // SEC-007: Mulai heartbeat pengawasan kamera berkala dengan sequence monotonik.
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      final sid = _session?.sessionId;
      if (_isFinished || sid == null || sid.isEmpty) return;
      _heartbeatSeq += 1;
      unawaited(
        widget.appState.aiRepository.sendProctoringHeartbeat(
          sessionId: sid,
          sequenceNumber: _heartbeatSeq,
          cameraReady: _proctoringController.isCameraReady,
          faceCount: _proctoringController.telemetry.faceCount,
          userId: widget.appState.userEmail,
        ),
      );
    });

    setState(() {
      _isSyncingGroupTimer = false;
      _groupSyncError = null;
      _isGroupLockedLocally = timing.locked;
      _remainingTime = clamped;
    });

    if (clamped <= Duration.zero || timing.locked) {
      await _handleGroupTimedOut();
      return;
    }

    _questionTimer?.cancel();
    _questionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || _isFinished || _groupEndsAt == null) return;
      final left = _groupInitialRemaining - _groupMonotonicWatch.elapsed;
      if (left <= Duration.zero) {
        _questionTimer?.cancel();
        _remainingTime = Duration.zero;
        _handleGroupTimedOut();
        return;
      }
      if (left.inSeconds != _remainingTime.inSeconds) {
        setState(() {
          _remainingTime = left;
          _elapsedTime = _groupMonotonicWatch.elapsed;
        });
      }
    });
  }

  void _startQuestionTimer() {
    final questions = _session?.questions;
    if (questions == null || questions.isEmpty) return;

    final currentQuestion = questions[_currentIndex];
    _elapsedTime = Duration.zero;

    if (widget.isFinalCompetencyExam) {
      // SERVER-AUTHORITATIVE TIMER: Tunggu konfirmasi `startCompetencyGroup()` dari backend
      // SEBELUM kelompok dinyatakan aktif & countdown monotonic Stopwatch dimulai.
      if (_activeGroupDifficulty != currentQuestion.difficulty ||
          _groupEndsAt == null) {
        _activeGroupDifficulty = currentQuestion.difficulty;
        _questionTimer?.cancel();
        unawaited(_syncActiveGroupTimerWithServer(currentQuestion.difficulty));
      }
      return;
    }

    _questionTimer?.cancel();
    final limitSeconds = currentQuestion.timeLimitSeconds;
    _remainingTime = Duration(seconds: limitSeconds);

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

  /// Menyelesaikan satu kelompok kesulitan pada Tes Kompeten (baik manual atau waktu habis).
  /// Baik manual maupun timeout WAJIB menunggu konfirmasi backend sebelum membuka kelompok berikutnya.
  Future<void> _submitActiveGroup({required bool timedOut}) async {
    final session = _session;
    if (session == null || _isFinished || _isGrading || _isSubmittingGroup) return;
    final questions = session.questions;
    final groupDiff = _activeGroupDifficulty ?? questions[_currentIndex].difficulty;

    _draftAnswers[_currentIndex] = _answerController.text;
    final indices = _indicesInGroup(groupDiff);

    if (!timedOut && !_pendingGroupSync) {
      final unanswered = indices
          .where((i) => (_draftAnswers[i] ?? '').trim().isEmpty)
          .length;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Kumpulkan ${CompetencyExamConfig.groupFor(groupDiff).label}?'),
          content: Text(
            unanswered > 0
                ? 'Masih ada $unanswered soal belum dijawab (jawaban kosong dinilai salah). Kelompok yang dikumpulkan tidak dapat diubah lagi dan sisa waktu tidak diteruskan ke kelompok berikutnya.'
                : 'Semua soal di kelompok ini sudah diisi. Kelompok yang dikumpulkan tidak dapat diubah lagi dan sisa waktu tidak diteruskan ke kelompok berikutnya.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Periksa Lagi'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Kumpulkan Kelompok'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    setState(() {
      _isSubmittingGroup = true;
      _isGroupLockedLocally = true;
      if (timedOut) _pendingTimedOutSubmit = true;
    });
    _questionTimer?.cancel();

    await _flushPendingDraftNow();
    final maxGroupMs =
        CompetencyExamConfig.groupFor(groupDiff).durationSeconds * 1000;
    final groupAnswersPayload = indices
        .map(
          (i) => {
            'questionId': questions[i].id,
            'answer': (_draftAnswers[i] ?? '').trim(),
            'revision': _draftRevision + i + 1,
          },
        )
        .toList();

    int? serverOfficialElapsedMs;
    if (session.isFromAiBackend &&
        session.sessionId != null &&
        session.sessionId!.isNotEmpty) {
      serverOfficialElapsedMs = await widget.appState.aiRepository
          .submitCompetencyGroup(
        sessionId: session.sessionId!,
        difficulty: groupDiff,
        answers: groupAnswersPayload,
        userId: widget.appState.userEmail,
      );
      // STRICT CONFIRMATION (Manual DAN Timeout): jika server gagal mengonfirmasi,
      // masuk pending synchronization dan JANGAN membuka kelompok berikutnya!
      if (serverOfficialElapsedMs == null) {
        if (mounted) {
          setState(() {
            _isSubmittingGroup = false;
            _pendingGroupSync = true;
            _isGroupLockedLocally = timedOut || _pendingTimedOutSubmit;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Jawaban belum terkonfirmasi oleh server. Ketuk Coba Lagi saat koneksi tersedia.',
              ),
            ),
          );
        }
        return;
      }
    }

    final actualElapsedMs = serverOfficialElapsedMs ?? maxGroupMs;
    _groupElapsedMs[groupDiff] = actualElapsedMs;

    for (final i in indices) {
      final q = questions[i];
      final ans = (_draftAnswers[i] ?? '').trim();
      _records.add(
        QuestionAnswerRecord(
          question: q,
          answer: ans,
          elapsed: Duration(milliseconds: actualElapsedMs ~/ indices.length),
          isCorrect: false,
          isSlow: timedOut || _pendingTimedOutSubmit,
          timedOut: timedOut || _pendingTimedOutSubmit,
        ),
      );
    }

    final nextIndex = indices.isEmpty ? questions.length : indices.last + 1;
    if (nextIndex < questions.length) {
      _currentIndex = nextIndex;
      _groupEndsAt = null;
      setState(() {
        _isSubmittingGroup = false;
        _isGroupLockedLocally = false;
        _pendingGroupSync = false;
        _pendingTimedOutSubmit = false;
        _validationError = null;
        _answerController.text = _draftAnswers[_currentIndex] ?? '';
      });
      _startQuestionTimer();
      return;
    }

    setState(() {
      _isSubmittingGroup = false;
      _pendingGroupSync = false;
      _pendingTimedOutSubmit = false;
    });
    await _finishAndGrade(session);
  }

  /// Jika waktu 1 kelompok kesulitan habis di Tes Kompeten, kumpulkan otomatis
  /// semua soal kelompok tersebut lalu lanjut ke kelompok berikutnya.
  Future<void> _handleGroupTimedOut() async {
    await _submitActiveGroup(timedOut: true);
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
    await _audioMonitor?.stop();
    await _proctoringController.releaseCamera();
    final breakdown = widget.isFinalCompetencyExam
        ? CompetencyScoreCalculator.calculate(
            easyCorrectCount: 0,
            easyElapsedMs: _groupElapsedMs[QuestionDifficulty.easy] ?? 0,
            mediumCorrectCount: 0,
            mediumElapsedMs: _groupElapsedMs[QuestionDifficulty.medium] ?? 0,
            hardCorrectCount: 0,
            hardElapsedMs: _groupElapsedMs[QuestionDifficulty.hard] ?? 0,
            disqualified: true,
          )
        : null;
    final terminatedResult = AssessmentResult(
      level: widget.levelNode.level,
      score: 0,
      actualScore: 0.0,
      passed: false,
      terminatedByViolation: true,
      records: List<QuestionAnswerRecord>.unmodifiable(_records),
      nextRecommendedDifficulty: widget.appState.adaptiveDifficulty,
      isFinalCompetencyExam: widget.isFinalCompetencyExam,
      scoreBreakdown: breakdown,
      jobApplicationId: widget.jobApplicationId,
      companyName: widget.companyName,
      position: widget.position,
      requirementsSnapshot: _requirementsSnapshot,
      completedAtUtc: DateTime.now().toUtc(),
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

    final actualDurationMs = _proctoringController.lastTriggeredDurationMs > 0
        ? _proctoringController.lastTriggeredDurationMs
        : CbtFaceTelemetry.violationThresholdMs + 1;
    final sessionId = _session?.sessionId;
    var serverDisqualified = false;
    if (sessionId != null && sessionId.isNotEmpty) {
      final incId = '${sessionId}_inc_$_violationCount';
      final ack = await widget.appState.aiRepository.recordProctoringIncident(
        sessionId: sessionId,
        incidentId: incId,
        reason: reason,
        durationMs: actualDurationMs,
        userId: widget.appState.userEmail,
      );
      if (ack != null) {
        if (ack.warningCount > _violationCount) {
          _violationCount = ack.warningCount;
        }
        serverDisqualified = ack.disqualified;
      } else {
        _pendingIncidents.add(
          PendingIncidentItem(
            sessionId: sessionId,
            incidentId: incId,
            reason: reason,
            durationMs: actualDurationMs,
          ),
        );
        await _persistPendingQueues();
      }
    }

    if (!mounted || _isFinished) return;
    if (!serverDisqualified && _violationCount < _maxViolations) {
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

    await _finishAndGrade(session);
  }

  Future<void> _finishAndGrade(GeneratedAssessmentSession session) async {
    _isFinished = true;
    _questionTimer?.cancel();
    await _audioMonitor?.stop();
    _proctoringController.pauseDetection();
    setState(() => _isGrading = true);

    final result = await widget.appState.aiRepository.gradeSession(
      session: session,
      records: List<QuestionAnswerRecord>.unmodifiable(_records),
      level: widget.levelNode.level,
      isFinalCompetencyExam: widget.isFinalCompetencyExam,
      groupElapsedMs: _groupElapsedMs,
      jobApplicationId: widget.jobApplicationId,
      companyName: widget.companyName,
      position: widget.position,
      requirementsSnapshot: _requirementsSnapshot,
    );

    await widget.appState.recordAssessmentResult(
      result,
      modeLabel: widget.isFinalCompetencyExam
          ? 'Tes Kompeten (${widget.companyName ?? "8 Soal"})'
          : 'Tes Belajar Bab ${widget.levelNode.level}',
    );
    if (session.sessionId != null) {
      await _pendingSyncStorage.clearForSession(
        session.sessionId!,
        uid: widget.appState.currentUserId,
      );
    }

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
    if (_loadErrorMessage != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(
            widget.isFinalCompetencyExam
                ? 'Tes Kompeten'
                : 'Bab ${widget.levelNode.level}',
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Soal Ujian Belum Siap',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  _loadErrorMessage!,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      setState(() {
                        _isLoadingQuestions = true;
                        _loadErrorMessage = null;
                      });
                      _loadQuestions();
                    },
                    child: const Text('Coba Lagi'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Kembali'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_isLoadingQuestions || _session == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(
            widget.isFinalCompetencyExam
                ? 'Tes Kompeten Akhir'
                : 'Level ${widget.levelNode.level}',
          ),
        ),
        body: const SafeArea(child: AssessmentQuestionSkeleton()),
      );
    }

    final questions = _session!.questions;
    final question = questions[_currentIndex];
    final isLastQuestion = _currentIndex == questions.length - 1;
    final isReported = widget.appState.isQuestionReported(question.id);
    final isLowTime = widget.isFinalCompetencyExam
        ? _remainingTime.inSeconds <= 60
        : _remainingTime.inSeconds <= 15;
    final finalGroupLabel = switch (question.difficulty) {
      QuestionDifficulty.easy => 'Kelompok Mudah · 10 Menit (Bobot 10% · Bonus < 08:30)',
      QuestionDifficulty.medium => 'Kelompok Sedang · 30 Menit (Bobot 30% · Bonus < 25:30)',
      QuestionDifficulty.hard =>
        'Kelompok Sulit · 50 Menit (Bobot 60% · Bonus < 42:30)',
    };
    final activeGroupIndices = widget.isFinalCompetencyExam
        ? _indicesInGroup(question.difficulty)
        : const <int>[];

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
            widget.isFinalCompetencyExam
                ? 'Tes Kompeten Akhir · ${_currentIndex + 1}/${questions.length}'
                : 'Level ${widget.levelNode.level} · Soal ${_currentIndex + 1}/${questions.length}',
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
                      if (widget.isFinalCompetencyExam) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: question.difficulty == QuestionDifficulty.hard
                                ? AppColors.softGreen
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  question.difficulty == QuestionDifficulty.hard
                                      ? AppColors.primary
                                      : AppColors.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                question.difficulty == QuestionDifficulty.hard
                                    ? Icons.workspace_premium_rounded
                                    : Icons.schedule_rounded,
                                size: 16,
                                color: AppColors.primaryDark,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  finalGroupLabel,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: AppColors.primaryDark,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeGroupIndices.length > 1) ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: activeGroupIndices.map((idx) {
                              final isCurrent = idx == _currentIndex;
                              final hasDraft = idx == _currentIndex
                                  ? _answerController.text.trim().isNotEmpty
                                  : (_draftAnswers[idx] ?? '')
                                      .trim()
                                      .isNotEmpty;
                              return InkWell(
                                onTap: () => _switchQuestionInActiveGroup(idx),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCurrent
                                        ? AppColors.primaryDark
                                        : (hasDraft
                                            ? AppColors.softGreen
                                            : AppColors.surface),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isCurrent
                                          ? AppColors.primaryDark
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Text(
                                    'Soal ${idx + 1}${hasDraft ? " ✓" : ""}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: isCurrent
                                              ? Colors.white
                                              : AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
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
                      if (_groupSyncError != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: AppColors.dangerSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _groupSyncError!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: AppColors.danger),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _syncActiveGroupTimerWithServer(
                                  question.difficulty,
                                ),
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      ] else if (_isSyncingGroupTimer) ...[
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: LinearProgressIndicator(),
                        ),
                      ],
                      if (question.type == QuestionType.syntaxCompletion)
                        CodeCompletionField(
                          codeBefore: question.codeBefore ?? '',
                          codeAfter: question.codeAfter ?? '',
                          controller: _answerController,
                          enabled: !_isInputLocked,
                          onChanged: (_) => _scheduleAutosaveDraft(),
                        )
                      else
                        TextField(
                          controller: _answerController,
                          enabled: !_isInputLocked,
                          onChanged: (_) => _scheduleAutosaveDraft(),
                          minLines: 5,
                          maxLines: 9,
                          decoration: const InputDecoration(
                            hintText: 'Tulis jawaban esai Anda...',
                            alignLabelWithHint: true,
                          ),
                        ),
                      if (_autosaveStatus.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          _autosaveStatus,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                        ),
                      ],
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
                    onPressed: (_isGrading ||
                            _isSyncingGroupTimer ||
                            _isSubmittingGroup)
                        ? null
                        : () {
                            if (widget.isFinalCompetencyExam) {
                              if (_groupSyncError != null) {
                                _syncActiveGroupTimerWithServer(
                                  question.difficulty,
                                );
                              } else {
                                _submitActiveGroup(
                                  timedOut: _pendingTimedOutSubmit,
                                );
                              }
                            } else {
                              _submitCurrentAnswer();
                            }
                          },
                    child: Text(
                      _isGrading
                          ? 'Menilai jawaban...'
                          : (_isSyncingGroupTimer
                              ? 'Menyinkronkan waktu server...'
                              : (_isSubmittingGroup
                                  ? 'Menyinkronkan kelompok...'
                                  : (_pendingGroupSync
                                      ? 'Coba Kirim Ulang Kelompok'
                                      : (widget.isFinalCompetencyExam
                                          ? (question.difficulty ==
                                                  QuestionDifficulty.hard
                                              ? 'Kumpulkan Kelompok Sulit & Selesaikan Ujian'
                                              : 'Kumpulkan ${CompetencyExamConfig.groupFor(question.difficulty).label}')
                                          : (isLastQuestion
                                              ? 'Kirim Jawaban'
                                              : 'Simpan & Soal Berikutnya'))))),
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
