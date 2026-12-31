import 'package:flutter/material.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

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

/// Model lowongan & pelacak lamaran.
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
  });

  final String id;
  final String companyName;
  final String position;
  final CareerTrack track;
  final String appliedAtLabel;
  final ApplicationStatus status;
  final String requirementsSummary;
  final bool isFromAiRecommendation;

  JobApplication copyWith({
    ApplicationStatus? status,
  }) {
    return JobApplication(
      id: id,
      companyName: companyName,
      position: position,
      track: track,
      appliedAtLabel: appliedAtLabel,
      status: status ?? this.status,
      requirementsSummary: requirementsSummary,
      isFromAiRecommendation: isFromAiRecommendation,
    );
  }
}

/// Model ringkasan penilaian wawancara lisan (4 aspek proposal Veruji).
class InterviewEvaluation {
  const InterviewEvaluation({
    required this.question,
    required this.transcript,
    required this.contentScore,
    required this.fluencyScore,
    required this.confidenceScore,
    required this.cameraFocusScore,
    required this.feedback,
  });

  final String question;
  final String transcript;
  final int contentScore;
  final int fluencyScore;
  final int confidenceScore;
  final int cameraFocusScore;
  final String feedback;

  int get averageScore =>
      ((contentScore + fluencyScore + confidenceScore + cameraFocusScore) / 4)
          .round();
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
  });

  final String id;
  final String modeLabel;
  final int level;
  final int score;
  final bool passed;
  final DateTime completedAt;
  final List<AttemptQuestionFeedback> items;

  List<AttemptQuestionFeedback> get wrongItems =>
      items.where((e) => !e.isCorrect).toList(growable: false);

  Map<String, dynamic> toJson() => {
        'id': id,
        'modeLabel': modeLabel,
        'level': level,
        'score': score,
        'passed': passed,
        'completedAt': completedAt.toIso8601String(),
        'items': items.take(10).map((e) => e.toJson()).toList(),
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
