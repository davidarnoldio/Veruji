export type Difficulty = 'easy' | 'medium' | 'hard';
export type QuestionType = 'essay' | 'syntaxCompletion';
export type AssessmentMode =
  | 'learning'
  | 'competency'
  | 'practice'
  | 'daily_quest'
  | 'interview';

export interface StoredQuestion {
  id: string;
  topic: string;
  type: QuestionType;
  difficulty: Difficulty;
  prompt: string;
  hint: string;
  codeBefore?: string;
  codeAfter?: string;
  rubric: string; // Server-only, never sent to client
}

export const COMPETENCY_CONFIG = {
  version: '2026-12-31.v2',
  mode: 'competency' as const,
  requiredCompletedChapters: 6,
  questionCount: 8,
  totalDurationSeconds: 5400,
  passingScoreMilli: 90000,
  maximumScoreMilli: 100000,
  maximumBonusMilli: 5000,
  requiredDistribution: [
    'easy',
    'easy',
    'medium',
    'medium',
    'medium',
    'medium',
    'hard',
    'hard',
  ] as readonly Difficulty[],
  groups: {
    easy: {
      questionCount: 2,
      durationSeconds: 600,
      weight: 0.1,
      pointsPerCorrectMilli: 5000,
      bonusThresholdMs: 510 * 1000,
      bonusPerCorrectMilli: 250,
    },
    medium: {
      questionCount: 4,
      durationSeconds: 1800,
      weight: 0.3,
      pointsPerCorrectMilli: 7500,
      bonusThresholdMs: 1530 * 1000,
      bonusPerCorrectMilli: 375,
    },
    hard: {
      questionCount: 2,
      durationSeconds: 3000,
      weight: 0.6,
      pointsPerCorrectMilli: 30000,
      bonusThresholdMs: 2550 * 1000,
      bonusPerCorrectMilli: 1500,
    },
  },
} as const;

/**
 * Kebijakan kanonik normalisasi mode asesmen (V2 Regression Fix).
 * Mengembalikan `null` untuk mode tidak dikenal agar endpoint dapat menolak
 * input ilegal tanpa fallback diam-diam ke mode belajar.
 */
export function parseCanonicalAssessmentMode(
  rawMode: unknown,
): AssessmentMode | null {
  const m = String(rawMode ?? '').trim().toLowerCase();
  if (m === 'tes_bab' || m === 'tes_belajar' || m === 'learning') {
    return 'learning';
  }
  if (
    m === 'competency' ||
    m === 'tes_kompeten' ||
    m === 'tes_kompeten_akhir'
  ) {
    return 'competency';
  }
  if (m === 'daily_quest') return 'daily_quest';
  if (m === 'interview') return 'interview';
  if (m === 'practice') return 'practice';
  return null;
}

export function normalizeAssessmentMode(rawMode: string): AssessmentMode {
  return parseCanonicalAssessmentMode(rawMode) ?? 'learning';
}

export function isCompetencyMode(rawMode: string): boolean {
  return parseCanonicalAssessmentMode(rawMode) === 'competency';
}

export interface CompetencyGroupScoreBreakdown {
  difficulty: Difficulty;
  totalQuestions: number;
  correctCount: number;
  elapsedMilliseconds: number;
  baseScoreMilli: number;
  bonusScoreMilli: number;
  baseScore: number;
  bonusScore: number;
  bonusEligible: boolean;
}

export interface CompetencyScoreBreakdown {
  easy: CompetencyGroupScoreBreakdown;
  medium: CompetencyGroupScoreBreakdown;
  hard: CompetencyGroupScoreBreakdown;
  totalBaseScoreMilli: number;
  totalEligibleBonusMilli: number;
  appliedBonusMilli: number;
  finalScoreMilli: number;
  totalBaseScore: number;
  totalEligibleBonus: number;
  appliedBonus: number;
  actualFinalScore: number;
  formattedFinalScore: string;
  passed: boolean;
  disqualified: boolean;
}

export function computeCompetencyScore(input: {
  easyCorrectCount: number;
  easyElapsedMs: number;
  mediumCorrectCount: number;
  mediumElapsedMs: number;
  hardCorrectCount: number;
  hardElapsedMs: number;
  disqualified?: boolean;
}): CompetencyScoreBreakdown {
  const disqualified = Boolean(input.disqualified);

  const calcGroup = (
    diff: Difficulty,
    correctRaw: number,
    elapsedRawMs: number,
  ): CompetencyGroupScoreBreakdown => {
    const cfg = COMPETENCY_CONFIG.groups[diff];
    const correctCount = disqualified
      ? 0
      : Math.max(0, Math.min(cfg.questionCount, Math.trunc(correctRaw)));
    const elapsedMilliseconds = Math.max(0, Math.trunc(elapsedRawMs));
    // Strict < (exclusive), NOT <=
    const bonusEligible =
      !disqualified && elapsedMilliseconds < cfg.bonusThresholdMs;
    const baseScoreMilli = correctCount * cfg.pointsPerCorrectMilli;
    const bonusScoreMilli = bonusEligible
      ? correctCount * cfg.bonusPerCorrectMilli
      : 0;
    return {
      difficulty: diff,
      totalQuestions: cfg.questionCount,
      correctCount,
      elapsedMilliseconds,
      baseScoreMilli,
      bonusScoreMilli,
      baseScore: baseScoreMilli / 1000,
      bonusScore: bonusScoreMilli / 1000,
      bonusEligible,
    };
  };

  const easy = calcGroup('easy', input.easyCorrectCount, input.easyElapsedMs);
  const medium = calcGroup(
    'medium',
    input.mediumCorrectCount,
    input.mediumElapsedMs,
  );
  const hard = calcGroup('hard', input.hardCorrectCount, input.hardElapsedMs);

  if (disqualified) {
    return {
      easy,
      medium,
      hard,
      totalBaseScoreMilli: 0,
      totalEligibleBonusMilli: 0,
      appliedBonusMilli: 0,
      finalScoreMilli: 0,
      totalBaseScore: 0,
      totalEligibleBonus: 0,
      appliedBonus: 0,
      actualFinalScore: 0,
      formattedFinalScore: '0.00',
      passed: false,
      disqualified: true,
    };
  }

  const totalBaseScoreMilli =
    easy.baseScoreMilli + medium.baseScoreMilli + hard.baseScoreMilli;
  const totalEligibleBonusMilli =
    easy.bonusScoreMilli + medium.bonusScoreMilli + hard.bonusScoreMilli;
  const appliedBonusMilli =
    totalBaseScoreMilli >= COMPETENCY_CONFIG.maximumScoreMilli
      ? 0
      : Math.min(
          totalEligibleBonusMilli,
          COMPETENCY_CONFIG.maximumScoreMilli - totalBaseScoreMilli,
        );
  const finalScoreMilli = Math.min(
    COMPETENCY_CONFIG.maximumScoreMilli,
    totalBaseScoreMilli + appliedBonusMilli,
  );
  const actualFinalScore = finalScoreMilli / 1000;
  const passed = finalScoreMilli >= COMPETENCY_CONFIG.passingScoreMilli;

  return {
    easy,
    medium,
    hard,
    totalBaseScoreMilli,
    totalEligibleBonusMilli,
    appliedBonusMilli,
    finalScoreMilli,
    totalBaseScore: totalBaseScoreMilli / 1000,
    totalEligibleBonus: totalEligibleBonusMilli / 1000,
    appliedBonus: appliedBonusMilli / 1000,
    actualFinalScore,
    formattedFinalScore: actualFinalScore.toFixed(2),
    passed,
    disqualified: false,
  };
}

export interface QuestionValidationResult {
  valid: boolean;
  reason?: string;
}

/**
 * Validasi ketat 8 soal Tes Kompeten sebelum status sesi menjadi READY:
 * - Tepat 8 soal, distribusi tepat 2 easy, 4 medium, 2 hard (sesuai urutan)
 * - ID unik, prompt non-kosong, tipe valid, rubrik non-kosong, tidak duplikat.
 */
export function validateCompetencyQuestions(
  questions: StoredQuestion[],
): QuestionValidationResult {
  if (questions.length !== COMPETENCY_CONFIG.questionCount) {
    return {
      valid: false,
      reason: `Jumlah soal harus tepat ${COMPETENCY_CONFIG.questionCount}, ditemukan ${questions.length}.`,
    };
  }

  const seenIds = new Set<string>();
  const seenPrompts = new Set<string>();
  for (let i = 0; i < questions.length; i++) {
    const q = questions[i];
    const expectedDiff = COMPETENCY_CONFIG.requiredDistribution[i];
    if (!q.id || !q.id.trim()) {
      return { valid: false, reason: `Soal #${i + 1} tidak memiliki ID.` };
    }
    if (seenIds.has(q.id)) {
      return { valid: false, reason: `ID soal duplikat: ${q.id}.` };
    }
    seenIds.add(q.id);

    if (q.difficulty !== expectedDiff) {
      return {
        valid: false,
        reason: `Distribusi kesulitan salah pada soal #${i + 1}: diharapkan ${expectedDiff}, ditemukan ${q.difficulty}.`,
      };
    }

    if (q.type !== 'essay' && q.type !== 'syntaxCompletion') {
      return { valid: false, reason: `Tipe soal tidak didukung: ${q.type}.` };
    }

    const promptNorm = (q.prompt ?? '').trim().toLowerCase();
    if (promptNorm.length < 10) {
      return { valid: false, reason: `Prompt soal #${i + 1} kosong atau terlalu pendek.` };
    }
    if (seenPrompts.has(promptNorm)) {
      return { valid: false, reason: `Prompt soal duplikat pada soal #${i + 1}.` };
    }
    seenPrompts.add(promptNorm);

    if (!(q.rubric ?? '').trim()) {
      return { valid: false, reason: `Rubrik penilaian kosong pada soal #${i + 1}.` };
    }
  }

  return { valid: true };
}
