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
    unawaited(_restoreFirebaseSession());
    _authSubscription = _firebase.authStateChanges.listen((user) {
      if (user != null && !_isAuthenticated) {
        unawaited(_restoreFirebaseSession());
      }
    });
  }

  final AiAssessmentRepository aiRepository;
  final FaceProfileStorage _faceStorage;
  final VerujiFirebaseService _firebase;
  StreamSubscription<dynamic>? _authSubscription;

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

  Future<void> _restoreFirebaseSession() async {
    if (!_firebase.isReady) return;
    final user = _firebase.currentUser;
    if (user == null) return;
    _isAuthenticated = true;
    _userEmail = user.email ?? _userEmail;
    if ((user.displayName ?? '').isNotEmpty) {
      _userName = user.displayName!;
    }
    notifyListeners();
    await _hydrateFromFirestore(user.uid);
  }

  /// Menjalankan autentikasi akun Google melalui Firebase Auth.
  Future<({String? email, String? displayName, String? error})>
      authenticateWithGoogle() {
    return _firebase.signInWithGoogleOAuth();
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
  /// lalu memuat seluruh progres tersimpan milik pengguna dari Cloud Firestore.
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
    signIn(email: email, name: _firebase.currentUser?.displayName);
    final uid = _firebase.currentUid;
    if (uid != null) {
      await _hydrateFromFirestore(uid);
      _syncToFirestore();
    }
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
    final data = await _firebase.fetchUserDocument(uid);
    if (data != null) {
      if (data['userName'] is String && (data['userName'] as String).isNotEmpty) {
        _userName = data['userName'] as String;
      }
      if (data['userEmail'] is String &&
          (data['userEmail'] as String).isNotEmpty) {
        _userEmail = data['userEmail'] as String;
      }
      final trackRaw = data['selectedTrack'] as String?;
      if (trackRaw != null) {
        _selectedTrack = CareerTrack.values.where((t) => t.name == trackRaw).firstOrNull;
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
      if (data['notifications'] is List) {
        _notifications
          ..clear()
          ..addAll((data['notifications'] as List).map((e) => e.toString()));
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
    notifyListeners();
  }

  void _syncToFirestore() {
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
    _notifications.clear();
  }

  void signOut() {
    _isAuthenticated = false;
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

  void recordAssessmentResult(AssessmentResult result) {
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
      if (result.level == _unlockedLevel && _unlockedLevel < 10) {
        _unlockedLevel += 1;
        _justUnlockedLevel = _unlockedLevel;
        _recentUnlockRevision += 1;
      } else if (result.level == 10) {
        _isTrackLocked = false;
      }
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
    _notifications.clear();
    notifyListeners();
  }
}
