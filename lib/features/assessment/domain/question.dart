enum QuestionType {
  essay(label: 'Esai'),
  syntaxCompletion(label: 'Lengkapi sintaks');

  const QuestionType({required this.label});

  final String label;
}

/// Tingkat kesulitan soal dengan durasi timer yang mengikuti kesulitan (PDF hal. 3).
enum QuestionDifficulty {
  easy(label: 'Mudah', timeLimitSeconds: 60),
  medium(label: 'Sedang', timeLimitSeconds: 90),
  hard(label: 'Sulit', timeLimitSeconds: 120);

  const QuestionDifficulty({
    required this.label,
    required this.timeLimitSeconds,
  });

  final String label;
  final int timeLimitSeconds;
}

class AssessmentQuestion {
  const AssessmentQuestion({
    required this.id,
    required this.topic,
    required this.type,
    required this.prompt,
    required this.hint,
    required this.expectedKeywords,
    this.difficulty = QuestionDifficulty.medium,
    this.codeBefore,
    this.codeAfter,
    this.expectedSnippet,
  });

  final String id;
  final String topic;
  final QuestionType type;
  final QuestionDifficulty difficulty;
  final String prompt;
  final String hint;
  final List<String> expectedKeywords;
  final String? codeBefore;
  final String? codeAfter;
  final String? expectedSnippet;

  /// Batas waktu soal mengikuti tingkat kesulitan.
  int get timeLimitSeconds => difficulty.timeLimitSeconds;

  /// Batas kecepatan acuan (75% dari timer) untuk menandai pengerjaan lambat.
  int get slowThresholdSeconds => (timeLimitSeconds * 0.75).round();
}

class QuestionAnswerRecord {
  const QuestionAnswerRecord({
    required this.question,
    required this.answer,
    required this.elapsed,
    required this.isCorrect,
    required this.isSlow,
    this.timedOut = false,
    this.aiFeedback,
  });

  final AssessmentQuestion question;
  final String answer;
  final Duration elapsed;
  final bool isCorrect;
  final bool isSlow;
  final bool timedOut;
  final String? aiFeedback;
}

class AssessmentResult {
  const AssessmentResult({
    required this.level,
    required this.score,
    required this.passed,
    required this.terminatedByViolation,
    required this.records,
    required this.nextRecommendedDifficulty,
  });

  final int level;
  final int score;
  final bool passed;
  final bool terminatedByViolation;
  final List<QuestionAnswerRecord> records;

  /// Tingkat kesulitan adaptif untuk level berikutnya berdasarkan jawaban & waktu.
  final QuestionDifficulty nextRecommendedDifficulty;

  /// Topik yang salah atau lambat akan dilatih lagi dengan soal baru.
  List<String> get retrainTopics {
    final seen = <String>{};
    final result = <String>[];
    for (final record in records) {
      if (!record.isCorrect || record.isSlow || record.timedOut) {
        if (seen.add(record.question.topic)) {
          result.add(record.question.topic);
        }
      }
    }
    return result;
  }
}
