import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/competency_scoring.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/home/domain/utc_daily_quest_engine.dart';
import 'package:langkah_karier/features/level_map/data/level_mock_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/face_profile_storage.dart';

/// State utama Veruji dimulai dari kondisi nol dan tersinkronisasi ke Cloud Firestore.
class AppState extends ChangeNotifier {
  AppState({
    AiAssessmentRepository? aiRepository,
    FaceProfileStorage? faceStorage,
    VerujiFirebaseService? firebaseService,
  })  : aiRepository = aiRepository ?? AiAssessmentRepository(),
        _faceStorage = faceStorage ?? const FaceProfileStorage(),
        _firebase = firebaseService ?? VerujiFirebaseService() {
    loadPersistedFaceProfile();
    this.aiRepository.setIdTokenProvider(
      ({forceRefresh = false}) =>
          _firebase.getIdToken(forceRefresh: forceRefresh),
    );
    this.aiRepository.setAppCheckTokenProvider(
      ({forceRefresh = false}) =>
          _firebase.getAppCheckToken(forceRefresh: forceRefresh),
    );

    // Pulihkan sesi login secara sinkron sejak frame pertama agar pengguna yang
    // belum logout langsung masuk Beranda (tidak pernah diminta daftar/login ulang).
    final existingUser = _firebase.currentUser;
    if (existingUser != null) {
      _isAuthenticated = true;
      _userEmail = existingUser.email ?? '';
      if ((existingUser.displayName ?? '').isNotEmpty) {
        _userName = existingUser.displayName!;
      }
      unawaited(_hydrateFromFirestore(existingUser.uid));
    }

    _authSubscription = _firebase.authStateChanges.listen((user) {
      if (user != null) {
        // Jangan otomatis masuk ke Beranda jika pengguna masih berada di alur
        // registrasi / verifikasi OTP / registrasi wajah!
        if (_onboardingInProgress) {
          _userEmail = user.email ?? _userEmail;
          return;
        }
        final needsHydrate = !_isAuthenticated ||
            _lastHydratedUid != user.uid;
        _isAuthenticated = true;
        _userEmail = user.email ?? _userEmail;
        if ((user.displayName ?? '').isNotEmpty && _userName.isEmpty) {
          _userName = user.displayName!;
        }
        notifyListeners();
        if (needsHydrate) {
          unawaited(_hydrateFromFirestore(user.uid));
        }
      }
    });
  }

  final AiAssessmentRepository aiRepository;
  final FaceProfileStorage _faceStorage;
  final VerujiFirebaseService _firebase;
  StreamSubscription<dynamic>? _authSubscription;
  bool _isHydrating = false;
  bool _onboardingInProgress = false;
  String? _lastHydratedUid;

  bool _isAuthenticated = false;
  String _userName = '';
  String _userEmail = '';
  CareerTrack? _selectedTrack;
  bool _isTrackLocked = false;
  int _unlockedLevel = 1;
  bool _reduceMotion = false;
  bool _dailyQuestCompleted = false;
  Duration? _lastDailyQuestDuration;
  int _recentUnlockRevision = 0;
  int? _justUnlockedLevel;

  bool _faceRegistered = false;
  RegisteredFaceProfile? _registeredFaceProfile;
  bool _deviceVerified = false;
  String? _uploadedCvName;
  String? _pendingEmailVerificationProof;

  void setPendingEmailVerificationProof(String? proof) {
    _pendingEmailVerificationProof = proof?.trim();
  }

  QuestionDifficulty _adaptiveDifficulty = QuestionDifficulty.medium;
  CareerRecommendation? _latestRecommendation;
  InterviewEvaluation? _latestInterview;
  final Map<String, InterviewEvaluation> _interviewsByAppId =
      <String, InterviewEvaluation>{};
  final Map<String, String> _activeCompetencySessions = <String, String>{};
  final Map<String, List<String>> _dailyQuestWeakTopicsByAppId =
      <String, List<String>>{};

  final Map<CareerTrack, TrackProgress> _trackProgressMap =
      <CareerTrack, TrackProgress>{};
  final Map<int, int> _bestScores = <int, int>{};
  final List<String> _retrainTopics = <String>[];
  final List<String> _reportedQuestionIds = <String>[];
  final List<String> _appealedLevels = <String>[];
  final List<JobApplication> _applications = <JobApplication>[];
  final List<AssessmentAttemptHistory> _attemptHistory =
      <AssessmentAttemptHistory>[];
  final List<String> _notifications = <String>[];
  DateTime? _lastServerUtcNow;
  DateTime? _lastServerUtcFetchedAt;

  bool get isAuthenticated => _isAuthenticated;
  bool get isHydrating => _isHydrating;
  bool get isFirebaseSignedIn =>
      _firebase.isReady && _firebase.currentUser != null;
  String? get currentUserId => _firebase.currentUid;
  String get userName => _userName;
  String get userEmail => _userEmail;
  CareerTrack? get selectedTrack => _selectedTrack;
  bool get hasSelectedTrack => _selectedTrack != null;
  bool get isTrackLocked => _isTrackLocked;
  int get unlockedLevel => _unlockedLevel;
  bool get reduceMotion => _reduceMotion;
  bool get dailyQuestCompleted => _dailyQuestCompleted;
  Duration? get lastDailyQuestDuration => _lastDailyQuestDuration;
  int get recentUnlockRevision => _recentUnlockRevision;
  int? get justUnlockedLevel => _justUnlockedLevel;
  bool get faceRegistered => _faceRegistered;
  RegisteredFaceProfile? get registeredFaceProfile => _registeredFaceProfile;
  bool get deviceVerified => _deviceVerified;
  String? get uploadedCvName => _uploadedCvName;
  QuestionDifficulty get adaptiveDifficulty => _adaptiveDifficulty;
  CareerRecommendation? get latestRecommendation => _latestRecommendation;
  InterviewEvaluation? get latestInterview => _latestInterview;

  /// Mengambil riwayat wawancara terbaru KHUSUS untuk satu lowongan tanpa tercampur perusahaan lain.
  InterviewEvaluation? getLatestInterviewForApplication(String? applicationId) {
    if (applicationId == null || applicationId.trim().isEmpty) return null;
    final scoped = _interviewsByAppId[applicationId];
    if (scoped != null) return scoped;
    if (_latestInterview?.jobApplicationId == applicationId) {
      return _latestInterview;
    }
    return null;
  }

  String? activeSessionIdForJob(String? jobApplicationId) {
    final key = (jobApplicationId == null || jobApplicationId.trim().isEmpty)
        ? 'default'
        : jobApplicationId;
    return _activeCompetencySessions[key];
  }

  void setActiveCompetencySession(String? jobApplicationId, String? sessionId) {
    final key = (jobApplicationId == null || jobApplicationId.trim().isEmpty)
        ? 'default'
        : jobApplicationId;
    if (sessionId == null || sessionId.trim().isEmpty) {
      _activeCompetencySessions.remove(key);
    } else {
      _activeCompetencySessions[key] = sessionId;
    }
    notifyListeners();
    _syncToFirestore();
  }

  List<String> dailyQuestWeakTopicsFor(String? jobApplicationId) {
    if (jobApplicationId == null || jobApplicationId.trim().isEmpty) {
      return const <String>[];
    }
    final app = applicationById(jobApplicationId);
    final merged = <String>{
      ...?app?.dailyQuestWeakTopics,
      ...?_dailyQuestWeakTopicsByAppId[jobApplicationId],
    };
    return List<String>.unmodifiable(merged);
  }

  List<String> dailyQuestImprovedTopicsFor(String? jobApplicationId) {
    if (jobApplicationId == null || jobApplicationId.trim().isEmpty) {
      return const <String>[];
    }
    final app = applicationById(jobApplicationId);
    return List<String>.unmodifiable(
      app?.dailyQuestImprovedTopics ?? const <String>[],
    );
  }

  /// Memperbarui topik lemah & topik yang sudah dikuasai per lowongan secara persisten
  /// (topik yang sudah meningkat tidak dipertahankan sebagai kelemahan permanen).
  void saveDailyQuestWeakTopics(
    String? jobApplicationId,
    List<String> topics, {
    List<String> improvedTopics = const <String>[],
  }) {
    if (jobApplicationId == null || jobApplicationId.trim().isEmpty) return;
    final improvedNorm =
        improvedTopics.map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toSet();
    final idx = _applications.indexWhere((a) => a.id == jobApplicationId);
    final existingWeak = idx != -1
        ? _applications[idx].dailyQuestWeakTopics
        : (_dailyQuestWeakTopicsByAppId[jobApplicationId] ?? const <String>[]);
    final existingImproved = idx != -1
        ? _applications[idx].dailyQuestImprovedTopics
        : const <String>[];

    final nextWeak = <String>[
      for (final w in existingWeak)
        if (!improvedNorm.contains(w.trim().toLowerCase())) w,
      for (final w in topics)
        if (w.trim().isNotEmpty && !improvedNorm.contains(w.trim().toLowerCase()))
          w.trim(),
    ].toSet().take(50).toList();

    final nextImproved = <String>{
      ...existingImproved,
      ...improvedTopics.map((e) => e.trim()).where((e) => e.isNotEmpty),
    }.take(50).toList();

    _dailyQuestWeakTopicsByAppId[jobApplicationId] = nextWeak;
    if (idx != -1) {
      final updated = _applications[idx].copyWith(
        dailyQuestWeakTopics: nextWeak,
        dailyQuestImprovedTopics: nextImproved,
      );
      _applications[idx] = updated;
      _persistApplication(updated);
    }
    notifyListeners();
  }

  List<JobApplication> get applications =>
      List<JobApplication>.unmodifiable(_applications);

  List<AssessmentAttemptHistory> get attemptHistory =>
      List<AssessmentAttemptHistory>.unmodifiable(_attemptHistory);

  List<String> get notifications => List<String>.unmodifiable(_notifications);

  JobApplication? get nextInterviewApplication {
    for (final app in _applications) {
      if (app.status == ApplicationStatus.interview) return app;
    }
    return null;
  }

  bool get hasUpcomingInterview => nextInterviewApplication != null;

  int get completedLevelCount => _bestScores.values
      .where((score) => score >= LevelNode.passingScore)
      .length;

  /// Tes Kompeten terbuka setelah menyelesaikan minimal 6 bab (60%) pada bidang aktif.
  /// Pembukaan Tes Kompeten TIDAK membuka akses pergantian bidang.
  bool get isFinalCompetencyUnlocked =>
      completedLevelCount >= CompetencyExamConfig.requiredCompletedChapters;

  /// Pergantian bidang hanya diizinkan saat progres 0% (belum mulai belajar)
  /// atau setelah menyelesaikan seluruh 10 bab (100%).
  bool get canSwitchTrack {
    if (_selectedTrack == null) return true;
    if (completedLevelCount >= CompetencyExamConfig.totalChapters) return true;
    return !_isTrackLocked && completedLevelCount == 0;
  }

  /// Perkiraan waktu server UTC saat ini (menggunakan offset server bila sudah diambil).
  DateTime get effectiveServerUtcNow {
    if (_lastServerUtcNow != null && _lastServerUtcFetchedAt != null) {
      final elapsed = DateTime.now().difference(_lastServerUtcFetchedAt!);
      return _lastServerUtcNow!.add(elapsed);
    }
    return DateTime.now().toUtc();
  }

  /// Sinkronisasi waktu UTC resmi dari backend agar perubahan jam perangkat tidak memanipulasi Daily Quest.
  Future<DateTime> syncServerUtcTime() async {
    final serverUtc = await aiRepository.fetchServerUtcTime();
    if (serverUtc != null) {
      _lastServerUtcNow = serverUtc.toUtc();
      _lastServerUtcFetchedAt = DateTime.now();
      notifyListeners();
      return _lastServerUtcNow!;
    }
    return effectiveServerUtcNow;
  }

  JobApplication? applicationById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final app in _applications) {
      if (app.id == id) return app;
    }
    return null;
  }

  /// Daftar lowongan milik pengguna yang memenuhi syarat Tes Wawancara resmi
  /// (Tes Kompeten lulus dengan nilai aktual >= 90).
  List<JobApplication> get interviewEligibleApplications => _applications
      .where(
        (app) =>
            app.competencyPassed &&
            (app.latestCompetencyScore == null ||
                app.latestCompetencyScore! >=
                    CompetencyExamConfig.passingScore),
      )
      .toList(growable: false);

  /// Daftar lowongan yang memenuhi syarat Daily Quest UTC hari ini.
  List<JobApplication> dailyQuestEligibleApplications({
    DateTime? serverNowUtc,
  }) =>
      _applications
          .where(
            (app) => dailyQuestAvailabilityFor(
              applicationId: app.id,
              serverNowUtc: serverNowUtc,
            ).isUnlocked,
          )
          .toList(growable: false);

  /// Tes Wawancara resmi WAJIB menggunakan [applicationId] yang eksplisit & valid
  /// milik pengguna dan lulus Tes Kompeten (nilai aktual >= 90).
  /// Tidak boleh menggunakan fallback kelulusan sembarang lowongan.
  bool isInterviewUnlockedForApplication(String? applicationId) {
    if (applicationId == null || applicationId.trim().isEmpty) return false;
    final app = applicationById(applicationId);
    if (app == null || !app.competencyPassed) return false;
    if (app.latestCompetencyScore != null &&
        app.latestCompetencyScore! < CompetencyExamConfig.passingScore) {
      return false;
    }
    return true;
  }

  /// Evaluasi ketersediaan Daily Quest berdasarkan UTC server untuk lowongan tertentu.
  /// Wajib merujuk pada [applicationId] yang eksplisit (tidak otomatis mengambil lowongan lain).
  DailyQuestAvailability dailyQuestAvailabilityFor({
    String? applicationId,
    DateTime? serverNowUtc,
  }) {
    final app = (applicationId != null && applicationId.trim().isNotEmpty)
        ? applicationById(applicationId)
        : null;
    final nowUtc = (serverNowUtc ?? effectiveServerUtcNow).toUtc();

    if (app == null) {
      return UtcDailyQuestEngine.evaluate(
        competencyPassed: false,
        interviewCompleted: false,
        competencyCompletedAtUtc: null,
        interviewCompletedAtUtc: null,
        persistedFirstAvailableAtUtc: null,
        completedUtcDateKeys: const <String>[],
        serverNowUtc: nowUtc,
      );
    }

    return UtcDailyQuestEngine.evaluate(
      competencyPassed: app.competencyPassed,
      interviewCompleted: app.interviewCompleted,
      competencyCompletedAtUtc: app.competencyCompletedAtUtc,
      interviewCompletedAtUtc: app.interviewCompletedAtUtc,
      persistedFirstAvailableAtUtc: app.firstDailyQuestAvailableAtUtc,
      completedUtcDateKeys: app.dailyQuestCompletedDatesUtc,
      serverNowUtc: nowUtc,
    );
  }

  /// Review H-1 terbuka 1 hari sebelum jadwal wawancara perusahaan pada Job Tracker.
  bool isH1ReviewAvailableFor(JobApplication app, {DateTime? now}) {
    if (app.interviewDate != null) {
      return UtcDailyQuestEngine.isH1ReviewAvailable(
        companyInterviewDate: app.interviewDate,
        now: now ?? DateTime.now(),
      );
    }
    return app.status == ApplicationStatus.interview;
  }

  /// Menyimpan snapshot progres bidang aktif ke peta independen per bidang.
  void _snapshotCurrentTrackProgress() {
    final active = _selectedTrack;
    if (active == null) return;
    _trackProgressMap[active] = TrackProgress(
      unlockedLevel: _unlockedLevel,
      isTrackLocked: _isTrackLocked,
      adaptiveDifficulty: _adaptiveDifficulty,
      bestScores: Map<int, int>.from(_bestScores),
      retrainTopics: List<String>.from(_retrainTopics),
    );
  }

  /// Memuat progres independen milik [track] (0% jika belum pernah dipelajari).
  void _loadTrackProgress(CareerTrack track) {
    final saved = _trackProgressMap[track];
    _bestScores.clear();
    _retrainTopics.clear();
    if (saved != null) {
      _unlockedLevel = saved.unlockedLevel.clamp(1, 10);
      _isTrackLocked = saved.isTrackLocked;
      _adaptiveDifficulty = saved.adaptiveDifficulty;
      _bestScores.addAll(saved.bestScores);
      _retrainTopics.addAll(saved.retrainTopics);
    } else {
      _unlockedLevel = 1;
      _isTrackLocked = false;
      _adaptiveDifficulty = QuestionDifficulty.medium;
    }
    _justUnlockedLevel = null;
  }

  TrackProgress? progressForTrack(CareerTrack track) {
    if (track == _selectedTrack) {
      _snapshotCurrentTrackProgress();
    }
    return _trackProgressMap[track];
  }

  List<String> get retrainTopics => List<String>.unmodifiable(_retrainTopics);

  List<LevelNode> get levels {
    final track = _selectedTrack;
    if (track == null) return const <LevelNode>[];
    final blueprints = LevelMockData.blueprintsFor(track);
    return blueprints.map((bp) {
      final score = _bestScores[bp.level];
      final isPassed = score != null && score >= LevelNode.passingScore;
      final LevelStatus status;
      if (isPassed) {
        status = LevelStatus.completed;
      } else if (bp.level <= _unlockedLevel) {
        status = LevelStatus.unlocked;
      } else {
        status = LevelStatus.locked;
      }

      return LevelNode(
        level: bp.level,
        title: bp.title,
        topicSummary: bp.topicSummary,
        status: status,
        bestScore: score,
      );
    }).toList(growable: false);
  }

  /// Menjalankan autentikasi akun Google melalui Firebase Auth.
  Future<({String? email, String? displayName, String? error})>
      authenticateWithGoogle() {
    return _firebase.signInWithGoogleOAuth();
  }

  /// Memeriksa apakah alamat email sudah terdaftar di `email_registry`.
  Future<bool> isEmailAlreadyRegistered(String email) {
    return _firebase.isEmailRegistered(email);
  }

  /// Memeriksa apakah akun Google yang sedang aktif sudah terdaftar di VERUJI.
  Future<bool> checkCurrentAccountAlreadyRegistered() {
    return _firebase.isCurrentAccountAlreadyRegistered();
  }

  /// Keluar diam-diam dari sesi Auth sementara (mis. saat pendaftaran ditolak karena email sudah dipakai).
  Future<void> signOutSilently() async {
    await _firebase.signOut();
  }

  /// Masuk melalui Firebase Auth dengan status rinci (`accountNotFound` / `wrongPassword` / `success`)
  /// lalu memuat seluruh progres tersimpan milik pengguna dari Cloud Firestore
  /// SEBELUM melakukan sinkronisasi balik (mencegah overwrite data kosong).
  Future<FirebaseSignInResult> signInWithFirebaseDetailed({
    required String email,
    required String password,
  }) async {
    if (!_firebase.isReady) {
      await _firebase.initialize();
    }
    if (!_firebase.isReady) {
      final errCode = _firebase.lastInitError;
      return FirebaseSignInResult(
        status: FirebaseSignInStatus.error,
        message: errCode != null
            ? 'Layanan autentikasi belum siap ($errCode). Muat ulang halaman atau matikan pemblokir konten Safari.'
            : 'Layanan autentikasi belum siap. Periksa koneksi internet Anda.',
      );
    }
    final result = await _firebase.signInWithEmailDetailed(
      email: email,
      password: password,
    );
    if (!result.isSuccess) return result;

    _resetInMemoryProgress();
    _isAuthenticated = true;
    _userEmail = email.trim().toLowerCase();
    final displayName = _firebase.currentUser?.displayName;
    if (displayName != null && displayName.trim().isNotEmpty) {
      _userName = displayName.trim();
    } else if (_userEmail.contains('@')) {
      _userName = _userEmail.split('@').first;
    }

    final uid = _firebase.currentUid;
    if (uid != null) {
      await _hydrateFromFirestore(uid);
      _syncToFirestore();
    }
    notifyListeners();
    return result;
  }

  /// Masuk melalui Firebase Auth (email + kata sandi dicocokkan dengan database)
  /// lalu memuat seluruh progres tersimpan milik pengguna dari Cloud Firestore.
  Future<String?> signInWithFirebase({
    required String email,
    required String password,
  }) async {
    final result = await signInWithFirebaseDetailed(
      email: email,
      password: password,
    );
    return result.isSuccess ? null : result.message;
  }

  /// Mendaftar akun baru di Firebase Auth lalu menyinkronkan profil awal ke Cloud Firestore.
  Future<String?> registerWithFirebase({
    required String name,
    required String email,
    required String password,
  }) async {
    if (_firebase.isReady) {
      final error = await _firebase.registerWithEmail(
        name: name,
        email: email,
        password: password,
      );
      if (error != null) return error;
    }
    signIn(email: email, name: name);
    _syncToFirestore();
    return null;
  }

  /// Menyimpan profil & menautkan kata sandi akun ke Firebase Auth pada tahap
  /// Lengkapi Profil (Langkah 3 Registrasi).
  /// Menandai `_onboardingInProgress = true` agar akun belum otomatis masuk Beranda
  /// sebelum OTP & registrasi wajah selesai.
  Future<String?> completeProfileAndSetPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    if (!_firebase.isReady) return null;
    _onboardingInProgress = true;
    final err = await _firebase.setupAccountPassword(
      name: name,
      email: email,
      password: password,
    );
    if (err != null) {
      _onboardingInProgress = false;
      return err;
    }
    // SEC-002: Konsumsi bukti verifikasi OTP sekali pakai di server (fail-closed)
    // lalu force-refresh Firebase ID Token agar klaim `email_verified` segera aktif.
    final proof = _pendingEmailVerificationProof;
    if (proof != null && proof.isNotEmpty) {
      final verified = await aiRepository.completeEmailVerification(proof);
      if (!verified) {
        return 'Gagal memverifikasi bukti OTP di server. Silakan coba lagi.';
      }
      _pendingEmailVerificationProof = null;
      await _firebase.getIdToken(forceRefresh: true);
    }
    return null;
  }

  Future<String?> sendPasswordResetFirebase(String email) {
    return _firebase.sendPasswordResetEmail(email);
  }

  Future<void> _hydrateFromFirestore(String uid) async {
    if (_isHydrating && _lastHydratedUid == uid) return;
    _isHydrating = true;
    _lastHydratedUid = uid;
    try {
      final data = await _firebase.fetchUserDocument(uid);
      if (data != null) {
        if (data['userName'] is String &&
            (data['userName'] as String).isNotEmpty) {
          _userName = data['userName'] as String;
        }
        if (data['userEmail'] is String &&
            (data['userEmail'] as String).isNotEmpty) {
          _userEmail = data['userEmail'] as String;
        }
        final trackRaw = data['selectedTrack'] as String?;
        if (trackRaw != null) {
          _selectedTrack =
              CareerTrack.values.where((t) => t.name == trackRaw).firstOrNull;
        }
        if (data['isTrackLocked'] is bool) {
          _isTrackLocked = data['isTrackLocked'] as bool;
        }
        if (data['unlockedLevel'] is int) {
          _unlockedLevel = (data['unlockedLevel'] as int).clamp(1, 10);
        }
        if (data['reduceMotion'] is bool) {
          _reduceMotion = data['reduceMotion'] as bool;
        }
        if (data['dailyQuestCompleted'] is bool) {
          _dailyQuestCompleted = data['dailyQuestCompleted'] as bool;
        }
        if (data['lastDailyQuestDurationSec'] is int) {
          _lastDailyQuestDuration =
              Duration(seconds: data['lastDailyQuestDurationSec'] as int);
        }
        if (data['faceRegistered'] is bool) {
          _faceRegistered = data['faceRegistered'] as bool;
        }
        if (data['deviceVerified'] is bool) {
          _deviceVerified = data['deviceVerified'] as bool;
        }
        if (data['uploadedCvName'] is String) {
          _uploadedCvName = data['uploadedCvName'] as String;
        }
        final diffRaw = data['adaptiveDifficulty'] as String?;
        if (diffRaw != null) {
          _adaptiveDifficulty = QuestionDifficulty.values
                  .where((d) => d.name == diffRaw)
                  .firstOrNull ??
              _adaptiveDifficulty;
        }
        if (data['registeredFaceProfile'] is Map<String, dynamic>) {
          _registeredFaceProfile = RegisteredFaceProfile.fromJson(
            data['registeredFaceProfile'] as Map<String, dynamic>,
          );
          _faceRegistered = true;
        }
        if (data['bestScores'] is Map) {
          _bestScores.clear();
          (data['bestScores'] as Map).forEach((k, v) {
            final lvl = int.tryParse(k.toString());
            if (lvl != null && v is num) {
              _bestScores[lvl] = v.toInt();
            }
          });
        }
        if (data['trackProgress'] is Map) {
          _trackProgressMap.clear();
          (data['trackProgress'] as Map).forEach((k, v) {
            final track = CareerTrack.values
                .where((t) => t.name == k.toString())
                .firstOrNull;
            if (track != null && v is Map<String, dynamic>) {
              _trackProgressMap[track] = TrackProgress.fromJson(v);
            }
          });
          if (_selectedTrack != null &&
              _trackProgressMap.containsKey(_selectedTrack)) {
            _loadTrackProgress(_selectedTrack!);
          }
        } else if (_selectedTrack != null) {
          // Migrasi aman data lama: simpan progres aktif ke peta per bidang.
          _snapshotCurrentTrackProgress();
        }
        if (data['retrainTopics'] is List) {
          _retrainTopics
            ..clear()
            ..addAll((data['retrainTopics'] as List).map((e) => e.toString()));
        }
        if (data['reportedQuestionIds'] is List) {
          _reportedQuestionIds
            ..clear()
            ..addAll(
              (data['reportedQuestionIds'] as List).map((e) => e.toString()),
            );
        }
        if (data['appealedLevels'] is List) {
          _appealedLevels
            ..clear()
            ..addAll(
              (data['appealedLevels'] as List).map((e) => e.toString()),
            );
        }
        if (data['notifications'] is List) {
          _notifications
            ..clear()
            ..addAll((data['notifications'] as List).map((e) => e.toString()));
        }
        if (data['latestRecommendation'] is Map<String, dynamic>) {
          final rec = data['latestRecommendation'] as Map<String, dynamic>;
          final primary = CareerTrack.values
                  .where((t) => t.name == rec['primaryTrack'])
                  .firstOrNull ??
              CareerTrack.frontend;
          final alt = CareerTrack.values
                  .where((t) => t.name == rec['alternativeTrack'])
                  .firstOrNull ??
              CareerTrack.backend;
          _latestRecommendation = CareerRecommendation(
            sourceLabel: (rec['sourceLabel'] as String?) ?? 'Analisis CV',
            primaryTrack: primary,
            alternativeTrack: alt,
            summary: (rec['summary'] as String?) ?? '',
            detectedSkills: (rec['detectedSkills'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[],
          );
        }
        if (data['activeCompetencySessions'] is Map) {
          _activeCompetencySessions.clear();
          (data['activeCompetencySessions'] as Map).forEach((k, v) {
            if (v is String && v.trim().isNotEmpty) {
              _activeCompetencySessions[k.toString()] = v.trim();
            }
          });
        }
        if (data['latestInterview'] is Map<String, dynamic>) {
          final iv = data['latestInterview'] as Map<String, dynamic>;
          _latestInterview = InterviewEvaluation.fromJson(iv);
        }
      }

      // Pulihkan seluruh evaluasi wawancara per lowongan dari subkoleksi `users/{uid}/interviews`.
      final rawInterviews = await _firebase.fetchInterviews(uid);
      if (rawInterviews.isNotEmpty) {
        _interviewsByAppId.clear();
        for (final raw in rawInterviews) {
          final eval = InterviewEvaluation.fromJson(raw);
          final appId = eval.jobApplicationId;
          if (appId != null && appId.trim().isNotEmpty) {
            _interviewsByAppId[appId] = eval;
          }
        }
      }

      // Sinkronkan sesi aktif dari backend (pemulihan lintas perangkat & pasca force close).
      final serverActive = await aiRepository.fetchActiveSessions(
        mode: 'competency',
        userId: uid,
      );
      for (final s in serverActive) {
        final sid = s['sessionId'] as String?;
        final appId = s['jobApplicationId'] as String?;
        if (sid != null && sid.isNotEmpty) {
          final key = (appId == null || appId.trim().isEmpty) ? 'default' : appId;
          _activeCompetencySessions[key] = sid;
        }
      }

      final rawApps = await _firebase.fetchApplications(uid);
      if (rawApps.isNotEmpty) {
        _applications.clear();
        for (final raw in rawApps) {
          final track = CareerTrack.values
                  .where((t) => t.name == raw['track'])
                  .firstOrNull ??
              CareerTrack.frontend;
          final status = ApplicationStatus.values
                  .where((s) => s.name == raw['status'])
                  .firstOrNull ??
              ApplicationStatus.waiting;
          DateTime? parseIso(dynamic rawVal) =>
              rawVal is String ? DateTime.tryParse(rawVal) : null;
          _applications.add(
            JobApplication(
              id: (raw['id'] as String?) ??
                  'app_${DateTime.now().millisecondsSinceEpoch}',
              companyName: (raw['companyName'] as String?) ?? '',
              position: (raw['position'] as String?) ?? '',
              track: track,
              status: status,
              appliedAtLabel: (raw['appliedAtLabel'] as String?) ?? 'Tersimpan',
              requirementsSummary: (raw['requirementsSummary'] as String?) ?? '',
              interviewDate: parseIso(raw['interviewDate']),
              jobAnalysis: raw['jobAnalysis'] is Map<String, dynamic>
                  ? JobRequirementAnalysis.fromJson(
                      raw['jobAnalysis'] as Map<String, dynamic>,
                    )
                  : null,
              competencyPassed: raw['competencyPassed'] == true,
              latestCompetencyScore:
                  (raw['latestCompetencyScore'] as num?)?.toDouble(),
              competencyCompletedAtUtc:
                  parseIso(raw['competencyCompletedAtUtc']),
              interviewCompleted: raw['interviewCompleted'] == true,
              interviewCompletedAtUtc:
                  parseIso(raw['interviewCompletedAtUtc']),
              firstDailyQuestAvailableAtUtc:
                  parseIso(raw['firstDailyQuestAvailableAtUtc']),
              dailyQuestCompletedDatesUtc:
                  (raw['dailyQuestCompletedDatesUtc'] as List?)
                          ?.map((e) => e.toString())
                          .toList() ??
                      const <String>[],
              dailyQuestWeakTopics: (raw['dailyQuestWeakTopics'] as List?)
                      ?.map((e) => e.toString())
                      .toList() ??
                  const <String>[],
              dailyQuestImprovedTopics:
                  (raw['dailyQuestImprovedTopics'] as List?)
                          ?.map((e) => e.toString())
                          .toList() ??
                      const <String>[],
              lastDailyQuestDurationSec:
                  (raw['lastDailyQuestDurationSec'] as num?)?.toInt(),
              skippedH1Review: raw['skippedH1Review'] == true,
            ),
          );
          if (raw['dailyQuestWeakTopics'] is List) {
            final appId = (raw['id'] as String?) ?? '';
            if (appId.isNotEmpty) {
              _dailyQuestWeakTopicsByAppId[appId] =
                  (raw['dailyQuestWeakTopics'] as List)
                      .map((e) => e.toString())
                      .toList();
            }
          }
        }
      }

      final rawAttempts = await _firebase.fetchAttempts(uid);
      if (rawAttempts.isNotEmpty) {
        _attemptHistory
          ..clear()
          ..addAll(rawAttempts.map(AssessmentAttemptHistory.fromJson));
        aiRepository.seedSeenPrompts(
          _attemptHistory.expand((a) => a.items.map((i) => i.prompt)),
        );
      }
    } finally {
      _isHydrating = false;
      notifyListeners();
    }
  }

  void _syncToFirestore() {
    if (_isHydrating) return;
    final uid = _firebase.currentUid;
    if (uid == null) return;
    final payload = <String, dynamic>{
      'userName': _userName,
      'userEmail': _userEmail,
      'reduceMotion': _reduceMotion,
      'dailyQuestCompleted': _dailyQuestCompleted,
      'lastDailyQuestDurationSec': _lastDailyQuestDuration?.inSeconds,
      'deviceVerified': _deviceVerified,
      'uploadedCvName': _uploadedCvName,
      'adaptiveDifficulty': _adaptiveDifficulty.name,
      // Catatan SEC-004 & SEC-010: `selectedTrack`, `isTrackLocked`, `bestScores`,
      // `unlockedLevel`, `trackProgress`, `faceRegistered`, `emailVerifiedByVeruji`,
      // dan `legacyTrackMigrated` dilindungi Firestore Rules dan ditulis resmi oleh backend Admin SDK.
      'retrainTopics': _retrainTopics,
      'reportedQuestionIds': _reportedQuestionIds,
      'appealedLevels': _appealedLevels,
      'notifications': _notifications.take(30).toList(),
      'latestRecommendation': _latestRecommendation == null
          ? null
          : {
              'sourceLabel': _latestRecommendation!.sourceLabel,
              'primaryTrack': _latestRecommendation!.primaryTrack.name,
              'alternativeTrack': _latestRecommendation!.alternativeTrack.name,
              'summary': _latestRecommendation!.summary,
              'detectedSkills':
                  _latestRecommendation!.detectedSkills.take(50).toList(),
            },
      'latestInterview': _latestInterview == null
          ? null
          : {
              'question': _latestInterview!.question,
              'transcript': _latestInterview!.transcript,
              'contentScore': _latestInterview!.contentScore.clamp(0, 100),
              'fluencyScore': _latestInterview!.fluencyScore.clamp(0, 100),
              'confidenceScore': _latestInterview!.confidenceScore.clamp(0, 100),
              'cameraFocusScore':
                  _latestInterview!.cameraFocusScore.clamp(0, 100),
              'feedback': _latestInterview!.feedback,
            },
      'registeredFaceProfile': _registeredFaceProfile == null
          ? null
          : {
              'ownerEmail': _registeredFaceProfile!.ownerEmail,
              'registeredAt':
                  _registeredFaceProfile!.registeredAt.toIso8601String(),
              'signature': _registeredFaceProfile!.signature.toJson(),
            },
      'activeCompetencySessions': _activeCompetencySessions,
    };
    unawaited(_firebase.saveUserDocument(uid, payload));
    // P1-05: `email_registry` dikelola eksklusif oleh backend Admin SDK.
  }

  void signIn({required String email, String? name}) {
    _onboardingInProgress = false;
    _isAuthenticated = true;
    _userEmail = email.trim();
    if (name != null && name.trim().isNotEmpty) {
      _userName = name.trim();
    } else if (_userName.isEmpty && _userEmail.contains('@')) {
      _userName = _userEmail.split('@').first;
    }
    notifyListeners();
    _syncToFirestore();
  }

  void _resetInMemoryProgress() {
    _userName = '';
    _userEmail = '';
    _selectedTrack = null;
    _isTrackLocked = false;
    _unlockedLevel = 1;
    _dailyQuestCompleted = false;
    _lastDailyQuestDuration = null;
    _faceRegistered = false;
    _registeredFaceProfile = null;
    _deviceVerified = false;
    _uploadedCvName = null;
    _adaptiveDifficulty = QuestionDifficulty.medium;
    _latestRecommendation = null;
    _latestInterview = null;
    _interviewsByAppId.clear();
    _activeCompetencySessions.clear();
    _dailyQuestWeakTopicsByAppId.clear();
    _lastServerUtcNow = null;
    _lastServerUtcFetchedAt = null;
    _bestScores.clear();
    _trackProgressMap.clear();
    _retrainTopics.clear();
    _reportedQuestionIds.clear();
    _appealedLevels.clear();
    _applications.clear();
    _attemptHistory.clear();
    aiRepository.clearSeenPrompts();
    _notifications.clear();
  }

  void signOut() {
    _isAuthenticated = false;
    _lastHydratedUid = null;
    _resetInMemoryProgress();
    unawaited(_firebase.signOut());
    notifyListeners();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  void setUserName(String name) {
    _userName = name.trim();
    notifyListeners();
    _syncToFirestore();
  }

  Future<void> loadPersistedFaceProfile() async {
    final stored = await _faceStorage.load(uid: _firebase.currentUid);
    if (stored != null) {
      _registeredFaceProfile = stored;
      _faceRegistered = true;
      notifyListeners();
    }
  }

  /// SEC-006: Pendaftaran biometrik wajah resmi di backend (Admin SDK, fail-closed)
  /// menggunakan sesi pendaftaran jangka pendek sekali pakai dari server.
  Future<({bool enrolled, bool duplicate, String? errorMessage})>
      enrollFaceBiometricOnServer(FaceBiometricSignature signature) async {
    final sessionId = await aiRepository.createBiometricEnrollmentSession(
      userId: _firebase.currentUid,
    );
    return aiRepository.enrollFaceBiometric(
      signatureJson: signature.toJson(),
      userId: _firebase.currentUid,
      enrollmentSessionId: sessionId,
    );
  }

  /// Memeriksa lintas akun di server (Admin SDK) apakah wajah [candidate] sudah
  /// terdaftar pada akun VERUJI lain tanpa mengekspos biometrik pengguna lain ke klien.
  Future<bool> isFaceDuplicateOnAnotherAccount(
    FaceBiometricSignature candidate,
  ) async {
    return aiRepository.checkFaceDuplicateServerSide(
      signatureJson: candidate.toJson(),
      userId: _firebase.currentUid,
    );
  }

  Future<void> saveRegisteredFaceProfile({
    required String ownerEmail,
    required FaceBiometricSignature signature,
    String? tempPhotoPath,
  }) async {
    final saved = await _faceStorage.save(
      ownerEmail: ownerEmail,
      signature: signature,
      tempPhotoPath: tempPhotoPath,
      uid: _firebase.currentUid,
    );
    _registeredFaceProfile = saved;
    _faceRegistered = true;
    _notifications.insert(
      0,
      'Registrasi wajah & biometrik tersimpan permanen di perangkat ini.',
    );
    notifyListeners();
    _syncToFirestore();
  }

  void markFaceRegistered() {
    if (_faceRegistered) return;
    _faceRegistered = true;
    _notifications.insert(
      0,
      'Registrasi wajah berhasil. Akun Anda kini terikat pada satu perangkat.',
    );
    notifyListeners();
  }

  void markDeviceVerified() {
    if (_deviceVerified) return;
    _deviceVerified = true;
    notifyListeners();
  }

  /// Mengganti bidang hanya diizinkan selama belum mulai belajar (progres 0%)
  /// atau setelah menyelesaikan 100% (10/10 bab).
  /// Progres tiap bidang bersifat independen: progres bidang sebelumnya tetap tersimpan,
  /// dan bidang baru dimulai dari 0% (atau memulihkan progres sebelumnya bila pernah dipelajari).
  /// P0-02: Merekonsiliasi hasil resmi backend — jika backend menolak perpindahan (mis. 409),
  /// status lokal otomatis dikembalikan ke bidang sebelumnya.
  bool selectTrack(CareerTrack track) {
    if (track == _selectedTrack) return false;
    if (!canSwitchTrack) return false;
    final previousTrack = _selectedTrack;
    final previousLocked = _isTrackLocked;
    _snapshotCurrentTrackProgress();
    _selectedTrack = track;
    _loadTrackProgress(track);
    _snapshotCurrentTrackProgress();
    notifyListeners();
    unawaited(
      aiRepository
          .selectCareerTrack(
        track: track,
        lockTrack: _isTrackLocked,
        userId: _firebase.currentUid,
      )
          .then((res) {
        if (!res.ok && _selectedTrack == track) {
          _selectedTrack = previousTrack;
          _isTrackLocked = previousLocked;
          if (previousTrack != null) {
            _loadTrackProgress(previousTrack);
          }
          notifyListeners();
        }
      }),
    );
    _syncToFirestore();
    return true;
  }

  void saveCareerRecommendation(
    CareerRecommendation recommendation, {
    String? cvFileName,
  }) {
    _latestRecommendation = recommendation;
    if (cvFileName != null && cvFileName.trim().isNotEmpty) {
      _uploadedCvName = cvFileName.trim();
    }
    notifyListeners();
    _syncToFirestore();
  }

  void lockTrackForAssessment() {
    if (_isTrackLocked) return;
    _isTrackLocked = true;
    _snapshotCurrentTrackProgress();
    notifyListeners();
    if (_selectedTrack != null) {
      unawaited(
        aiRepository.selectCareerTrack(
          track: _selectedTrack!,
          lockTrack: true,
          userId: _firebase.currentUid,
        ),
      );
    }
    _syncToFirestore();
  }

  void setReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    notifyListeners();
    _syncToFirestore();
  }

  Future<bool> completeDailyQuest(
    Duration elapsed, {
    String? applicationId,
    DateTime? serverNowUtc,
  }) async {
    final nowUtc = (serverNowUtc ?? effectiveServerUtcNow).toUtc();
    final todayKey = UtcDailyQuestEngine.formatUtcDateKey(nowUtc);
    _dailyQuestCompleted = true;
    _lastDailyQuestDuration = elapsed;

    JobApplication? updatedToPersist;
    final targetIndex = applicationId != null
        ? _applications.indexWhere((a) => a.id == applicationId)
        : (_applications.isNotEmpty ? 0 : -1);
    if (targetIndex != -1) {
      final app = _applications[targetIndex];
      final dates = List<String>.from(app.dailyQuestCompletedDatesUtc);
      if (dates.contains(todayKey)) {
        // Idempotent: progress & streak hanya diperbarui satu kali per tanggal UTC.
        return true;
      }
      dates.add(todayKey);
      final updated = app.copyWith(
        dailyQuestCompletedDatesUtc: dates,
        lastDailyQuestDurationSec: elapsed.inSeconds,
      );
      _applications[targetIndex] = updated;
      updatedToPersist = updated;
    }

    notifyListeners();
    var ok = true;
    if (updatedToPersist != null) {
      ok = await _persistApplication(updatedToPersist);
    }
    _syncToFirestore();
    return ok;
  }

  /// Menyimpan evaluasi wawancara per lowongan.
  /// ATURAN KRITIS: Jangan pernah menetapkan `interviewCompleted = true` atau menghitung
  /// jadwal Daily Quest apabila evaluasi AI gagal / `isMeasurementIncomplete == true` /
  /// `evaluationStatus != 'EVALUATED'` (tetap simpan transkrip permanen untuk retry).
  Future<bool> saveInterviewEvaluation(
    InterviewEvaluation evaluation, {
    String? applicationId,
    DateTime? serverNowUtc,
  }) async {
    _latestInterview = evaluation;
    final nowUtc =
        (evaluation.completedAtUtc ?? serverNowUtc ?? effectiveServerUtcNow)
            .toUtc();
    final targetId = applicationId ?? evaluation.jobApplicationId;
    InterviewEvaluation? scopedEvalToSave;
    if (targetId != null && targetId.trim().isNotEmpty) {
      scopedEvalToSave = InterviewEvaluation(
        question: evaluation.question,
        transcript: evaluation.transcript,
        contentScore: evaluation.contentScore,
        fluencyScore: evaluation.fluencyScore,
        confidenceScore: evaluation.confidenceScore,
        cameraFocusScore: evaluation.cameraFocusScore,
        feedback: evaluation.feedback,
        strengths: evaluation.strengths,
        weaknesses: evaluation.weaknesses,
        betterAnswerExample: evaluation.betterAnswerExample,
        practiceRecommendation: evaluation.practiceRecommendation,
        cameraFocusMeasured: evaluation.cameraFocusMeasured,
        isMeasurementIncomplete: evaluation.isMeasurementIncomplete,
        evaluationStatus: evaluation.evaluationStatus,
        jobApplicationId: targetId,
        trackId: evaluation.trackId ?? _selectedTrack?.name,
        sessionId: evaluation.sessionId ??
            'iv_${targetId}_${nowUtc.millisecondsSinceEpoch}',
        competencySessionId: evaluation.competencySessionId,
        completedAtUtc: nowUtc,
      );
      _interviewsByAppId[targetId] = scopedEvalToSave;
    }

    // Hanya tandai wawancara selesai & hitung jadwal Daily Quest jika evaluasi RESMI berhasil!
    if (evaluation.isOfficiallyEvaluated) {
      final index = targetId != null
          ? _applications.indexWhere((a) => a.id == targetId)
          : _applications.indexWhere((a) => a.competencyPassed);
      if (index != -1) {
        final app = _applications[index];
        final firstAvailable = app.firstDailyQuestAvailableAtUtc ??
            (app.competencyPassed
                ? UtcDailyQuestEngine.computeFirstAvailableAtUtc(
                    app.competencyCompletedAtUtc != null &&
                            app.competencyCompletedAtUtc!.isAfter(nowUtc)
                        ? app.competencyCompletedAtUtc!
                        : nowUtc,
                  )
                : null);
        final updated = app.copyWith(
          interviewCompleted: true,
          interviewCompletedAtUtc: app.interviewCompletedAtUtc ?? nowUtc,
          firstDailyQuestAvailableAtUtc: firstAvailable,
        );
        _applications[index] = updated;
      }
    }

    notifyListeners();
    var saved = true;
    final uid = _firebase.currentUid;
    if (uid != null && targetId != null && scopedEvalToSave != null) {
      saved = await _firebase.saveInterviewEvaluation(
        uid,
        targetId,
        scopedEvalToSave.toJson(),
      );
    }
    _syncToFirestore();
    return saved;
  }

  /// Menyimpan field yang boleh diedit klien ke `users/{uid}/applications/{appId}`.
  /// Field resmi (`competencyPassed`, `latestCompetencyScore`, `interviewCompleted`,
  /// `firstDailyQuestAvailableAtUtc`) dilindungi Firestore Rules dan ditulis oleh backend Admin SDK;
  /// pada `create` baru, dikirim dengan nilai awal aman (`false` / `null`).
  Future<bool> _persistApplication(
    JobApplication application, {
    bool isNew = false,
  }) async {
    final uid = _firebase.currentUid;
    if (uid == null) return true;
    final payload = <String, dynamic>{
      'id': application.id,
      'companyName': application.companyName,
      'position': application.position,
      'track': application.track.name,
      'status': application.status.name,
      'requirementsSummary': application.requirementsSummary,
      'appliedAtLabel': application.appliedAtLabel,
      'isFromAiRecommendation': application.isFromAiRecommendation,
      'interviewDate': application.interviewDate?.toIso8601String(),
      'jobAnalysis': application.jobAnalysis?.toJson(),
      'dailyQuestCompletedDatesUtc': application.dailyQuestCompletedDatesUtc,
      'dailyQuestWeakTopics': application.dailyQuestWeakTopics,
      'dailyQuestImprovedTopics': application.dailyQuestImprovedTopics,
      'lastDailyQuestDurationSec': application.lastDailyQuestDurationSec,
      'skippedH1Review': application.skippedH1Review,
    };
    if (isNew) {
      payload['competencyPassed'] = false;
      payload['latestCompetencyScore'] = null;
      payload['interviewCompleted'] = false;
      payload['firstDailyQuestAvailableAtUtc'] = null;
    }
    return _firebase.saveApplication(uid, application.id, payload);
  }

  void addApplication(JobApplication application) {
    _applications.insert(0, application);
    unawaited(_persistApplication(application, isNew: true));
    notifyListeners();
  }

  void updateApplication(JobApplication updated) {
    final index = _applications.indexWhere((item) => item.id == updated.id);
    if (index == -1) return;
    _applications[index] = updated;
    _persistApplication(updated);
    notifyListeners();
  }

  void deleteApplication(String id) {
    _applications.removeWhere((item) => item.id == id);
    _interviewsByAppId.remove(id);
    _dailyQuestWeakTopicsByAppId.remove(id);
    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(_firebase.deleteApplication(uid, id));
    }
    notifyListeners();
  }

  void setApplicationInterviewDate(String id, DateTime? interviewDate) {
    final index = _applications.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final updated = _applications[index].copyWith(
      interviewDate: interviewDate,
      clearInterviewDate: interviewDate == null,
      status: interviewDate != null
          ? ApplicationStatus.interview
          : _applications[index].status,
    );
    _applications[index] = updated;
    _persistApplication(updated);
    notifyListeners();
  }

  void saveApplicationJobAnalysis(String id, JobRequirementAnalysis analysis) {
    final index = _applications.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final updated = _applications[index].copyWith(jobAnalysis: analysis);
    _applications[index] = updated;
    _persistApplication(updated);
    notifyListeners();
  }

  void skipH1Review(String id) {
    final index = _applications.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final updated = _applications[index].copyWith(skippedH1Review: true);
    _applications[index] = updated;
    _persistApplication(updated);
    notifyListeners();
  }

  void updateApplicationStatus(String id, ApplicationStatus status) {
    final index = _applications.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final updated = _applications[index].copyWith(status: status);
    _applications[index] = updated;
    if (status == ApplicationStatus.interview) {
      _notifications.insert(
        0,
        'Jadwal wawancara aktif untuk ${updated.position} di ${updated.companyName}. Review H-1 tersedia.',
      );
    }
    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(
        _firebase.saveApplication(uid, updated.id, {
          'companyName': updated.companyName,
          'position': updated.position,
          'track': updated.track.name,
          'status': updated.status.name,
          'requirementsSummary': updated.requirementsSummary,
        }),
      );
    }
    notifyListeners();
    _syncToFirestore();
  }

  void reportQuestion(String questionId) {
    if (!_reportedQuestionIds.contains(questionId)) {
      _reportedQuestionIds.add(questionId);
      notifyListeners();
    }
  }

  bool isQuestionReported(String questionId) =>
      _reportedQuestionIds.contains(questionId);

  void submitViolationAppeal(int level) {
    final trackName = _selectedTrack?.name ?? 'none';
    final key = '${trackName}_lv$level';
    if (!_appealedLevels.contains(key)) {
      _appealedLevels.add(key);
      _notifications.insert(
        0,
        'Pengajuan banding untuk Level $level sudah dicatat untuk peninjauan.',
      );
      notifyListeners();
    }
  }

  bool hasAppealedLevel(int level) {
    final trackName = _selectedTrack?.name ?? 'none';
    return _appealedLevels.contains('${trackName}_lv$level');
  }

  Future<bool> recordAssessmentResult(
    AssessmentResult result, {
    String? modeLabel,
  }) async {
    // Jika penilaian AI gagal (Pending Grading), simpan riwayat secara PERMANEN
    // ke Firestore (jika login) & memori TANPA mengubah skor terbaik atau membuka fitur berikutnya.
    if (result.pendingGrading) {
      final attemptId = (result.sessionId != null && result.sessionId!.isNotEmpty)
          ? 'att_${result.sessionId}'
          : 'att_${DateTime.now().millisecondsSinceEpoch}';
      final entry = AssessmentAttemptHistory(
        id: attemptId,
        sessionId: result.sessionId,
        modeLabel: modeLabel ?? 'Tes Kompeten (Menunggu Penilaian)',
        level: result.level.clamp(1, 10),
        score: 0,
        passed: false,
        completedAt: DateTime.now().toUtc(),
        items: result.records
            .map(
              (r) => AttemptQuestionFeedback(
                topic: r.question.topic,
                prompt: r.question.prompt,
                userAnswer: r.answer,
                isCorrect: false,
                aiFeedback:
                    'Menunggu penilaian resmi dari layanan AI.',
              ),
            )
            .toList(growable: false),
        trackId: _selectedTrack?.name,
        jobApplicationId: result.jobApplicationId,
        companyName: result.companyName,
        position: result.position,
        requirementsSnapshot: result.requirementsSnapshot,
        pendingGrading: true,
        configVersion: '2026-12-31.v2',
      );
      final existingIdx = _attemptHistory.indexWhere((a) => a.id == attemptId);
      if (existingIdx != -1) {
        _attemptHistory[existingIdx] = entry;
      } else {
        _attemptHistory.insert(0, entry);
      }
      notifyListeners();
      final uid = _firebase.currentUid;
      if (uid != null) {
        return _firebase.saveAttempt(uid, attemptId, entry.toJson());
      }
      return true;
    }

    if (result.isFinalCompetencyExam) {
      // Tes Kompeten bersifat mandiri per lowongan (TIDAK mengubah progres bab).
      final actualScore = result.effectiveScore;
      final passedOfficial =
          !result.terminatedByViolation &&
          actualScore >= CompetencyExamConfig.passingScore;
      final nowUtc = (result.completedAtUtc ?? effectiveServerUtcNow).toUtc();

      if (result.jobApplicationId != null) {
        final idx = _applications
            .indexWhere((a) => a.id == result.jobApplicationId);
        if (idx != -1) {
          final app = _applications[idx];
          final updatedPassed = app.competencyPassed || passedOfficial;
          final bestCompetencyScore = app.latestCompetencyScore == null
              ? actualScore
              : (actualScore > app.latestCompetencyScore!
                  ? actualScore
                  : app.latestCompetencyScore!);
          final updated = app.copyWith(
            competencyPassed: updatedPassed,
            latestCompetencyScore: bestCompetencyScore,
            competencyCompletedAtUtc: passedOfficial
                ? (app.competencyCompletedAtUtc ?? nowUtc)
                : app.competencyCompletedAtUtc,
          );
          _applications[idx] = updated;
          _persistApplication(updated);
        }
      }
    } else {
      // Tes Belajar (Bab 1–10): passing grade 85, membuka bab berikutnya,
      // mengulang bab yang sudah lulus tidak menggandakan progres.
      final previousBest = _bestScores[result.level] ?? 0;
      if (result.score > previousBest) {
        _bestScores[result.level] = result.score;
      }

      if (!result.terminatedByViolation) {
        _adaptiveDifficulty = result.nextRecommendedDifficulty;
      }

      // Kunci bidang begitu mulai belajar sampai seluruh 10 bab selesai (100%).
      // Pembukaan Tes Kompeten di 6 bab (60%) TIDAK membuka pergantian bidang.
      _isTrackLocked = completedLevelCount < CompetencyExamConfig.totalChapters;

      final passedChapter = !result.terminatedByViolation &&
          result.score >= LevelNode.passingScore;
      if (passedChapter) {
        if (result.level >= _unlockedLevel && _unlockedLevel < 10) {
          _unlockedLevel = (result.level + 1).clamp(1, 10);
          _justUnlockedLevel = _unlockedLevel;
          _recentUnlockRevision += 1;
        }
        if (completedLevelCount >= CompetencyExamConfig.totalChapters) {
          _isTrackLocked = false;
        }
      }
      _snapshotCurrentTrackProgress();
    }

    for (final topic in result.retrainTopics) {
      if (!_retrainTopics.contains(topic)) {
        _retrainTopics.insert(0, topic);
      }
    }
    _snapshotCurrentTrackProgress();

    // Gunakan attemptId deterministik berdasarkan sessionId agar retry tidak pernah menggandakan riwayat.
    final attemptId = (result.sessionId != null && result.sessionId!.isNotEmpty)
        ? 'att_${result.sessionId}'
        : 'att_${DateTime.now().millisecondsSinceEpoch}';
    final items = result.records.map((r) {
      final rawFeedback = (r.aiFeedback ?? '').trim();
      final suggestion = rawFeedback.isNotEmpty
          ? rawFeedback
          : (r.isCorrect
              ? 'Jawaban sudah tepat dan sesuai konsep ${r.question.topic}.'
              : 'Perlu penguatan pada topik ${r.question.topic}. Saran: ${r.question.hint}');
      return AttemptQuestionFeedback(
        topic: r.question.topic,
        prompt: r.question.prompt,
        userAnswer: r.answer,
        isCorrect: r.isCorrect,
        aiFeedback: suggestion,
      );
    }).toList(growable: false);

    final entry = AssessmentAttemptHistory(
      id: attemptId,
      sessionId: result.sessionId,
      modeLabel: modeLabel ??
          (result.isFinalCompetencyExam
              ? 'Tes Kompeten (${result.companyName ?? "Lowongan"})'
              : 'Tes Belajar Bab ${result.level}'),
      level: result.level.clamp(1, 10),
      score: result.effectiveScore.round().clamp(0, 100),
      passed: result.passed && !result.terminatedByViolation,
      completedAt: (result.completedAtUtc ?? DateTime.now().toUtc()),
      items: items,
      trackId: _selectedTrack?.name,
      jobApplicationId: result.jobApplicationId,
      companyName: result.companyName,
      position: result.position,
      actualScore: result.effectiveScore,
      baseScore: result.scoreBreakdown?.totalBaseScore,
      eligibleBonus: result.scoreBreakdown?.totalEligibleBonus,
      appliedBonus: result.scoreBreakdown?.appliedBonus,
      disqualified: result.terminatedByViolation,
      requirementsSnapshot: result.requirementsSnapshot,
      configVersion: '2026-12-31.v2',
    );
    final existingPendingIdx = (result.sessionId != null &&
            result.sessionId!.isNotEmpty)
        ? _attemptHistory.indexWhere(
            (a) => a.sessionId == result.sessionId && a.pendingGrading,
          )
        : -1;
    bool savedAttempt = true;
    final uid = _firebase.currentUid;
    if (existingPendingIdx != -1) {
      final updatedAttempt = _attemptHistory[existingPendingIdx].copyWith(
        score: entry.score,
        actualScore: entry.actualScore,
        baseScore: entry.baseScore,
        eligibleBonus: entry.eligibleBonus,
        appliedBonus: entry.appliedBonus,
        passed: entry.passed,
        disqualified: entry.disqualified,
        pendingGrading: false,
        items: entry.items,
      );
      _attemptHistory[existingPendingIdx] = updatedAttempt;
      aiRepository.seedSeenPrompts(items.map((i) => i.prompt));
      setActiveCompetencySession(result.jobApplicationId, null);
      notifyListeners();
      if (uid != null) {
        savedAttempt = await _firebase.saveAttempt(
          uid,
          updatedAttempt.id,
          updatedAttempt.toJson(),
        );
      }
    } else {
      _attemptHistory.insert(0, entry);
      if (_attemptHistory.length > 30) {
        _attemptHistory.removeRange(30, _attemptHistory.length);
      }
      aiRepository.seedSeenPrompts(items.map((i) => i.prompt));
      setActiveCompetencySession(result.jobApplicationId, null);
      notifyListeners();
      if (uid != null) {
        savedAttempt = await _firebase.saveAttempt(uid, attemptId, entry.toJson());
      }
    }
    _syncToFirestore();
    return savedAttempt;
  }

  /// SEC-014: Menghapus akun Firebase Auth, seluruh dokumen server-side & client-side Firestore,
  /// serta biometrik lokal terisolasi UID secara permanen.
  Future<String?> deleteAccountPermanently({String? password}) async {
    final uid = _firebase.currentUid;
    if (uid != null) {
      // 1. Re-autentikasi bila kata sandi disediakan agar token memiliki auth_time terbaru.
      if (password != null && password.isNotEmpty) {
        final email = _firebase.currentUser?.email;
        if (email != null && email.isNotEmpty) {
          final signInRes = await _firebase.signInWithEmailDetailed(
            email: email,
            password: password,
          );
          if (!signInRes.isSuccess) {
            return signInRes.message ?? 'Kata sandi konfirmasi tidak cocok.';
          }
        }
      }

      // 2. Panggil endpoint backend `/api/account/delete` agar seluruh koleksi
      //    server-only & client-side terhapus tuntas dengan paginasi penuh (fail-closed).
      if (aiRepository.isRemoteConfigured) {
        final serverRes = await aiRepository.deleteAccountOnServer();
        if (!serverRes.deleted) {
          if (serverRes.requiresRecentLogin) {
            return serverRes.errorMessage ??
                'Masukkan kata sandi akun Anda untuk menyelesaikan penghapusan permanen.';
          }
          return serverRes.errorMessage ??
              'Gagal menghapus seluruh data akun di server. Silakan coba lagi.';
        }
      } else {
        final err = await _firebase.deleteUserDataAndAccount(
          uid: uid,
          password: password,
        );
        if (err != null) return err;
      }
    }
    await _faceStorage.clear(uid: uid);
    // Pastikan sesi lokal Firebase Auth benar-benar dihapus setelah akun dihapus di server
    // sehingga user tidak tetap login atau membawa token/cache akun lama.
    await _firebase.signOut();
    _onboardingInProgress = false;
    _lastHydratedUid = null;
    _clearLocalState(signOutUser: true);
    return null;
  }

  /// Menghapus akun dan seluruh data pengguna kembali ke kondisi nol.
  void resetAllData({bool signOutUser = false}) {
    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(_firebase.deleteUserDataAndAccount(uid: uid));
    }
    unawaited(_faceStorage.clear());
    _clearLocalState(signOutUser: signOutUser);
  }

  void _clearLocalState({required bool signOutUser}) {
    if (signOutUser) {
      _isAuthenticated = false;
      _userEmail = '';
    }
    _userName = '';
    _selectedTrack = null;
    _isTrackLocked = false;
    _unlockedLevel = 1;
    _dailyQuestCompleted = false;
    _lastDailyQuestDuration = null;
    _recentUnlockRevision = 0;
    _justUnlockedLevel = null;
    _faceRegistered = false;
    _registeredFaceProfile = null;
    _deviceVerified = false;
    _uploadedCvName = null;
    _adaptiveDifficulty = QuestionDifficulty.medium;
    _latestRecommendation = null;
    _latestInterview = null;
    _interviewsByAppId.clear();
    _activeCompetencySessions.clear();
    _dailyQuestWeakTopicsByAppId.clear();
    _lastServerUtcNow = null;
    _lastServerUtcFetchedAt = null;
    _bestScores.clear();
    _trackProgressMap.clear();
    _retrainTopics.clear();
    _reportedQuestionIds.clear();
    _appealedLevels.clear();
    _applications.clear();
    _attemptHistory.clear();
    _notifications.clear();
    notifyListeners();
  }
}
