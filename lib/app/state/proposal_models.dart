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

/// Helper warna status lamaran.
Color applicationStatusColor(ApplicationStatus status) {
  return switch (status) {
    ApplicationStatus.waiting => const Color(0xFF3D6BFF),
    ApplicationStatus.interview => const Color(0xFFFFB930),
    ApplicationStatus.rejected => const Color(0xFFD63B4B),
    ApplicationStatus.accepted => const Color(0xFF2FBF8F),
  };
}
