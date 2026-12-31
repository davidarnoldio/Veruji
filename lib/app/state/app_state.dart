import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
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

  QuestionDifficulty _adaptiveDifficulty = QuestionDifficulty.medium;
  CareerRecommendation? _latestRecommendation;
  InterviewEvaluation? _latestInterview;

  final Map<int, int> _bestScores = <int, int>{};
  final List<String> _retrainTopics = <String>[];
  final List<String> _reportedQuestionIds = <String>[];
  final List<String> _appealedLevels = <String>[];
  final List<JobApplication> _applications = <JobApplication>[];
  final List<AssessmentAttemptHistory> _attemptHistory =
      <AssessmentAttemptHistory>[];
  final List<String> _notifications = <String>[];

  bool get isAuthenticated => _isAuthenticated;
  bool get isFirebaseSignedIn =>
      _firebase.isReady && _firebase.currentUser != null;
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
      return const FirebaseSignInResult(
        status: FirebaseSignInStatus.error,
        message: 'Layanan autentikasi belum siap. Periksa koneksi internet Anda.',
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
  Future<String?> completeProfileAndSetPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    if (!_firebase.isReady) return null;
    return _firebase.setupAccountPassword(
      name: name,
      email: email,
      password: password,
    );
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
        if (data['latestInterview'] is Map<String, dynamic>) {
          final iv = data['latestInterview'] as Map<String, dynamic>;
          _latestInterview = InterviewEvaluation(
            question: (iv['question'] as String?) ?? '',
            transcript: (iv['transcript'] as String?) ?? '',
            contentScore: (iv['contentScore'] as num?)?.toInt() ?? 0,
            fluencyScore: (iv['fluencyScore'] as num?)?.toInt() ?? 0,
            confidenceScore: (iv['confidenceScore'] as num?)?.toInt() ?? 0,
            cameraFocusScore: (iv['cameraFocusScore'] as num?)?.toInt() ?? 0,
            feedback: (iv['feedback'] as String?) ?? '',
          );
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
            ),
          );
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
      'selectedTrack': _selectedTrack?.name,
      'isTrackLocked': _isTrackLocked,
      'unlockedLevel': _unlockedLevel,
      'reduceMotion': _reduceMotion,
      'dailyQuestCompleted': _dailyQuestCompleted,
      'lastDailyQuestDurationSec': _lastDailyQuestDuration?.inSeconds,
      'faceRegistered': _faceRegistered,
      'deviceVerified': _deviceVerified,
      'uploadedCvName': _uploadedCvName,
      'adaptiveDifficulty': _adaptiveDifficulty.name,
      'bestScores': _bestScores.map((k, v) => MapEntry('$k', v)),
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
    };
    unawaited(_firebase.saveUserDocument(uid, payload));
    if (_userEmail.contains('@')) {
      unawaited(_firebase.registerEmailInRegistry(uid, _userEmail));
    }
  }

  void signIn({required String email, String? name}) {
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
    _bestScores.clear();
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
    final stored = await _faceStorage.load();
    if (stored != null) {
      _registeredFaceProfile = stored;
      _faceRegistered = true;
      notifyListeners();
    }
  }

  /// Memeriksa lintas akun di `face_registry` apakah wajah [candidate] sudah
  /// terdaftar pada akun VERUJI lain (aturan 1 wajah = 1 akun).
  Future<bool> isFaceDuplicateOnAnotherAccount(
    FaceBiometricSignature candidate,
  ) async {
    if (!_firebase.isReady) return false;
    final otherSigs =
        await _firebase.fetchOtherFaceSignatures(_firebase.currentUid);
    for (final raw in otherSigs) {
      final existing = FaceBiometricSignature.fromJson(raw);
      if (candidate.distanceTo(existing) <= 0.12) {
        return true;
      }
    }
    return false;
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
    );
    _registeredFaceProfile = saved;
    _faceRegistered = true;
    _notifications.insert(
      0,
      'Registrasi wajah & biometrik tersimpan permanen di perangkat ini.',
    );
    notifyListeners();
    _syncToFirestore();
    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(_firebase.saveFaceSignatureToRegistry(uid, signature.toJson()));
    }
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

  /// Mengganti bidang hanya diizinkan selama progres 0% (belum terkunci) atau 100%.
  bool selectTrack(CareerTrack track) {
    if (_isTrackLocked || track == _selectedTrack) return false;
    _selectedTrack = track;
    _dailyQuestCompleted = false;
    _lastDailyQuestDuration = null;
    notifyListeners();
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
    notifyListeners();
    _syncToFirestore();
  }

  void setReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    notifyListeners();
    _syncToFirestore();
  }

  void completeDailyQuest(Duration elapsed) {
    _dailyQuestCompleted = true;
    _lastDailyQuestDuration = elapsed;
    notifyListeners();
    _syncToFirestore();
  }

  void saveInterviewEvaluation(InterviewEvaluation evaluation) {
    _latestInterview = evaluation;
    notifyListeners();
    _syncToFirestore();
  }

  void addApplication(JobApplication application) {
    _applications.insert(0, application);
    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(
        _firebase.saveApplication(uid, application.id, {
          'companyName': application.companyName,
          'position': application.position,
          'track': application.track.name,
          'status': application.status.name,
          'requirementsSummary': application.requirementsSummary,
        }),
      );
    }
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

  void recordAssessmentResult(
    AssessmentResult result, {
    String? modeLabel,
  }) {
    final previousBest = _bestScores[result.level] ?? 0;
    if (result.score > previousBest) {
      _bestScores[result.level] = result.score;
    }

    if (!result.terminatedByViolation) {
      _adaptiveDifficulty = result.nextRecommendedDifficulty;
    }

    for (final topic in result.retrainTopics) {
      if (!_retrainTopics.contains(topic)) {
        _retrainTopics.insert(0, topic);
      }
    }

    if (result.passed && !result.terminatedByViolation) {
      if (result.level >= _unlockedLevel && _unlockedLevel < 10) {
        _unlockedLevel = (result.level + 1).clamp(1, 10);
        _justUnlockedLevel = _unlockedLevel;
        _recentUnlockRevision += 1;
      } else if (result.level == 10) {
        _isTrackLocked = false;
      }
    }

    // Simpan riwayat pengerjaan lengkap beserta saran AI untuk setiap soal.
    final attemptId = 'att_${DateTime.now().millisecondsSinceEpoch}';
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
      modeLabel: modeLabel ?? 'Tes Kompeten Level ${result.level}',
      level: result.level,
      score: result.score,
      passed: result.passed && !result.terminatedByViolation,
      completedAt: DateTime.now(),
      items: items,
    );
    _attemptHistory.insert(0, entry);
    aiRepository.seedSeenPrompts(items.map((i) => i.prompt));
    if (_attemptHistory.length > 30) {
      _attemptHistory.removeRange(30, _attemptHistory.length);
    }

    final uid = _firebase.currentUid;
    if (uid != null) {
      unawaited(_firebase.saveAttempt(uid, attemptId, entry.toJson()));
    }

    notifyListeners();
    _syncToFirestore();
  }

  /// Menghapus akun Firebase Auth, dokumen Firestore, dan biometrik lokal secara permanen.
  /// Mengembalikan `null` jika berhasil, atau pesan galat jika gagal (mis. kata sandi salah).
  Future<String?> deleteAccountPermanently({String? password}) async {
    final uid = _firebase.currentUid;
    if (uid != null) {
      final err = await _firebase.deleteUserDataAndAccount(
        uid: uid,
        password: password,
      );
      if (err != null) return err;
    }
    await _faceStorage.clear();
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
    _bestScores.clear();
    _retrainTopics.clear();
    _reportedQuestionIds.clear();
    _appealedLevels.clear();
    _applications.clear();
    _attemptHistory.clear();
    _notifications.clear();
    notifyListeners();
  }
}
