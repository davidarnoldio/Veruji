import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/features/assessment/data/question_mock_data.dart';
import 'package:langkah_karier/features/assessment/domain/competency_scoring.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class ScannedJobRequirement {
  const ScannedJobRequirement({
    required this.companyName,
    required this.position,
    required this.track,
    required this.requirementsSummary,
    required this.keyRequirements,
  });

  final String companyName;
  final String position;
  final CareerTrack track;
  final String requirementsSummary;
  final List<String> keyRequirements;
}

class GeneratedAssessmentSession {
  const GeneratedAssessmentSession({
    required this.questions,
    required this.isFromAiBackend,
    this.sessionId,
    this.sessionToken,
    this.errorMessage,
    this.serverStartedAtUtc,
  });

  final List<AssessmentQuestion> questions;
  final bool isFromAiBackend;
  final String? sessionId;
  final String? sessionToken;
  final String? errorMessage;
  final DateTime? serverStartedAtUtc;

  bool get hasValidQuestions => questions.isNotEmpty && errorMessage == null;
}

class PersonalizedReviewH1Data {
  const PersonalizedReviewH1Data({
    required this.items,
    required this.finalTips,
  });

  final List<Map<String, String>> items;
  final List<String> finalTips;
}

/// Repository asesmen adaptif yang menghubungi backend Veruji (Gemini API di server).
/// Tidak pernah menyimpan API key di aplikasi Flutter.
/// Jika `VERUJI_API_BASE_URL` tidak diatur atau server tidak aktif, otomatis fallback lokal.
enum SessionRecoveryState {
  found,
  notFound,
  unauthorized,
  networkError,
}

class SessionRecoveryResponse {
  const SessionRecoveryResponse({
    required this.state,
    this.data,
    this.errorMessage,
  });

  final SessionRecoveryState state;
  final Map<String, dynamic>? data;
  final String? errorMessage;
}

enum DraftSaveStatus {
  saved,
  idempotentRetry,
  staleRevisionIgnored,
  revisionConflict,
  groupLocked,
  deadlinePassed,
  sessionNotFound,
  networkError,
}

class DraftSaveOutcome {
  const DraftSaveOutcome({
    required this.status,
    this.savedPermanently = false,
  });

  final DraftSaveStatus status;
  final bool savedPermanently;

  bool get isConfirmed =>
      status == DraftSaveStatus.saved ||
      status == DraftSaveStatus.idempotentRetry ||
      status == DraftSaveStatus.staleRevisionIgnored;
}

class ProctoringIncidentAck {
  const ProctoringIncidentAck({
    required this.accepted,
    required this.duplicate,
    required this.warningCount,
    required this.sessionStatus,
    required this.disqualified,
  });

  final bool accepted;
  final bool duplicate;
  final int warningCount;
  final String sessionStatus;
  final bool disqualified;
}

class AiAssessmentRepository {
  AiAssessmentRepository({
    String? baseUrl,
    http.Client? client,
    Future<String?> Function({bool forceRefresh})? idTokenProvider,
  })  : _baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'VERUJI_API_BASE_URL',
                  defaultValue: 'https://backend-nine-flame-69.vercel.app',
                ))
            .trim(),
        _client = client ?? http.Client(),
        _idTokenProvider = idTokenProvider;

  final String _baseUrl;
  final http.Client _client;
  Future<String?> Function({bool forceRefresh})? _idTokenProvider;
  Future<String?> Function({bool forceRefresh})? _appCheckTokenProvider;
  final List<String> _seenPrompts = <String>[];

  void setIdTokenProvider(
    Future<String?> Function({bool forceRefresh})? provider,
  ) {
    _idTokenProvider = provider;
  }

  void setAppCheckTokenProvider(
    Future<String?> Function({bool forceRefresh})? provider,
  ) {
    _appCheckTokenProvider = provider;
  }

  Future<Map<String, String>> _authHeaders({bool forceRefresh = false}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    final provider = _idTokenProvider;
    if (provider != null) {
      final token = await provider(forceRefresh: forceRefresh);
      if (token != null && token.trim().isNotEmpty) {
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }
    }
    final appCheckProvider = _appCheckTokenProvider;
    if (appCheckProvider != null) {
      final appCheckToken = await appCheckProvider(forceRefresh: forceRefresh);
      if (appCheckToken != null && appCheckToken.trim().isNotEmpty) {
        headers['X-Firebase-AppCheck'] = appCheckToken.trim();
      }
    }
    return headers;
  }

  /// Menjalankan HTTP POST dengan Firebase ID Token dan auto-refresh 1x jika HTTP 401.
  Future<http.Response> _authedPost(
    Uri uri,
    Object body, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var headers = await _authHeaders();
    var res = await _client.post(uri, headers: headers, body: body).timeout(timeout);
    if (res.statusCode == 401 && _idTokenProvider != null) {
      headers = await _authHeaders(forceRefresh: true);
      res = await _client.post(uri, headers: headers, body: body).timeout(timeout);
    }
    return res;
  }

  /// Menjalankan HTTP GET dengan Firebase ID Token dan auto-refresh 1x jika HTTP 401.
  Future<http.Response> _authedGet(
    Uri uri, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    var headers = await _authHeaders();
    var res = await _client.get(uri, headers: headers).timeout(timeout);
    if (res.statusCode == 401 && _idTokenProvider != null) {
      headers = await _authHeaders(forceRefresh: true);
      res = await _client.get(uri, headers: headers).timeout(timeout);
    }
    return res;
  }

  /// Memasukkan seluruh riwayat soal yang pernah dikerjakan user (lintas bab/level)
  /// dari Firestore agar tidak pernah diulang kembali pada bab berbeda.
  void seedSeenPrompts(Iterable<String> prompts) {
    for (final raw in prompts) {
      final prompt = raw.trim();
      if (prompt.isNotEmpty && !_seenPrompts.contains(prompt)) {
        _seenPrompts.add(prompt);
      }
    }
    if (_seenPrompts.length > 80) {
      _seenPrompts.removeRange(0, _seenPrompts.length - 80);
    }
  }

  void clearSeenPrompts() {
    _seenPrompts.clear();
  }

  void _rememberPrompts(List<AssessmentQuestion> questions) {
    seedSeenPrompts(questions.map((q) => q.prompt));
  }

  bool get isRemoteConfigured => _baseUrl.isNotEmpty;

  /// Mengambil timestamp UTC resmi dari backend (acuan Daily Quest UTC).
  Future<DateTime?> fetchServerUtcTime() async {
    if (!isRemoteConfigured) return null;
    try {
      final response = await _client
          .get(Uri.parse('$_baseUrl/api/time/utc'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final iso = data['utcIso'] as String?;
        if (iso != null) {
          return DateTime.tryParse(iso)?.toUtc();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Menganalisis kriteria lowongan pekerjaan manual via Gemini AI backend.
  Future<JobRequirementAnalysis?> analyzeJobRequirements({
    required String companyName,
    required String position,
    required CareerTrack track,
    required String requirementsText,
  }) async {
    if (!isRemoteConfigured || requirementsText.trim().isEmpty) return null;
    try {
      final response = await _authedPost(
        Uri.parse('$_baseUrl/api/jobs/analyze'),
        jsonEncode({
          'companyName': companyName,
          'position': position,
          'track': track.name,
          'requirementsText': requirementsText,
        }),
        timeout: const Duration(seconds: 20),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return JobRequirementAnalysis.fromJson(data);
      }
    } catch (_) {}
    return null;
  }

  /// Membuat Pertanyaan 5 (Adaptive Follow-Up) secara dinamis dari jawaban 1-4.
  Future<String?> generateAdaptiveFollowUpQuestion({
    required CareerTrack track,
    required List<Map<String, dynamic>> previousAnswers,
    String? companyName,
    String? position,
    String? targetJobRequirements,
    String? jobApplicationId,
    String? interviewSessionId,
  }) async {
    if (!isRemoteConfigured || previousAnswers.isEmpty) return null;
    try {
      final response = await _authedPost(
        Uri.parse('$_baseUrl/api/interview/followup'),
        jsonEncode({
          'track': track.fullName,
          'companyName': companyName ?? '',
          'position': position ?? '',
          'targetJobRequirements': targetJobRequirements ?? '',
          if (jobApplicationId != null) 'jobApplicationId': jobApplicationId,
          if (interviewSessionId != null) 'interviewSessionId': interviewSessionId,
          'previousAnswers': previousAnswers,
        }),
        timeout: const Duration(seconds: 15),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final q = (data['question'] as String?)?.trim();
        if (q != null && q.isNotEmpty) return q;
      }
    } catch (_) {}
    return null;
  }

  Future<GeneratedAssessmentSession> generateSession({
    required CareerTrack track,
    required int level,
    required String mode,
    required QuestionDifficulty adaptiveDifficulty,
    required List<String> retrainTopics,
    String? targetJobRequirements,
    String? moduleMaterialContext,
    String? jobApplicationId,
    String? userId,
  }) async {
    final normalizedMode = mode.trim().toLowerCase();
    final isOfficialCompetency =
        normalizedMode == 'competency' || normalizedMode == 'tes_kompeten_akhir';

    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/assessment/generate');
        final response = await _authedPost(
          uri,
          jsonEncode({
            'track': track.name,
            'level': level,
            'mode': isOfficialCompetency ? 'competency' : mode,
            'adaptiveDifficulty': adaptiveDifficulty.name,
            'retrainTopics': retrainTopics,
            'seenQuestionPrompts': _seenPrompts.take(50).toList(),
            'randomSeed': Random().nextInt(1 << 30),
            'targetJobRequirements': targetJobRequirements ?? '',
            'moduleMaterialContext': moduleMaterialContext ?? '',
            if (jobApplicationId != null) 'jobApplicationId': jobApplicationId,
            if (userId != null) 'userId': userId,
          }),
          timeout: const Duration(seconds: 25),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final sessionId = data['sessionId'] as String?;
          final sessionToken = data['sessionToken'] as String?;
          final serverStartedAt = data['serverStartedAtUtc'] is String
              ? DateTime.tryParse(data['serverStartedAtUtc'] as String)?.toUtc()
              : null;
          final rawList = (data['questions'] as List<dynamic>? ?? const []);
          final questions = rawList.map((item) {
            final map = item as Map<String, dynamic>;
            return AssessmentQuestion(
              id: map['id'] as String? ?? 'ai_q',
              topic: map['topic'] as String? ?? 'Umum',
              type: (map['type'] as String?) == 'syntaxCompletion'
                  ? QuestionType.syntaxCompletion
                  : QuestionType.essay,
              difficulty: _parseDifficulty(map['difficulty'] as String?),
              prompt: map['prompt'] as String? ?? '',
              hint: map['hint'] as String? ?? '',
              expectedKeywords: const <String>[],
              codeBefore: map['codeBefore'] as String?,
              codeAfter: map['codeAfter'] as String?,
            );
          }).toList(growable: false);

          if (isOfficialCompetency) {
            if (CompetencyExamConfig.isValidDistribution(questions) &&
                sessionId != null &&
                sessionId.isNotEmpty) {
              _rememberPrompts(questions);
              return GeneratedAssessmentSession(
                sessionId: sessionId,
                sessionToken: sessionToken,
                questions: questions,
                isFromAiBackend: true,
                serverStartedAtUtc: serverStartedAt,
              );
            }
            return const GeneratedAssessmentSession(
              questions: <AssessmentQuestion>[],
              isFromAiBackend: false,
              errorMessage:
                  'Soal ujian belum berhasil disiapkan secara lengkap. Silakan coba kembali.',
            );
          }

          if (questions.isNotEmpty) {
            _rememberPrompts(questions);
            return GeneratedAssessmentSession(
              sessionId: sessionId,
              sessionToken: sessionToken,
              questions: questions,
              isFromAiBackend: true,
              serverStartedAtUtc: serverStartedAt,
            );
          }
        }
      } catch (_) {
        // Ditangani di bawah sesuai mode.
      }
    }

    // ATURAN KETAT: Tes Kompeten resmi TIDAK BOLEH jatuh ke soal mock/Tes Belajar!
    if (isOfficialCompetency) {
      return const GeneratedAssessmentSession(
        questions: <AssessmentQuestion>[],
        isFromAiBackend: false,
        errorMessage:
            'Soal ujian belum berhasil disiapkan secara lengkap. Silakan coba kembali.',
      );
    }

    final fallback = QuestionMockData.questionsFor(
      track: track,
      level: level,
      adaptiveDifficulty: adaptiveDifficulty,
    );
    _rememberPrompts(fallback);
    return GeneratedAssessmentSession(
      questions: fallback,
      isFromAiBackend: false,
    );
  }

  /// Menemukan sesi aktif pengguna dari backend (lintas perangkat/restart).
  Future<List<Map<String, dynamic>>> fetchActiveSessions({
    String? track,
    String? jobApplicationId,
    String? mode,
    String? userId,
  }) async {
    if (!isRemoteConfigured) return const [];
    try {
      final query = <String, String>{
        if (track != null && track.isNotEmpty) 'track': track,
        if (jobApplicationId != null && jobApplicationId.isNotEmpty)
          'jobApplicationId': jobApplicationId,
        if (mode != null && mode.isNotEmpty) 'mode': mode,
        if (userId != null && userId.isNotEmpty) 'userId': userId,
      };
      final uri = Uri.parse('$_baseUrl/api/assessment/sessions/active')
          .replace(queryParameters: query.isEmpty ? null : query);
      final res = await _authedGet(uri, timeout: const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return (data['sessions'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  /// SEC-006: Pendaftaran biometrik wajah resmi melalui backend (fail-closed)
  /// dengan dukungan sesi pendaftaran jangka pendek (`enrollmentSessionId`).
  Future<({bool enrolled, bool duplicate, String? errorMessage})>
      enrollFaceBiometric({
    required Map<String, dynamic> signatureJson,
    String? userId,
    String? enrollmentSessionId,
  }) async {
    if (!isRemoteConfigured) {
      return (
        enrolled: false,
        duplicate: false,
        errorMessage: 'Server verifikasi biometrik belum terhubung.',
      );
    }
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/biometrics/enroll'),
        jsonEncode({
          'signature': signatureJson,
          if (userId != null) 'userId': userId,
          if (enrollmentSessionId != null && enrollmentSessionId.isNotEmpty)
            'enrollmentSessionId': enrollmentSessionId,
        }),
        timeout: const Duration(seconds: 12),
      );
      final data = res.body.isNotEmpty
          ? (jsonDecode(res.body) as Map<String, dynamic>)
          : const <String, dynamic>{};
      if (res.statusCode == 200 && data['enrolled'] == true) {
        return (enrolled: true, duplicate: false, errorMessage: null);
      }
      if (res.statusCode == 409 || data['duplicate'] == true) {
        return (
          enrolled: false,
          duplicate: true,
          errorMessage: data['error'] as String?,
        );
      }
      return (
        enrolled: false,
        duplicate: false,
        errorMessage: (data['error'] as String?) ??
            'Gagal mendaftarkan biometrik wajah di server.',
      );
    } catch (_) {
      return (
        enrolled: false,
        duplicate: false,
        errorMessage: 'Koneksi terputus saat mendaftarkan biometrik wajah.',
      );
    }
  }

  /// SEC-002: Menyelesaikan verifikasi email resmi di server menggunakan verificationProof OTP.
  Future<bool> completeEmailVerification(String verificationProof) async {
    if (!isRemoteConfigured || verificationProof.trim().isEmpty) return false;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/auth/complete-email-verification'),
        jsonEncode({'verificationProof': verificationProof.trim()}),
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return data['verified'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// SEC-014: Menghapus akun dan seluruh data pengguna secara tuntas di backend.
  Future<({bool deleted, bool requiresRecentLogin, String? errorMessage})>
      deleteAccountOnServer() async {
    if (!isRemoteConfigured) {
      return (
        deleted: false,
        requiresRecentLogin: false,
        errorMessage: 'Server tidak terkonfigurasi.',
      );
    }
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/account/delete'),
        jsonEncode(const <String, dynamic>{}),
        timeout: const Duration(seconds: 20),
      );
      final data = res.body.isNotEmpty
          ? (jsonDecode(res.body) as Map<String, dynamic>)
          : const <String, dynamic>{};
      if (res.statusCode == 200 && data['deleted'] == true) {
        return (deleted: true, requiresRecentLogin: false, errorMessage: null);
      }
      return (
        deleted: false,
        requiresRecentLogin: data['requiresRecentLogin'] == true,
        errorMessage: data['error'] as String?,
      );
    } catch (_) {
      return (
        deleted: false,
        requiresRecentLogin: false,
        errorMessage: 'Gagal menghubungi server untuk menghapus akun.',
      );
    }
  }

  /// SEC-007: Mengirim heartbeat pengawasan kamera berkala dengan sequence monotonik.
  Future<void> sendProctoringHeartbeat({
    required String sessionId,
    required int sequenceNumber,
    required bool cameraReady,
    required int faceCount,
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.isEmpty) return;
    try {
      await _authedPost(
        Uri.parse('$_baseUrl/api/assessment/session/heartbeat'),
        jsonEncode({
          'sessionId': sessionId,
          'sequenceNumber': sequenceNumber,
          'cameraReady': cameraReady,
          'faceCount': faceCount,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 6),
      );
    } catch (_) {}
  }

  /// Pemeriksaan duplikasi wajah lintas akun di server (Admin SDK).
  Future<bool> checkFaceDuplicateServerSide({
    required Map<String, dynamic> signatureJson,
    String? userId,
  }) async {
    if (!isRemoteConfigured) return false;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/face/check-duplicate'),
        jsonEncode({
          'signature': signatureJson,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return data['duplicate'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// Autosave draft jawaban ke backend (revision-safe + sinkronisasi currentQuestionIndex).
  Future<DraftSaveOutcome> saveAnswerDraft({
    required String sessionId,
    required String questionId,
    required String answer,
    required int revision,
    int? currentQuestionIndex,
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.isEmpty) {
      return const DraftSaveOutcome(status: DraftSaveStatus.networkError);
    }
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/assessment/session/draft'),
        jsonEncode({
          'sessionId': sessionId,
          'questionId': questionId,
          'answer': answer,
          'revision': revision,
          if (currentQuestionIndex != null)
            'currentQuestionIndex': currentQuestionIndex,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 8),
      );
      final data = res.body.isNotEmpty
          ? (jsonDecode(res.body) as Map<String, dynamic>)
          : const <String, dynamic>{};
      final reason = (data['reason'] as String?) ?? '';
      final persisted = data['savedPermanently'] == true;
      if (res.statusCode == 200 && data['saved'] == true) {
        if (reason == 'idempotent_retry') {
          return DraftSaveOutcome(
            status: DraftSaveStatus.idempotentRetry,
            savedPermanently: persisted,
          );
        }
        if (reason == 'stale_revision_ignored') {
          return DraftSaveOutcome(
            status: DraftSaveStatus.staleRevisionIgnored,
            savedPermanently: persisted,
          );
        }
        return DraftSaveOutcome(
          status: DraftSaveStatus.saved,
          savedPermanently: persisted,
        );
      }
      if (res.statusCode == 409) {
        if (reason == 'deadline_passed') {
          return const DraftSaveOutcome(status: DraftSaveStatus.deadlinePassed);
        }
        return DraftSaveOutcome(
          status: reason == 'group_locked'
              ? DraftSaveStatus.groupLocked
              : DraftSaveStatus.revisionConflict,
        );
      }
      if (res.statusCode == 404) {
        return const DraftSaveOutcome(status: DraftSaveStatus.sessionNotFound);
      }
      return const DraftSaveOutcome(status: DraftSaveStatus.networkError);
    } catch (_) {
      return const DraftSaveOutcome(status: DraftSaveStatus.networkError);
    }
  }

  /// Memulai kelompok kesulitan resmi di server (mengembalikan deadline server,
  /// remainingMs, dan soal kelompok yang baru diungkap / progressive disclosure).
  Future<
      ({
        DateTime? startedAt,
        DateTime? deadline,
        DateTime? serverNow,
        int? remainingMs,
        bool locked,
        bool ok,
        List<AssessmentQuestion> disclosedQuestions,
      })> startCompetencyGroup({
    required String sessionId,
    required QuestionDifficulty difficulty,
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.isEmpty) {
      return (
        startedAt: null,
        deadline: null,
        serverNow: null,
        remainingMs: null,
        locked: false,
        ok: false,
        disclosedQuestions: const <AssessmentQuestion>[],
      );
    }
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/assessment/session/group-start'),
        jsonEncode({
          'sessionId': sessionId,
          'difficulty': difficulty.name,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final startedAtMs = (data['startedAtMs'] as num?)?.toInt();
        final deadlineMs = (data['deadlineAtMs'] as num?)?.toInt() ??
            (data['deadlineMs'] as num?)?.toInt();
        final serverNowMs = (data['serverNowMs'] as num?)?.toInt();
        final remainingMs = (data['remainingMs'] as num?)?.toInt();
        final rawQs = (data['questions'] as List<dynamic>? ?? const []);
        final disclosed = rawQs.whereType<Map<String, dynamic>>().map((map) {
          return AssessmentQuestion(
            id: (map['id'] as String?) ?? 'ai_q',
            topic: (map['topic'] as String?) ?? 'Umum',
            type: (map['type'] as String?) == 'syntaxCompletion'
                ? QuestionType.syntaxCompletion
                : QuestionType.essay,
            difficulty: _parseDifficulty(map['difficulty'] as String?),
            prompt: (map['prompt'] as String?) ?? '',
            hint: (map['hint'] as String?) ?? '',
            expectedKeywords: const <String>[],
            codeBefore: map['codeBefore'] as String?,
            codeAfter: map['codeAfter'] as String?,
          );
        }).toList(growable: false);
        return (
          startedAt: startedAtMs != null
              ? DateTime.fromMillisecondsSinceEpoch(startedAtMs, isUtc: true)
              : null,
          deadline: deadlineMs != null
              ? DateTime.fromMillisecondsSinceEpoch(deadlineMs, isUtc: true)
              : null,
          serverNow: serverNowMs != null
              ? DateTime.fromMillisecondsSinceEpoch(serverNowMs, isUtc: true)
              : null,
          remainingMs: remainingMs,
          locked: data['locked'] == true,
          ok: deadlineMs != null && serverNowMs != null,
          disclosedQuestions: disclosed,
        );
      }
    } catch (_) {}
    return (
      startedAt: null,
      deadline: null,
      serverNow: null,
      remainingMs: null,
      locked: false,
      ok: false,
      disclosedQuestions: const <AssessmentQuestion>[],
    );
  }

  /// Mengumpulkan kelompok kesulitan secara atomik di server (server menghitung durasi resmi).
  Future<int?> submitCompetencyGroup({
    required String sessionId,
    required QuestionDifficulty difficulty,
    required List<Map<String, dynamic>> answers,
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.isEmpty) return null;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/assessment/session/group-submit'),
        jsonEncode({
          'sessionId': sessionId,
          'difficulty': difficulty.name,
          'answers': answers,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 12),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return (data['officialElapsedMs'] as num?)?.toInt();
      }
    } catch (_) {}
    return null;
  }

  /// Mencatat insiden proctoring terdeduplikasi ke sesi server dan mengembalikan status sinkronisasi.
  Future<ProctoringIncidentAck?> recordProctoringIncident({
    required String sessionId,
    required String incidentId,
    required String reason,
    required int durationMs,
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.isEmpty) return null;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/assessment/session/incident'),
        jsonEncode({
          'sessionId': sessionId,
          'incidentId': incidentId,
          'reason': reason,
          'durationMs': durationMs,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return ProctoringIncidentAck(
          accepted: data['accepted'] != false,
          duplicate: data['duplicate'] == true,
          warningCount: (data['warningCount'] as num?)?.toInt() ?? 0,
          sessionStatus: (data['sessionStatus'] as String?) ?? 'IN_PROGRESS',
          disqualified: data['disqualified'] == true,
        );
      }
    } catch (_) {}
    return null;
  }

  /// Memulihkan sesi ujian aktif dengan pemisahan jelas antara notFound, unauthorized, dan networkError.
  Future<SessionRecoveryResponse> recoverSessionDetailed(
    String sessionId, {
    String? userId,
  }) async {
    if (!isRemoteConfigured || sessionId.trim().isEmpty) {
      return const SessionRecoveryResponse(state: SessionRecoveryState.notFound);
    }
    try {
      final uri = Uri.parse('$_baseUrl/api/assessment/session/$sessionId')
          .replace(
            queryParameters: (userId != null && userId.isNotEmpty)
                ? {'userId': userId}
                : null,
          );
      final res = await _authedGet(uri, timeout: const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return SessionRecoveryResponse(
          state: SessionRecoveryState.found,
          data: jsonDecode(res.body) as Map<String, dynamic>,
        );
      }
      if (res.statusCode == 404) {
        return const SessionRecoveryResponse(
          state: SessionRecoveryState.notFound,
        );
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return const SessionRecoveryResponse(
          state: SessionRecoveryState.unauthorized,
          errorMessage: 'Sesi autentikasi kedaluwarsa. Silakan masuk kembali.',
        );
      }
      return const SessionRecoveryResponse(
        state: SessionRecoveryState.networkError,
        errorMessage: 'Server sedang tidak dapat dijangkau. Coba pulihkan kembali.',
      );
    } catch (_) {
      return const SessionRecoveryResponse(
        state: SessionRecoveryState.networkError,
        errorMessage: 'Koneksi terputus saat memulihkan sesi tes. Coba lagi.',
      );
    }
  }

  /// Backward-compatible wrapper untuk recoverSession().
  Future<Map<String, dynamic>?> recoverSession(
    String sessionId, {
    String? userId,
  }) async {
    final res = await recoverSessionDetailed(sessionId, userId: userId);
    return res.data;
  }

  /// Mengevaluasi jawaban Daily Quest oleh backend AI untuk mengidentifikasi
  /// topik yang masih lemah dan topik yang sudah meningkat.
  Future<Map<String, dynamic>?> evaluateDailyQuest({
    required String assignmentId,
    required List<Map<String, dynamic>> answers,
    required int durationSeconds,
    String? userId,
  }) async {
    if (!isRemoteConfigured) return null;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/daily-quest/evaluate'),
        jsonEncode({
          'assignmentId': assignmentId,
          'answers': answers,
          'durationSeconds': durationSeconds,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 22),
      );
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Menghasilkan Daily Quest personal via Gemini AI (atomic claim per user + job + UTC date)
  /// dan mengembalikan assignmentId resmi dari server.
  Future<
      ({
        String assignmentId,
        String utcDateKey,
        List<AssessmentQuestion> questions,
      })?> generateDailyQuest({
    required String userId,
    required String jobApplicationId,
    required CareerTrack track,
    required String companyName,
    required String position,
    required String targetJobRequirements,
    required List<String> weakTopics,
    List<String> improvedTopics = const <String>[],
    required int missedUtcDays,
    required int questionCount,
  }) async {
    if (!isRemoteConfigured) return null;
    try {
      final uri = Uri.parse('$_baseUrl/api/daily-quest/generate');
      final payload = jsonEncode({
        'userId': userId,
        'jobApplicationId': jobApplicationId,
        'track': track.name,
        'companyName': companyName,
        'position': position,
        'targetJobRequirements': targetJobRequirements,
        'weakTopics': weakTopics,
        'improvedTopics': improvedTopics,
        'missedUtcDays': missedUtcDays,
        'questionCount': questionCount,
      });
      var res = await _authedPost(uri, payload, timeout: const Duration(seconds: 22));
      if (res.statusCode == 202) {
        await Future<void>.delayed(const Duration(seconds: 2));
        res = await _authedPost(uri, payload, timeout: const Duration(seconds: 22));
      }
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final assignmentId = (data['id'] as String?) ?? '';
        final utcDateKey = (data['utcDateKey'] as String?) ?? '';
        final raw = (data['questions'] as List<dynamic>? ?? const []);
        final questions = raw.map((e) {
          final m = e as Map<String, dynamic>;
          return AssessmentQuestion(
            id: (m['id'] as String?) ?? 'dq_q',
            topic: (m['topic'] as String?) ?? 'Penguatan Kompetensi',
            type: QuestionType.essay,
            difficulty: _parseDifficulty(m['difficulty'] as String?),
            prompt: (m['prompt'] as String?) ?? '',
            hint: (m['hint'] as String?) ?? '',
            expectedKeywords: const <String>[],
          );
        }).toList(growable: false);
        if (questions.isNotEmpty) {
          return (
            assignmentId: assignmentId,
            utcDateKey: utcDateKey,
            questions: questions,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Menghasilkan materi Review H-1 personal KHUSUS untuk satu lowongan.
  Future<PersonalizedReviewH1Data?> generateReviewH1({
    required String userId,
    required String jobApplicationId,
    required String companyName,
    required String position,
    required String targetJobRequirements,
    required List<Map<String, dynamic>> wrongItems,
    String? interviewTranscript,
    List<String> dailyQuestWeakTopics = const <String>[],
    List<String> dailyQuestImprovedTopics = const <String>[],
    String? interviewDateIso,
  }) async {
    if (!isRemoteConfigured) return null;
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/review-h1/generate'),
        jsonEncode({
          'userId': userId,
          'jobApplicationId': jobApplicationId,
          'companyName': companyName,
          'position': position,
          'targetJobRequirements': targetJobRequirements,
          'wrongItems': wrongItems,
          'interviewTranscript': interviewTranscript ?? '',
          'dailyQuestWeakTopics': dailyQuestWeakTopics,
          'dailyQuestImprovedTopics': dailyQuestImprovedTopics,
          if (interviewDateIso != null) 'interviewDateIso': interviewDateIso,
        }),
        timeout: const Duration(seconds: 22),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawItems = (data['items'] as List<dynamic>? ?? const []);
        final items = rawItems
            .whereType<Map<String, dynamic>>()
            .map((m) => m.map((k, v) => MapEntry(k, v?.toString() ?? '')))
            .toList(growable: false);
        final tips = (data['finalTips'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false);
        return PersonalizedReviewH1Data(items: items, finalTips: tips);
      }
    } catch (_) {}
    return null;
  }

  Future<AssessmentResult> gradeSession({
    required GeneratedAssessmentSession session,
    required List<QuestionAnswerRecord> records,
    required int level,
    bool isFinalCompetencyExam = false,
    Map<QuestionDifficulty, int>? groupElapsedMs,
    bool disqualified = false,
    String? jobApplicationId,
    String? companyName,
    String? position,
    String? requirementsSnapshot,
  }) async {
    final easyMs = groupElapsedMs?[QuestionDifficulty.easy] ?? 0;
    final mediumMs = groupElapsedMs?[QuestionDifficulty.medium] ?? 0;
    final hardMs = groupElapsedMs?[QuestionDifficulty.hard] ?? 0;

    if (disqualified && isFinalCompetencyExam) {
      final breakdown = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: easyMs,
        mediumCorrectCount: 0,
        mediumElapsedMs: mediumMs,
        hardCorrectCount: 0,
        hardElapsedMs: hardMs,
        disqualified: true,
      );
      return AssessmentResult(
        level: level,
        score: 0,
        actualScore: 0.0,
        passed: false,
        terminatedByViolation: true,
        records: records,
        nextRecommendedDifficulty: QuestionDifficulty.medium,
        isFinalCompetencyExam: true,
        scoreBreakdown: breakdown,
        jobApplicationId: jobApplicationId,
        companyName: companyName,
        position: position,
        requirementsSnapshot: requirementsSnapshot,
        completedAtUtc: DateTime.now().toUtc(),
      );
    }

    bool serverSavedPermanently = false;
    bool isStillProcessing = false;
    if (session.isFromAiBackend &&
        session.sessionId != null &&
        isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/assessment/grade');
        final response = await _authedPost(
          uri,
          jsonEncode({
            'sessionId': session.sessionId,
            if (session.sessionToken != null)
              'sessionToken': session.sessionToken,
            'disqualified': disqualified,
            'groupElapsedMs': {
              'easy': easyMs,
              'medium': mediumMs,
              'hard': hardMs,
            },
            'answers': records
                .map(
                  (r) => {
                    'questionId': r.question.id,
                    'answer': r.answer,
                    'elapsedSeconds': r.elapsed.inSeconds,
                    'timedOut': r.timedOut,
                  },
                )
                .toList(),
          }),
          timeout: const Duration(seconds: 25),
        );

        Map<String, dynamic>? finalData;
        if (response.statusCode == 200) {
          finalData = jsonDecode(response.body) as Map<String, dynamic>;
        } else if (response.statusCode == 202) {
          // Penilaian sedang berlangsung di server: polling terbatas dengan exponential backoff.
          isStillProcessing = true;
          for (final delaySec in const [2, 4, 6]) {
            await Future<void>.delayed(Duration(seconds: delaySec));
            final poll = await recoverSessionDetailed(session.sessionId!);
            if (poll.state == SessionRecoveryState.found && poll.data != null) {
              final st = poll.data!['status'] as String?;
              final gr = poll.data!['gradedResult'];
              if ((st == 'GRADED' || st == 'DISQUALIFIED') &&
                  gr is Map<String, dynamic>) {
                finalData = gr;
                isStillProcessing = false;
                break;
              }
            }
          }
        } else if (response.body.isNotEmpty) {
          try {
            final errData = jsonDecode(response.body) as Map<String, dynamic>;
            serverSavedPermanently = errData['savedPermanently'] == true;
          } catch (_) {}
        }

        if (finalData != null) {
          final data = finalData;
          final actualScore =
              (data['actualScore'] as num?)?.toDouble() ??
                  (data['score'] as num?)?.toDouble() ??
                  0.0;
          final score = actualScore.round();
          final passed = data['passed'] as bool? ??
              (isFinalCompetencyExam
                  ? actualScore >= CompetencyExamConfig.passingScore
                  : score >= LevelNode.passingScore);
          final nextDiff = _parseDifficulty(
            data['nextRecommendedDifficulty'] as String?,
          );

          final evalList = (data['evaluations'] as List<dynamic>? ?? const []);
          final evalById = <String, ({bool isCorrect, String? feedback})>{};
          for (final e in evalList) {
            final map = e as Map<String, dynamic>;
            final qId = map['questionId'] as String?;
            if (qId != null) {
              evalById[qId] = (
                isCorrect: map['isCorrect'] as bool? ?? false,
                feedback: map['feedback'] as String?,
              );
            }
          }

          final updatedRecords = records.map((r) {
            final serverEval = evalById[r.question.id];
            if (serverEval == null) return r;
            return QuestionAnswerRecord(
              question: r.question,
              answer: r.answer,
              elapsed: r.elapsed,
              isCorrect: serverEval.isCorrect,
              isSlow: r.isSlow,
              timedOut: r.timedOut,
              aiFeedback: serverEval.feedback,
            );
          }).toList(growable: false);

          final serverFinalExam =
              data['isFinalCompetencyExam'] as bool? ?? isFinalCompetencyExam;
          final serverHardPassed = data['hardGroupPassed'] as bool?;
          final completedAtUtc = data['completedAtUtc'] is String
              ? DateTime.tryParse(data['completedAtUtc'] as String)?.toUtc()
              : DateTime.now().toUtc();

          CompetencyScoreBreakdown? breakdown;
          if (serverFinalExam) {
            // Prioritaskan scoreBreakdown resmi dari backend (menggunakan officialElapsedMs server).
            final serverBd = data['scoreBreakdown'] as Map<String, dynamic>?;
            if (serverBd != null &&
                serverBd['easy'] is Map<String, dynamic> &&
                serverBd['medium'] is Map<String, dynamic> &&
                serverBd['hard'] is Map<String, dynamic>) {
              final eMap = serverBd['easy'] as Map<String, dynamic>;
              final mMap = serverBd['medium'] as Map<String, dynamic>;
              final hMap = serverBd['hard'] as Map<String, dynamic>;
              breakdown = CompetencyScoreCalculator.calculate(
                easyCorrectCount: (eMap['correctCount'] as num?)?.toInt() ?? 0,
                easyElapsedMs:
                    (eMap['elapsedMilliseconds'] as num?)?.toInt() ??
                        CompetencyExamConfig.easy.durationSeconds * 1000,
                mediumCorrectCount:
                    (mMap['correctCount'] as num?)?.toInt() ?? 0,
                mediumElapsedMs:
                    (mMap['elapsedMilliseconds'] as num?)?.toInt() ??
                        CompetencyExamConfig.medium.durationSeconds * 1000,
                hardCorrectCount: (hMap['correctCount'] as num?)?.toInt() ?? 0,
                hardElapsedMs:
                    (hMap['elapsedMilliseconds'] as num?)?.toInt() ??
                        CompetencyExamConfig.hard.durationSeconds * 1000,
                disqualified: disqualified,
              );
            }
          }

          return AssessmentResult(
            sessionId: session.sessionId,
            level: level,
            score: score,
            actualScore: breakdown?.actualFinalScore ?? actualScore,
            passed: breakdown?.passed ?? passed,
            terminatedByViolation: disqualified,
            records: updatedRecords,
            nextRecommendedDifficulty: nextDiff,
            isFinalCompetencyExam: serverFinalExam,
            hardGroupPassed: serverHardPassed,
            scoreBreakdown: breakdown,
            jobApplicationId: jobApplicationId,
            companyName: companyName,
            position: position,
            requirementsSnapshot: requirementsSnapshot,
            completedAtUtc: completedAtUtc,
          );
        }
      } catch (_) {
        // Ditangani aman di bawah.
      }
    }

    // ATURAN INTEGRITAS PENILAIAN RESMI:
    // Baik Tes Kompeten maupun Tes Belajar resmi TIDAK BOLEH membuka progres
    // berdasarkan penilaian lokal/panjang karakter saat layanan AI gagal.
    // Hanya klaim "tersimpan" bila penyimpanan permanen benar-benar terkonfirmasi.
    final honestPendingMessage = isStillProcessing
        ? 'Penilaian sedang berlangsung. Ketuk coba penilaian kembali beberapa detik lagi tanpa mengulang tes.'
        : (serverSavedPermanently
            ? 'Jawaban kamu sudah tersimpan secara permanen. Penilaian tertunda dan dapat dicoba kembali tanpa mengulang tes.'
            : 'Penilaian tertunda. Jawaban belum terkonfirmasi permanen di server — jangan tutup halaman dan ketuk coba penilaian kembali.');
    return AssessmentResult(
      sessionId: session.sessionId,
      level: level,
      score: 0,
      actualScore: 0.0,
      passed: false,
      terminatedByViolation: false,
      records: records,
      nextRecommendedDifficulty: QuestionDifficulty.medium,
      isFinalCompetencyExam: isFinalCompetencyExam,
      pendingGrading: true,
      pendingMessage: honestPendingMessage,
      jobApplicationId: jobApplicationId,
      companyName: companyName,
      position: position,
      requirementsSnapshot: requirementsSnapshot,
      completedAtUtc: DateTime.now().toUtc(),
    );
  }

  /// P0-02 / SEC-004: Memilih atau mengganti bidang karier secara resmi di server
  /// dengan penegakan aturan 0% atau 100% di backend.
  Future<({bool ok, String? errorMessage})> selectCareerTrack({
    required CareerTrack track,
    bool lockTrack = true,
    String? userId,
  }) async {
    if (!isRemoteConfigured) {
      return (ok: true, errorMessage: null);
    }
    try {
      final res = await _authedPost(
        Uri.parse('$_baseUrl/api/tracks/select'),
        jsonEncode({
          'track': track.name,
          'lockTrack': lockTrack,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 12),
      );
      if (res.statusCode == 200) {
        return (ok: true, errorMessage: null);
      }
      final data = res.body.isNotEmpty
          ? (jsonDecode(res.body) as Map<String, dynamic>)
          : const <String, dynamic>{};
      return (
        ok: false,
        errorMessage: data['error'] as String? ?? 'Gagal memilih bidang karier di server.',
      );
    } catch (_) {
      return (ok: false, errorMessage: 'Koneksi ke server pemilihan bidang terputus.');
    }
  }

  /// SEC-006: Meminta sesi pendaftaran biometrik jangka pendek dari server.
  Future<String?> createBiometricEnrollmentSession({String? userId}) async {
    if (!isRemoteConfigured) return null;
    try {
      final uri = Uri.parse('$_baseUrl/api/biometrics/enrollment-session');
      final response = await _authedPost(
        uri,
        jsonEncode({if (userId != null) 'userId': userId}),
        timeout: const Duration(seconds: 10),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['enrollmentSessionId'] as String?;
      }
    } catch (_) {}
    return null;
  }

  /// SEC-008: Memulai sesi wawancara 5 tahap yang dikelola server.
  Future<({String sessionId, List<String> questions})?> startInterviewSession({
    required String jobApplicationId,
    required CareerTrack track,
    String? userId,
  }) async {
    if (!isRemoteConfigured) return null;
    try {
      final uri = Uri.parse('$_baseUrl/api/interview/session/start');
      final response = await _authedPost(
        uri,
        jsonEncode({
          'jobApplicationId': jobApplicationId,
          'track': track.name,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 12),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final id = data['interviewSessionId'];
        final raw = data['officialQuestions'];
        if (id is! String || id.isEmpty || raw is! List ||
            raw.length != 5 || raw.any((q) => q is! String || q.trim().isEmpty)) {
          return null;
        }
        return (sessionId: id, questions: raw.cast<String>());
      }
    } catch (_) {}
    return null;
  }

  /// SEC-008: Mengirimkan 1 tahap wawancara (0..4) ke state machine server.
  Future<bool> submitInterviewStage({
    required String interviewSessionId,
    required int stageIndex,
    required String question,
    required String transcript,
    String? userId,
  }) async {
    if (!isRemoteConfigured) return false;
    try {
      final uri = Uri.parse('$_baseUrl/api/interview/session/stage-submit');
      final response = await _authedPost(
        uri,
        jsonEncode({
          'interviewSessionId': interviewSessionId,
          'stageIndex': stageIndex,
          'question': question,
          'transcript': transcript,
          if (userId != null) 'userId': userId,
        }),
        timeout: const Duration(seconds: 12),
      );
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<InterviewEvaluation> evaluateInterview({
    required CareerTrack track,
    required String question,
    required String transcript,
    int? cameraFocusPercent,
    int totalDurationSeconds = 0,
    String? jobApplicationId,
    String? interviewSessionId,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/interview/evaluate');
        final response = await _authedPost(
          uri,
          jsonEncode({
            'track': track.fullName,
            'question': question,
            'transcript': transcript,
            if (jobApplicationId != null) 'jobApplicationId': jobApplicationId,
            if (interviewSessionId != null && interviewSessionId.isNotEmpty)
              'interviewSessionId': interviewSessionId,
            'cameraFocusPercent': cameraFocusPercent,
            'totalDurationSeconds': totalDurationSeconds,
          }),
          timeout: const Duration(seconds: 20),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final hasCamera =
              data['cameraFocusMeasured'] as bool? ??
                  (cameraFocusPercent != null);
          return InterviewEvaluation(
            question: question,
            transcript: transcript,
            contentScore: (data['contentScore'] as num?)?.round() ?? 0,
            fluencyScore: (data['fluencyScore'] as num?)?.round() ?? 0,
            confidenceScore: (data['confidenceScore'] as num?)?.round() ?? 0,
            cameraFocusScore: hasCamera
                ? ((data['cameraFocusScore'] as num?)?.round() ??
                    cameraFocusPercent ??
                    0)
                : 0,
            feedback: data['feedback'] as String? ??
                'Jawaban sudah dievaluasi oleh AI Veruji.',
            strengths: (data['strengths'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[],
            weaknesses: (data['weaknesses'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[],
            betterAnswerExample: data['betterAnswerExample'] as String?,
            practiceRecommendation: data['practiceRecommendation'] as String?,
            cameraFocusMeasured: hasCamera,
            isMeasurementIncomplete: false,
            evaluationStatus:
                (data['evaluationStatus'] as String?) ?? 'EVALUATED',
            jobApplicationId: jobApplicationId,
            completedAtUtc: data['completedAtUtc'] is String
                ? DateTime.tryParse(data['completedAtUtc'] as String)?.toUtc()
                : DateTime.now().toUtc(),
          );
        }
      } catch (_) {
        // Ditangani jujur di bawah tanpa nilai palsu.
      }
    }

    // JANGAN menghasilkan nilai buatan/hardcoded (mis. confidence 84) saat layanan AI gagal.
    return InterviewEvaluation(
      question: question,
      transcript: transcript,
      contentScore: 0,
      fluencyScore: 0,
      confidenceScore: 0,
      cameraFocusScore: cameraFocusPercent ?? 0,
      cameraFocusMeasured: cameraFocusPercent != null,
      isMeasurementIncomplete: true,
      evaluationStatus: 'PENDING_EVALUATION',
      jobApplicationId: jobApplicationId,
      completedAtUtc: DateTime.now().toUtc(),
      feedback:
          'Transkrip jawaban kamu sudah tersimpan, namun evaluasi AI sedang tertunda. Ketuk coba evaluasi kembali tanpa mengulang wawancara.',
    );
  }

  Future<void> reportQuestion(String questionId) async {
    if (!isRemoteConfigured) return;
    try {
      await _authedPost(
        Uri.parse('$_baseUrl/api/questions/report'),
        jsonEncode({'questionId': questionId}),
        timeout: const Duration(seconds: 6),
      );
    } catch (_) {
      // Abaikan error jaringan untuk pelaporan latar belakang.
    }
  }

  /// Menghasilkan 5 soal wawancara acak yang berbeda-beda tiap sesi/user,
  /// diselaraskan dengan bidang yang dilamar & persyaratan lowongan target.
  List<String> generateRandomizedInterviewQuestions({
    required CareerTrack track,
    String? targetJobRequirements,
    String? targetCompany,
    String? targetPosition,
    int count = 5,
  }) {
    final rng = Random();
    final pool = List<String>.from(
      switch (track) {
        CareerTrack.frontend => const [
            'Bagaimana Anda memastikan tampilan web tetap nyaman, cepat, dan mudah dibaca di layar ponsel maupun desktop?',
            'Jelaskan cara Anda mengelola state aplikasi web agar komponen tidak sering re-render tanpa perlu.',
            'Bagaimana pendekatan Anda saat menerjemahkan desain Figma menjadi halaman web yang aksesibel untuk pengguna keyboard dan pembaca layar?',
            'Ceritakan cara Anda mendebug bug layout CSS atau masalah responsivitas yang hanya muncul di perangkat tertentu.',
            'Bagaimana Anda mengoptimalkan waktu muat halaman web (Core Web Vitals / LCP) yang memiliki banyak gambar dan aset?',
            'Apa perbedaan penanganan asynchronous data fetching dengan error state dan loading skeleton yang baik menurut Anda?',
            'Bagaimana Anda menjaga struktur komponen frontend tetap rapi dan mudah dirawat saat fitur terus bertambah?',
          ],
        CareerTrack.backend => const [
            'Bagaimana cara Anda menjaga keamanan endpoint API, autentikasi pengguna, dan kerahasiaan kunci layanan eksternal?',
            'Jelaskan bagaimana Anda merancang struktur skema database dan indeks agar kueri tetap cepat saat data bertambah besar.',
            'Bagaimana strategi Anda menangani kegagalan layanan pihak ketiga (timeout, rate limit, atau server error) di sisi backend?',
            'Ceritakan cara Anda memvalidasi input pengguna di server untuk mencegah celah keamanan seperti injeksi data.',
            'Bagaimana Anda menentukan kapan harus menggunakan caching dan bagaimana menjaga data cache tetap sinkron?',
            'Apa langkah yang Anda lakukan saat menemukan endpoint API yang lambat di lingkungan produksi?',
            'Bagaimana Anda merancang respons error API yang konsisten dan mudah dipahami oleh tim frontend/mobile?',
          ],
        CareerTrack.mobile => const [
            'Bagaimana Anda menjaga performa aplikasi mobile tetap 60 FPS saat menampilkan daftar data yang sangat panjang dan gambar?',
            'Jelaskan arsitektur pemisahan UI, logika bisnis, dan lapisan data yang biasa Anda terapkan pada proyek mobile.',
            'Bagaimana Anda menangani kondisi jaringan tidak stabil atau offline pada aplikasi mobile agar pengalaman pengguna tetap aman?',
            'Ceritakan cara Anda mengelola izin perangkat sensitif seperti kamera, mikrofon, dan penyimpanan agar transparan bagi pengguna.',
            'Bagaimana pendekatan Anda saat menguji alur penting aplikasi mobile sebelum merilis versi baru?',
            'Apa langkah Anda untuk mendeteksi dan memperbaiki masalah kebocoran memori atau tampilan overflow di berbagai ukuran layar?',
            'Bagaimana Anda mengamankan data lokal dan sesi login pengguna pada perangkat mobile?',
          ],
        CareerTrack.uiux => const [
            'Bagaimana proses Anda saat pengguna terlihat bingung pada alur layar utama di sesi uji kegunaan prototipe?',
            'Jelaskan cara Anda menyeimbangkan kebutuhan bisnis dengan kenyamanan serta aksesibilitas pengguna awam.',
            'Bagaimana Anda menyusun arsitektur informasi dan hierarki visual untuk layar yang memiliki banyak data penting?',
            'Ceritakan bagaimana Anda melakukan handoff desain dan spesifikasi komponen kepada tim developer agar hasil akhir presisi.',
            'Bagaimana Anda menentukan ukuran target sentuh, kontras warna, dan umpan balik interaksi pada desain aplikasi mobile?',
            'Apa metode riset cepat yang Anda pilih ketika waktu pengembangan terbatas namun keputusan desain tetap harus berbasis data?',
            'Bagaimana Anda mengevaluasi apakah revisi desain yang dibuat benar-benar memecahkan masalah pengguna?',
          ],
      },
    )..shuffle(rng);

    final selected = pool.take(count).toList();

    // Sisipkan soal khusus yang langsung mengacu pada persyaratan lowongan perusahaan target!
    final req = targetJobRequirements?.trim() ?? '';
    if (req.isNotEmpty) {
      final roleLabel = (targetPosition != null && targetPosition.isNotEmpty)
          ? targetPosition
          : track.fullName;
      final companyLabel = (targetCompany != null && targetCompany.isNotEmpty)
          ? ' di $targetCompany'
          : '';
      final reqSnippet = req.length > 130 ? '${req.substring(0, 130)}...' : req;
      selected[0] =
          'Untuk posisi $roleLabel$companyLabel, lowongan mensyaratkan: "$reqSnippet". Jelaskan pengalaman atau proyek nyata Anda yang paling membuktikan kesiapan pada syarat tersebut.';
      if (selected.length >= 3) {
        selected[2] =
            'Dari persyaratan $roleLabel$companyLabel tersebut, bagian teknis mana yang paling Anda kuasai dan bagian mana yang sedang Anda perkuat? Jelaskan rencana belajarnya.';
      }
    }

    return selected;
  }

  /// Memindai foto/screenshot lowongan kerja menggunakan AI untuk mengekstrak
  /// nama perusahaan, posisi, bidang, dan daftar job requirements spesifik.
  Future<ScannedJobRequirement> scanJobRequirementImage({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    required CareerTrack fallbackTrack,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/jobs/scan-screenshot');
        final response = await _authedPost(
          uri,
          jsonEncode({
            'fileName': fileName,
            'mimeType': mimeType,
            'base64Data': base64Encode(bytes),
          }),
          timeout: const Duration(seconds: 25),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final reqs = (data['keyRequirements'] as List<dynamic>? ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false);
          return ScannedJobRequirement(
            companyName: (data['companyName'] as String?)?.trim().isNotEmpty ==
                    true
                ? (data['companyName'] as String).trim()
                : 'Perusahaan Target',
            position:
                (data['position'] as String?)?.trim().isNotEmpty == true
                    ? (data['position'] as String).trim()
                    : 'Junior ${fallbackTrack.fullName}',
            track: _parseTrack(data['track'] as String?),
            requirementsSummary:
                (data['requirementsSummary'] as String?)?.trim().isNotEmpty ==
                        true
                    ? (data['requirementsSummary'] as String).trim()
                    : reqs.join(', '),
            keyRequirements: reqs,
          );
        }
      } catch (_) {
        // Jangan membuat ekstraksi lowongan palsu dari nama file!
      }
    }

    throw Exception(
      'Layanan AI scan foto lowongan sedang tidak tersedia. Silakan coba lagi atau masukkan kriteria lowongan secara manual.',
    );
  }

  Future<CareerRecommendation> analyzeCvFile({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/cv/analyze');
        final response = await _authedPost(
          uri,
          jsonEncode({
            'fileName': fileName,
            'mimeType': mimeType,
            'base64Data': base64Encode(bytes),
          }),
          timeout: const Duration(seconds: 25),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final primary = _parseTrack(data['primaryTrack'] as String?);
          var alternative = _parseTrack(data['alternativeTrack'] as String?);
          if (alternative == primary) {
            alternative = primary == CareerTrack.frontend
                ? CareerTrack.uiux
                : CareerTrack.frontend;
          }
          final skills = (data['detectedSkills'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .where((e) => e.trim().isNotEmpty)
              .toList(growable: false);
          final strengths = (data['strengths'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .where((e) => e.trim().isNotEmpty)
              .toList(growable: false);
          final improvements =
              (data['improvementAreas'] as List<dynamic>? ?? const [])
                  .map((e) => e.toString())
                  .where((e) => e.trim().isNotEmpty)
                  .toList(growable: false);

          return CareerRecommendation(
            sourceLabel: 'Analisis CV AI · $fileName',
            primaryTrack: primary,
            alternativeTrack: alternative,
            primaryMatchPercent:
                (data['primaryMatchPercent'] as num?)?.toInt().clamp(60, 98) ??
                    88,
            alternativeMatchPercent: (data['alternativeMatchPercent'] as num?)
                    ?.toInt()
                    .clamp(50, 88) ??
                74,
            educationSummary: data['educationSummary'] as String?,
            experienceSummary: data['experienceSummary'] as String?,
            detectedFieldSummary: data['detectedFieldSummary'] as String?,
            summary: data['summary'] as String? ??
                'Berkas CV berhasil dianalisis secara mendalam.',
            detectedSkills: skills.isEmpty ? const ['Analisis CV'] : skills,
            strengths: strengths,
            improvementAreas: improvements,
          );
        }
      } catch (_) {
        // Jangan membuat rekomendasi palsu dari nama file atau raw byte PDF!
      }
    }

    throw Exception(
      'Layanan analisis CV AI sedang tidak tersedia. Silakan coba lagi, atau gunakan Tes Minat & Bakat / pilih bidang secara manual.',
    );
  }

  CareerTrack _parseTrack(String? raw) {
    return switch (raw) {
      'backend' => CareerTrack.backend,
      'mobile' => CareerTrack.mobile,
      'uiux' => CareerTrack.uiux,
      _ => CareerTrack.frontend,
    };
  }

  QuestionDifficulty _parseDifficulty(String? raw) {
    return switch (raw) {
      'easy' => QuestionDifficulty.easy,
      'hard' => QuestionDifficulty.hard,
      _ => QuestionDifficulty.medium,
    };
  }
}
