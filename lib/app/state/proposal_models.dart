import 'package:flutter/material.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Progres pembelajaran independen per bidang karier.
class TrackProgress {
  TrackProgress({
    this.unlockedLevel = 1,
    this.isTrackLocked = false,
    this.adaptiveDifficulty = QuestionDifficulty.medium,
    Map<int, int>? bestScores,
    List<String>? retrainTopics,
  })  : bestScores = bestScores ?? <int, int>{},
        retrainTopics = retrainTopics ?? <String>[];

  int unlockedLevel;
  bool isTrackLocked;
  QuestionDifficulty adaptiveDifficulty;
  final Map<int, int> bestScores;
  final List<String> retrainTopics;

  int get completedChapterCount => bestScores.values
      .where((score) => score >= LevelNode.passingScore)
      .length;

  Map<String, dynamic> toJson() => {
        'unlockedLevel': unlockedLevel.clamp(1, 10),
        'isTrackLocked': isTrackLocked,
        'adaptiveDifficulty': adaptiveDifficulty.name,
        'bestScores': bestScores.map((k, v) => MapEntry('$k', v)),
        'retrainTopics': retrainTopics.take(50).toList(),
      };

  factory TrackProgress.fromJson(Map<String, dynamic> json) {
    final scores = <int, int>{};
    if (json['bestScores'] is Map) {
      (json['bestScores'] as Map).forEach((k, v) {
        final lvl = int.tryParse(k.toString());
        if (lvl != null && v is num) {
          scores[lvl] = v.toInt().clamp(0, 100);
        }
      });
    }
    final diffRaw = json['adaptiveDifficulty'] as String?;
    final diff = QuestionDifficulty.values
            .where((d) => d.name == diffRaw)
            .firstOrNull ??
        QuestionDifficulty.medium;
    return TrackProgress(
      unlockedLevel: ((json['unlockedLevel'] as num?)?.toInt() ?? 1).clamp(1, 10),
      isTrackLocked: json['isTrackLocked'] == true,
      adaptiveDifficulty: diff,
      bestScores: scores,
      retrainTopics: (json['retrainTopics'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[],
    );
  }
}

/// Hasil analisis kriteria lowongan pekerjaan oleh Gemini AI.
class JobRequirementAnalysis {
  const JobRequirementAnalysis({
    required this.position,
    required this.track,
    required this.summary,
    this.technicalCompetencies = const <String>[],
    this.theoreticalCompetencies = const <String>[],
    this.practicalSkills = const <String>[],
    this.languages = const <String>[],
    this.frameworks = const <String>[],
    this.responsibilities = const <String>[],
    this.coreTestTopics = const <String>[],
    this.confirmed = false,
  });

  final String position;
  final CareerTrack track;
  final String summary;
  final List<String> technicalCompetencies;
  final List<String> theoreticalCompetencies;
  final List<String> practicalSkills;
  final List<String> languages;
  final List<String> frameworks;
  final List<String> responsibilities;
  final List<String> coreTestTopics;
  final bool confirmed;

  JobRequirementAnalysis copyWith({bool? confirmed}) {
    return JobRequirementAnalysis(
      position: position,
      track: track,
      summary: summary,
      technicalCompetencies: technicalCompetencies,
      theoreticalCompetencies: theoreticalCompetencies,
      practicalSkills: practicalSkills,
      languages: languages,
      frameworks: frameworks,
      responsibilities: responsibilities,
      coreTestTopics: coreTestTopics,
      confirmed: confirmed ?? this.confirmed,
    );
  }

  Map<String, dynamic> toJson() => {
        'position': position,
        'track': track.name,
        'summary': summary,
        'technicalCompetencies': technicalCompetencies.take(15).toList(),
        'theoreticalCompetencies': theoreticalCompetencies.take(15).toList(),
        'practicalSkills': practicalSkills.take(15).toList(),
        'languages': languages.take(15).toList(),
        'frameworks': frameworks.take(15).toList(),
        'responsibilities': responsibilities.take(15).toList(),
        'coreTestTopics': coreTestTopics.take(15).toList(),
        'confirmed': confirmed,
      };

  factory JobRequirementAnalysis.fromJson(Map<String, dynamic> json) {
    List<String> listOf(String key) =>
        (json[key] as List?)?.map((e) => e.toString()).toList() ??
        const <String>[];
    final track = CareerTrack.values
            .where((t) => t.name == json['track'])
            .firstOrNull ??
        CareerTrack.frontend;
    return JobRequirementAnalysis(
      position: (json['position'] as String?) ?? '',
      track: track,
      summary: (json['summary'] as String?) ?? '',
      technicalCompetencies: listOf('technicalCompetencies'),
      theoreticalCompetencies: listOf('theoreticalCompetencies'),
      practicalSkills: listOf('practicalSkills'),
      languages: listOf('languages'),
      frameworks: listOf('frameworks'),
      responsibilities: listOf('responsibilities'),
      coreTestTopics: listOf('coreTestTopics'),
      confirmed: json['confirmed'] == true,
    );
  }
}

/// Model rekomendasi hasil analisis CV atau tes minat & bakat secara mendalam.
class CareerRecommendation {
  const CareerRecommendation({
    required this.sourceLabel,
    required this.primaryTrack,
    required this.alternativeTrack,
    required this.summary,
    required this.detectedSkills,
    this.educationSummary,
    this.experienceSummary,
    this.detectedFieldSummary,
    this.primaryMatchPercent = 86,
    this.alternativeMatchPercent = 72,
    this.strengths = const <String>[],
    this.improvementAreas = const <String>[],
  });

  final String sourceLabel;
  final CareerTrack primaryTrack;
  final CareerTrack alternativeTrack;
  final String summary;
  final List<String> detectedSkills;
  final String? educationSummary;
  final String? experienceSummary;
  final String? detectedFieldSummary;
  final int primaryMatchPercent;
  final int alternativeMatchPercent;
  final List<String> strengths;
  final List<String> improvementAreas;
}

/// Status lamaran di Pelacak Lamaran sesuai proposal Veruji.
enum ApplicationStatus {
  waiting(label: 'Menunggu panggilan'),
  interview(label: 'Wawancara'),
  rejected(label: 'Ditolak'),
  accepted(label: 'Diterima');

  const ApplicationStatus({required this.label});

  final String label;
}

/// Model lowongan & pelacak lamaran dengan progres independen per perusahaan.
class JobApplication {
  const JobApplication({
    required this.id,
    required this.companyName,
    required this.position,
    required this.track,
    required this.appliedAtLabel,
    required this.status,
    required this.requirementsSummary,
    this.isFromAiRecommendation = true,
    this.interviewDate,
    this.jobAnalysis,
    this.competencyPassed = false,
    this.latestCompetencyScore,
    this.competencyCompletedAtUtc,
    this.interviewCompleted = false,
    this.interviewCompletedAtUtc,
    this.firstDailyQuestAvailableAtUtc,
    this.dailyQuestCompletedDatesUtc = const <String>[],
    this.dailyQuestWeakTopics = const <String>[],
    this.dailyQuestImprovedTopics = const <String>[],
    this.lastDailyQuestDurationSec,
    this.skippedH1Review = false,
  });

  final String id;
  final String companyName;
  final String position;
  final CareerTrack track;
  final String appliedAtLabel;
  final ApplicationStatus status;
  final String requirementsSummary;
  final bool isFromAiRecommendation;

  /// Jadwal wawancara aktual dengan perusahaan (acuan Review H-1).
  final DateTime? interviewDate;

  /// Hasil analisis AI terhadap kriteria lowongan ini.
  final JobRequirementAnalysis? jobAnalysis;

  /// Progres independen Tes Kompeten, Wawancara AI, dan Daily Quest UTC per lowongan.
  final bool competencyPassed;
  final double? latestCompetencyScore;
  final DateTime? competencyCompletedAtUtc;
  final bool interviewCompleted;
  final DateTime? interviewCompletedAtUtc;
  final DateTime? firstDailyQuestAvailableAtUtc;
  final List<String> dailyQuestCompletedDatesUtc;
  final List<String> dailyQuestWeakTopics;
  final List<String> dailyQuestImprovedTopics;
  final int? lastDailyQuestDurationSec;
  final bool skippedH1Review;

  JobApplication copyWith({
    String? companyName,
    String? position,
    CareerTrack? track,
    ApplicationStatus? status,
    String? requirementsSummary,
    DateTime? interviewDate,
    bool clearInterviewDate = false,
    JobRequirementAnalysis? jobAnalysis,
    bool? competencyPassed,
    double? latestCompetencyScore,
    DateTime? competencyCompletedAtUtc,
    bool? interviewCompleted,
    DateTime? interviewCompletedAtUtc,
    DateTime? firstDailyQuestAvailableAtUtc,
    List<String>? dailyQuestCompletedDatesUtc,
    List<String>? dailyQuestWeakTopics,
    List<String>? dailyQuestImprovedTopics,
    int? lastDailyQuestDurationSec,
    bool? skippedH1Review,
  }) {
    return JobApplication(
      id: id,
      companyName: companyName ?? this.companyName,
      position: position ?? this.position,
      track: track ?? this.track,
      appliedAtLabel: appliedAtLabel,
      status: status ?? this.status,
      requirementsSummary: requirementsSummary ?? this.requirementsSummary,
      isFromAiRecommendation: isFromAiRecommendation,
      interviewDate:
          clearInterviewDate ? null : (interviewDate ?? this.interviewDate),
      jobAnalysis: jobAnalysis ?? this.jobAnalysis,
      competencyPassed: competencyPassed ?? this.competencyPassed,
      latestCompetencyScore:
          latestCompetencyScore ?? this.latestCompetencyScore,
      competencyCompletedAtUtc:
          competencyCompletedAtUtc ?? this.competencyCompletedAtUtc,
      interviewCompleted: interviewCompleted ?? this.interviewCompleted,
      interviewCompletedAtUtc:
          interviewCompletedAtUtc ?? this.interviewCompletedAtUtc,
      firstDailyQuestAvailableAtUtc:
          firstDailyQuestAvailableAtUtc ?? this.firstDailyQuestAvailableAtUtc,
      dailyQuestCompletedDatesUtc:
          dailyQuestCompletedDatesUtc ?? this.dailyQuestCompletedDatesUtc,
      dailyQuestWeakTopics: dailyQuestWeakTopics ?? this.dailyQuestWeakTopics,
      dailyQuestImprovedTopics:
          dailyQuestImprovedTopics ?? this.dailyQuestImprovedTopics,
      lastDailyQuestDurationSec:
          lastDailyQuestDurationSec ?? this.lastDailyQuestDurationSec,
      skippedH1Review: skippedH1Review ?? this.skippedH1Review,
    );
  }
}

/// Model ringkasan penilaian wawancara lisan berbasis data aktual.
class InterviewEvaluation {
  const InterviewEvaluation({
    required this.question,
    required this.transcript,
    required this.contentScore,
    required this.fluencyScore,
    required this.confidenceScore,
    required this.cameraFocusScore,
    required this.feedback,
    this.strengths = const <String>[],
    this.weaknesses = const <String>[],
    this.betterAnswerExample,
    this.practiceRecommendation,
    this.cameraFocusMeasured = true,
    this.isMeasurementIncomplete = false,
    String? evaluationStatus,
    this.jobApplicationId,
    this.trackId,
    this.sessionId,
    this.competencySessionId,
    this.completedAtUtc,
  }) : evaluationStatus = evaluationStatus ??
            (isMeasurementIncomplete ? 'PENDING_EVALUATION' : 'EVALUATED');

  final String question;
  final String transcript;
  final int contentScore;
  final int fluencyScore;
  final int confidenceScore;
  final int cameraFocusScore;
  final String feedback;
  final List<String> strengths;
  final List<String> weaknesses;
  final String? betterAnswerExample;
  final String? practiceRecommendation;
  final bool cameraFocusMeasured;
  final bool isMeasurementIncomplete;
  final String evaluationStatus;
  final String? jobApplicationId;
  final String? trackId;
  final String? sessionId;
  final String? competencySessionId;
  final DateTime? completedAtUtc;

  bool get isOfficiallyEvaluated =>
      !isMeasurementIncomplete && evaluationStatus == 'EVALUATED';

  Map<String, dynamic> toJson() => {
        if (jobApplicationId != null) 'jobApplicationId': jobApplicationId,
        if (trackId != null) 'trackId': trackId,
        if (sessionId != null) 'sessionId': sessionId,
        if (competencySessionId != null)
          'competencySessionId': competencySessionId,
        'question': question,
        'transcript': transcript,
        'contentScore': contentScore.clamp(0, 100),
        'fluencyScore': fluencyScore.clamp(0, 100),
        'confidenceScore': confidenceScore.clamp(0, 100),
        'cameraFocusScore': cameraFocusScore.clamp(0, 100),
        'feedback': feedback,
        'strengths': strengths.take(20).toList(),
        'weaknesses': weaknesses.take(20).toList(),
        'betterAnswerExample': betterAnswerExample,
        'practiceRecommendation': practiceRecommendation,
        'cameraFocusMeasured': cameraFocusMeasured,
        'isMeasurementIncomplete': isMeasurementIncomplete,
        'evaluationStatus': evaluationStatus,
        'completedAtUtc': completedAtUtc?.toIso8601String(),
      };

  factory InterviewEvaluation.fromJson(Map<String, dynamic> json) {
    final incomplete = json['isMeasurementIncomplete'] == true;
    return InterviewEvaluation(
      question: (json['question'] as String?) ?? '',
      transcript: (json['transcript'] as String?) ?? '',
      contentScore: ((json['contentScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
      fluencyScore: ((json['fluencyScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
      confidenceScore:
          ((json['confidenceScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
      cameraFocusScore:
          ((json['cameraFocusScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
      feedback: (json['feedback'] as String?) ?? '',
      strengths: (json['strengths'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      weaknesses: (json['weaknesses'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      betterAnswerExample: json['betterAnswerExample'] as String?,
      practiceRecommendation: json['practiceRecommendation'] as String?,
      cameraFocusMeasured: json['cameraFocusMeasured'] != false,
      isMeasurementIncomplete: incomplete,
      evaluationStatus: (json['evaluationStatus'] as String?) ??
          (incomplete ? 'PENDING_EVALUATION' : 'EVALUATED'),
      jobApplicationId: json['jobApplicationId'] as String?,
      trackId: json['trackId'] as String?,
      sessionId: json['sessionId'] as String?,
      competencySessionId: json['competencySessionId'] as String?,
      completedAtUtc: json['completedAtUtc'] is String
          ? DateTime.tryParse(json['completedAtUtc'] as String)?.toUtc()
          : null,
    );
  }

  int get averageScore {
    if (isMeasurementIncomplete) return 0;
    if (!cameraFocusMeasured) {
      return ((contentScore + fluencyScore + confidenceScore) / 3).round();
    }
    return ((contentScore + fluencyScore + confidenceScore + cameraFocusScore) /
            4)
        .round();
  }
}

/// Rincian evaluasi & saran AI per soal dalam satu riwayat pengerjaan.
class AttemptQuestionFeedback {
  const AttemptQuestionFeedback({
    required this.topic,
    required this.prompt,
    required this.userAnswer,
    required this.isCorrect,
    required this.aiFeedback,
  });

  final String topic;
  final String prompt;
  final String userAnswer;
  final bool isCorrect;
  final String aiFeedback;

  Map<String, dynamic> toJson() => {
        'topic': topic,
        'prompt': prompt,
        'userAnswer': userAnswer,
        'isCorrect': isCorrect,
        'aiFeedback': aiFeedback,
      };

  factory AttemptQuestionFeedback.fromJson(Map<String, dynamic> json) {
    return AttemptQuestionFeedback(
      topic: (json['topic'] as String?) ?? 'Umum',
      prompt: (json['prompt'] as String?) ?? '',
      userAnswer: (json['userAnswer'] as String?) ?? '',
      isCorrect: json['isCorrect'] == true,
      aiFeedback: (json['aiFeedback'] as String?) ?? '',
    );
  }
}

/// Riwayat pengerjaan tes/bab tiap user beserta nilai dan saran AI.
class AssessmentAttemptHistory {
  const AssessmentAttemptHistory({
    required this.id,
    required this.modeLabel,
    required this.level,
    required this.score,
    required this.passed,
    required this.completedAt,
    required this.items,
    this.sessionId,
    this.trackId,
    this.jobApplicationId,
    this.companyName,
    this.position,
    this.actualScore,
    this.baseScore,
    this.eligibleBonus,
    this.appliedBonus,
    this.disqualified = false,
    this.requirementsSnapshot,
    this.pendingGrading = false,
    this.configVersion,
  });

  final String id;
  final String modeLabel;
  final int level;
  final int score;
  final bool passed;
  final DateTime completedAt;
  final List<AttemptQuestionFeedback> items;
  final String? sessionId;
  final String? trackId;
  final String? jobApplicationId;
  final String? companyName;
  final String? position;
  final double? actualScore;
  final double? baseScore;
  final double? eligibleBonus;
  final double? appliedBonus;
  final bool disqualified;
  final String? requirementsSnapshot;
  final bool pendingGrading;
  final String? configVersion;

  List<AttemptQuestionFeedback> get wrongItems =>
      items.where((e) => !e.isCorrect).toList(growable: false);

  AssessmentAttemptHistory copyWith({
    int? score,
    double? actualScore,
    double? baseScore,
    double? eligibleBonus,
    double? appliedBonus,
    bool? passed,
    bool? disqualified,
    bool? pendingGrading,
    List<AttemptQuestionFeedback>? items,
  }) {
    return AssessmentAttemptHistory(
      id: id,
      modeLabel: modeLabel,
      level: level,
      score: score ?? this.score,
      passed: passed ?? this.passed,
      completedAt: completedAt,
      items: items ?? this.items,
      sessionId: sessionId,
      trackId: trackId,
      jobApplicationId: jobApplicationId,
      companyName: companyName,
      position: position,
      actualScore: actualScore ?? this.actualScore,
      baseScore: baseScore ?? this.baseScore,
      eligibleBonus: eligibleBonus ?? this.eligibleBonus,
      appliedBonus: appliedBonus ?? this.appliedBonus,
      disqualified: disqualified ?? this.disqualified,
      requirementsSnapshot: requirementsSnapshot,
      pendingGrading: pendingGrading ?? this.pendingGrading,
      configVersion: configVersion,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'modeLabel': modeLabel,
        'level': level,
        'score': score,
        'passed': passed,
        'completedAt': completedAt.toIso8601String(),
        'items': items.take(10).map((e) => e.toJson()).toList(),
        if (sessionId != null) 'sessionId': sessionId,
        if (trackId != null) 'trackId': trackId,
        if (jobApplicationId != null) 'jobApplicationId': jobApplicationId,
        if (companyName != null) 'companyName': companyName,
        if (position != null) 'position': position,
        if (actualScore != null) 'actualScore': actualScore,
        if (baseScore != null) 'baseScore': baseScore,
        if (eligibleBonus != null) 'eligibleBonus': eligibleBonus,
        if (appliedBonus != null) 'appliedBonus': appliedBonus,
        'disqualified': disqualified,
        if (requirementsSnapshot != null)
          'requirementsSnapshot': requirementsSnapshot,
        'pendingGrading': pendingGrading,
        if (configVersion != null) 'configVersion': configVersion,
      };

  factory AssessmentAttemptHistory.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List?) ?? const [];
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(AttemptQuestionFeedback.fromJson)
        .toList(growable: false);
    final rawDate = json['completedAt'];
    final parsedDate = rawDate is String
        ? (DateTime.tryParse(rawDate) ?? DateTime.now())
        : DateTime.now();
    return AssessmentAttemptHistory(
      id: (json['id'] as String?) ??
          'att_${DateTime.now().millisecondsSinceEpoch}',
      modeLabel: (json['modeLabel'] as String?) ?? 'Tes Level',
      level: ((json['level'] as num?)?.toInt() ?? 1).clamp(1, 10),
      score: ((json['score'] as num?)?.toInt() ?? 0).clamp(0, 100),
      passed: json['passed'] == true,
      completedAt: parsedDate,
      items: items,
      sessionId: json['sessionId'] as String?,
      trackId: json['trackId'] as String?,
      jobApplicationId: json['jobApplicationId'] as String?,
      companyName: json['companyName'] as String?,
      position: json['position'] as String?,
      actualScore: (json['actualScore'] as num?)?.toDouble(),
      baseScore: (json['baseScore'] as num?)?.toDouble(),
      eligibleBonus: (json['eligibleBonus'] as num?)?.toDouble(),
      appliedBonus: (json['appliedBonus'] as num?)?.toDouble(),
      disqualified: json['disqualified'] == true,
      requirementsSnapshot: json['requirementsSnapshot'] as String?,
      pendingGrading: json['pendingGrading'] == true,
      configVersion: json['configVersion'] as String?,
    );
  }
}

/// Helper warna status lamaran.
Color applicationStatusColor(ApplicationStatus status) {
  return switch (status) {
    ApplicationStatus.waiting => const Color(0xFF3D6BFF),
    ApplicationStatus.interview => const Color(0xFFFFB930),
    ApplicationStatus.rejected => const Color(0xFFD63B4B),
    ApplicationStatus.accepted => const Color(0xFF2FBF8F),
  };
}
