import 'package:flutter/foundation.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/data/level_mock_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// State utama Veruji dimulai dari kondisi nol (pengguna baru tanpa data dummy).
class AppState extends ChangeNotifier {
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

  void signIn({required String email, String? name}) {
    _isAuthenticated = true;
    _userEmail = email.trim();
    if (name != null && name.trim().isNotEmpty) {
      _userName = name.trim();
    } else if (_userName.isEmpty && _userEmail.contains('@')) {
      _userName = _userEmail.split('@').first;
    }
    notifyListeners();
  }

  void signOut() {
    _isAuthenticated = false;
    notifyListeners();
  }

  void setUserName(String name) {
    _userName = name.trim();
    notifyListeners();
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
  }

  void lockTrackForAssessment() {
    if (_isTrackLocked) return;
    _isTrackLocked = true;
    notifyListeners();
  }

  void setReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    notifyListeners();
  }

  void completeDailyQuest(Duration elapsed) {
    _dailyQuestCompleted = true;
    _lastDailyQuestDuration = elapsed;
    notifyListeners();
  }

  void saveInterviewEvaluation(InterviewEvaluation evaluation) {
    _latestInterview = evaluation;
    notifyListeners();
  }

  void addApplication(JobApplication application) {
    _applications.insert(0, application);
    notifyListeners();
  }

  void updateApplicationStatus(String id, ApplicationStatus status) {
    final index = _applications.indexWhere((item) => item.id == id);
    if (index == -1) return;
    _applications[index] = _applications[index].copyWith(status: status);
    if (status == ApplicationStatus.interview) {
      _notifications.insert(
        0,
        'Jadwal wawancara aktif untuk ${_applications[index].position} di ${_applications[index].companyName}. Review H-1 tersedia.',
      );
    }
    notifyListeners();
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
  }

  /// Menghapus akun dan seluruh data pengguna kembali ke kondisi nol.
  void resetAllData({bool signOutUser = false}) {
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
