import 'package:langkah_karier/features/assessment/domain/question.dart';

/// Konfigurasi terpusat untuk satu kelompok tingkat kesulitan Tes Kompeten.
class CompetencyGroupConfig {
  const CompetencyGroupConfig({
    required this.difficulty,
    required this.label,
    required this.questionCount,
    required this.durationSeconds,
    required this.weight,
    required this.pointsPerCorrectMilli,
    required this.bonusThresholdSeconds,
    required this.bonusPerCorrectMilli,
  });

  final QuestionDifficulty difficulty;
  final String label;
  final int questionCount;
  final int durationSeconds;
  final double weight;

  /// Poin dasar per jawaban benar dalam satuan milli-poin (×1000) untuk
  /// menghindari kesalahan floating-point:
  /// - Easy: 5.0 = 5000
  /// - Medium: 7.5 = 7500
  /// - Hard: 30.0 = 30000
  final int pointsPerCorrectMilli;

  /// Batas waktu bonus (eksklusif: `elapsedSeconds < bonusThresholdSeconds`).
  final int bonusThresholdSeconds;

  /// Bonus per jawaban benar dalam satuan milli-poin (×1000):
  /// - Easy: 0.25 = 250
  /// - Medium: 0.375 = 375
  /// - Hard: 1.5 = 1500
  final int bonusPerCorrectMilli;

  double get pointsPerCorrect => pointsPerCorrectMilli / 1000.0;
  double get bonusPerCorrect => bonusPerCorrectMilli / 1000.0;
}

/// Konfigurasi resmi Tes Kompeten VERUJI (sinkron dengan backend).
abstract final class CompetencyExamConfig {
  static const String mode = 'competency';
  static const int requiredCompletedChapters = 6;
  static const int totalChapters = 10;
  static const int learningPassingScore = 85;
  static const int questionCount = 8;
  static const int totalDurationSeconds = 5400; // 90 menit
  static const double passingScore = 90.0;
  static const int passingScoreMilli = 90000;
  static const int maximumScoreMilli = 100000;
  static const int maximumBonusMilli = 5000;

  static const CompetencyGroupConfig easy = CompetencyGroupConfig(
    difficulty: QuestionDifficulty.easy,
    label: 'Kelompok Mudah',
    questionCount: 2,
    durationSeconds: 600, // 10 menit
    weight: 0.10,
    pointsPerCorrectMilli: 5000, // 5 poin
    bonusThresholdSeconds: 510, // < 08:30.000
    bonusPerCorrectMilli: 250, // 0.25 poin
  );

  static const CompetencyGroupConfig medium = CompetencyGroupConfig(
    difficulty: QuestionDifficulty.medium,
    label: 'Kelompok Sedang',
    questionCount: 4,
    durationSeconds: 1800, // 30 menit
    weight: 0.30,
    pointsPerCorrectMilli: 7500, // 7.5 poin
    bonusThresholdSeconds: 1530, // < 25:30.000
    bonusPerCorrectMilli: 375, // 0.375 poin
  );

  static const CompetencyGroupConfig hard = CompetencyGroupConfig(
    difficulty: QuestionDifficulty.hard,
    label: 'Kelompok Sulit',
    questionCount: 2,
    durationSeconds: 3000, // 50 menit
    weight: 0.60,
    pointsPerCorrectMilli: 30000, // 30 poin
    bonusThresholdSeconds: 2550, // < 42:30.000
    bonusPerCorrectMilli: 1500, // 1.5 poin
  );

  static const List<CompetencyGroupConfig> groups = <CompetencyGroupConfig>[
    easy,
    medium,
    hard,
  ];

  static const List<QuestionDifficulty> requiredDistribution =
      <QuestionDifficulty>[
    QuestionDifficulty.easy,
    QuestionDifficulty.easy,
    QuestionDifficulty.medium,
    QuestionDifficulty.medium,
    QuestionDifficulty.medium,
    QuestionDifficulty.medium,
    QuestionDifficulty.hard,
    QuestionDifficulty.hard,
  ];

  static CompetencyGroupConfig groupFor(QuestionDifficulty difficulty) {
    return switch (difficulty) {
      QuestionDifficulty.easy => easy,
      QuestionDifficulty.medium => medium,
      QuestionDifficulty.hard => hard,
    };
  }

  /// Memvalidasi bahwa daftar soal memenuhi tepat 8 soal dengan distribusi 2-4-2.
  static bool isValidDistribution(List<AssessmentQuestion> questions) {
    if (questions.length != questionCount) return false;
    for (var i = 0; i < requiredDistribution.length; i++) {
      if (questions[i].difficulty != requiredDistribution[i]) {
        return false;
      }
    }
    return true;
  }
}

/// Rincian hasil satu kelompok tingkat kesulitan.
class CompetencyGroupScoreBreakdown {
  const CompetencyGroupScoreBreakdown({
    required this.difficulty,
    required this.totalQuestions,
    required this.correctCount,
    required this.elapsedMilliseconds,
    required this.baseScoreMilli,
    required this.bonusScoreMilli,
    required this.bonusEligible,
  });

  final QuestionDifficulty difficulty;
  final int totalQuestions;
  final int correctCount;
  final int elapsedMilliseconds;
  final int baseScoreMilli;
  final int bonusScoreMilli;
  final bool bonusEligible;

  double get baseScore => baseScoreMilli / 1000.0;
  double get bonusScore => bonusScoreMilli / 1000.0;
  int get elapsedSeconds => elapsedMilliseconds ~/ 1000;

  Map<String, dynamic> toJson() => {
        'difficulty': difficulty.name,
        'totalQuestions': totalQuestions,
        'correctCount': correctCount,
        'elapsedMilliseconds': elapsedMilliseconds,
        'baseScore': baseScore,
        'bonusScore': bonusScore,
        'bonusEligible': bonusEligible,
      };
}

/// Rincian lengkap hasil penilaian Tes Kompeten dengan presisi milli-poin.
class CompetencyScoreBreakdown {
  const CompetencyScoreBreakdown({
    required this.easy,
    required this.medium,
    required this.hard,
    required this.totalBaseScoreMilli,
    required this.totalEligibleBonusMilli,
    required this.appliedBonusMilli,
    required this.finalScoreMilli,
    required this.passed,
    required this.disqualified,
  });

  final CompetencyGroupScoreBreakdown easy;
  final CompetencyGroupScoreBreakdown medium;
  final CompetencyGroupScoreBreakdown hard;
  final int totalBaseScoreMilli;
  final int totalEligibleBonusMilli;
  final int appliedBonusMilli;
  final int finalScoreMilli;
  final bool passed;
  final bool disqualified;

  double get totalBaseScore => totalBaseScoreMilli / 1000.0;
  double get totalEligibleBonus => totalEligibleBonusMilli / 1000.0;
  double get appliedBonus => appliedBonusMilli / 1000.0;

  /// Nilai aktual sebelum pembulatan tampilan (digunakan untuk keputusan lulus).
  double get actualFinalScore => finalScoreMilli / 1000.0;

  /// Nilai tampilan dengan tepat dua angka desimal (mis. 91.875 -> "91.88").
  String get formattedFinalScore => actualFinalScore.toStringAsFixed(2);

  int get totalCorrectCount =>
      easy.correctCount + medium.correctCount + hard.correctCount;
  int get totalWrongCount =>
      CompetencyExamConfig.questionCount - totalCorrectCount;

  Map<String, dynamic> toJson() => {
        'easy': easy.toJson(),
        'medium': medium.toJson(),
        'hard': hard.toJson(),
        'totalBaseScore': totalBaseScore,
        'totalEligibleBonus': totalEligibleBonus,
        'appliedBonus': appliedBonus,
        'actualFinalScore': actualFinalScore,
        'formattedFinalScore': formattedFinalScore,
        'passed': passed,
        'disqualified': disqualified,
      };
}

/// Mesin perhitungan resmi Tes Kompeten (integer scaled milli-points).
abstract final class CompetencyScoreCalculator {
  static CompetencyScoreBreakdown calculate({
    required int easyCorrectCount,
    required int easyElapsedMs,
    required int mediumCorrectCount,
    required int mediumElapsedMs,
    required int hardCorrectCount,
    required int hardElapsedMs,
    bool disqualified = false,
  }) {
    final safeEasyCorrect =
        easyCorrectCount.clamp(0, CompetencyExamConfig.easy.questionCount);
    final safeMediumCorrect =
        mediumCorrectCount.clamp(0, CompetencyExamConfig.medium.questionCount);
    final safeHardCorrect =
        hardCorrectCount.clamp(0, CompetencyExamConfig.hard.questionCount);

    final easyGroup = _computeGroup(
      config: CompetencyExamConfig.easy,
      correctCount: disqualified ? 0 : safeEasyCorrect,
      elapsedMs: easyElapsedMs,
      disqualified: disqualified,
    );
    final mediumGroup = _computeGroup(
      config: CompetencyExamConfig.medium,
      correctCount: disqualified ? 0 : safeMediumCorrect,
      elapsedMs: mediumElapsedMs,
      disqualified: disqualified,
    );
    final hardGroup = _computeGroup(
      config: CompetencyExamConfig.hard,
      correctCount: disqualified ? 0 : safeHardCorrect,
      elapsedMs: hardElapsedMs,
      disqualified: disqualified,
    );

    if (disqualified) {
      return CompetencyScoreBreakdown(
        easy: easyGroup,
        medium: mediumGroup,
        hard: hardGroup,
        totalBaseScoreMilli: 0,
        totalEligibleBonusMilli: 0,
        appliedBonusMilli: 0,
        finalScoreMilli: 0,
        passed: false,
        disqualified: true,
      );
    }

    final baseMilli = easyGroup.baseScoreMilli +
        mediumGroup.baseScoreMilli +
        hardGroup.baseScoreMilli;
    final eligibleBonusMilli = easyGroup.bonusScoreMilli +
        mediumGroup.bonusScoreMilli +
        hardGroup.bonusScoreMilli;

    final int appliedBonusMilli;
    if (baseMilli >= CompetencyExamConfig.maximumScoreMilli) {
      appliedBonusMilli = 0;
    } else {
      final headroom = CompetencyExamConfig.maximumScoreMilli - baseMilli;
      appliedBonusMilli =
          eligibleBonusMilli < headroom ? eligibleBonusMilli : headroom;
    }

    final rawFinalMilli = baseMilli + appliedBonusMilli;
    final finalMilli = rawFinalMilli > CompetencyExamConfig.maximumScoreMilli
        ? CompetencyExamConfig.maximumScoreMilli
        : rawFinalMilli;

    // Keputusan kelulusan memakai nilai aktual sebelum pembulatan tampilan.
    final passed = finalMilli >= CompetencyExamConfig.passingScoreMilli;

    return CompetencyScoreBreakdown(
      easy: easyGroup,
      medium: mediumGroup,
      hard: hardGroup,
      totalBaseScoreMilli: baseMilli,
      totalEligibleBonusMilli: eligibleBonusMilli,
      appliedBonusMilli: appliedBonusMilli,
      finalScoreMilli: finalMilli,
      passed: passed,
      disqualified: false,
    );
  }

  static CompetencyGroupScoreBreakdown _computeGroup({
    required CompetencyGroupConfig config,
    required int correctCount,
    required int elapsedMs,
    required bool disqualified,
  }) {
    final safeElapsedMs = elapsedMs < 0 ? 0 : elapsedMs;
    final thresholdMs = config.bonusThresholdSeconds * 1000;
    // WAJIB operator < (eksklusif), bukan <=.
    // 08:29.999 (509999 ms) < 510000 ms -> dapat bonus.
    // 08:30.000 (510000 ms) < 510000 ms -> false, tidak dapat bonus.
    final bonusEligible = !disqualified && safeElapsedMs < thresholdMs;
    final baseMilli = correctCount * config.pointsPerCorrectMilli;
    final bonusMilli =
        bonusEligible ? correctCount * config.bonusPerCorrectMilli : 0;

    return CompetencyGroupScoreBreakdown(
      difficulty: config.difficulty,
      totalQuestions: config.questionCount,
      correctCount: correctCount,
      elapsedMilliseconds: safeElapsedMs,
      baseScoreMilli: baseMilli,
      bonusScoreMilli: bonusMilli,
      bonusEligible: bonusEligible,
    );
  }
}
