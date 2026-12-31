import test from 'node:test';
import assert from 'node:assert/strict';
import {
  COMPETENCY_CONFIG,
  computeCompetencyScore,
  isCompetencyMode,
  normalizeAssessmentMode,
  validateCompetencyQuestions,
  type StoredQuestion,
} from './scoring.js';
import { VerujiDurableStore, type PersistedAssessmentSession } from './store.js';

function makeValid8Questions(): StoredQuestion[] {
  return COMPETENCY_CONFIG.requiredDistribution.map((diff, i) => ({
    id: `sess_q${i + 1}`,
    topic: `Topik ${i + 1}`,
    type: i % 2 === 0 ? 'essay' : 'syntaxCompletion',
    difficulty: diff,
    prompt: `Pertanyaan teknis kompetensi nomor ${i + 1} untuk pengujian resmi VERUJI.`,
    hint: 'Gunakan pendekatan teknis yang terstruktur.',
    rubric: 'Jawaban harus mencakup konsep inti dan alasan teknis.',
  }));
}

test('Simulasi wajib: Easy 1/2 (7m), Medium 3/4 (24m), Hard 2/2 (40m) = 91.875 -> 91.88 LULUS', () => {
  const res = computeCompetencyScore({
    easyCorrectCount: 1,
    easyElapsedMs: 7 * 60 * 1000,
    mediumCorrectCount: 3,
    mediumElapsedMs: 24 * 60 * 1000,
    hardCorrectCount: 2,
    hardElapsedMs: 40 * 60 * 1000,
  });

  assert.equal(res.totalBaseScore, 87.5);
  assert.equal(res.totalEligibleBonus, 4.375);
  assert.equal(res.appliedBonus, 4.375);
  assert.equal(res.actualFinalScore, 91.875);
  assert.equal(res.formattedFinalScore, '91.88');
  assert.equal(res.passed, true);
});

test('Exhaustive 720-combination scoring regression (3x5x3x8x2 = 720)', () => {
  let count = 0;
  for (let easy = 0; easy <= 2; easy++) {
    for (let med = 0; med <= 4; med++) {
      for (let hard = 0; hard <= 2; hard++) {
        for (const easyBonus of [true, false]) {
          for (const medBonus of [true, false]) {
            for (const hardBonus of [true, false]) {
              for (const dq of [false, true]) {
                count += 1;
                const res = computeCompetencyScore({
                  easyCorrectCount: easy,
                  easyElapsedMs: easyBonus ? 509_999 : 510_000,
                  mediumCorrectCount: med,
                  mediumElapsedMs: medBonus ? 1_529_999 : 1_530_000,
                  hardCorrectCount: hard,
                  hardElapsedMs: hardBonus ? 2_549_999 : 2_550_000,
                  disqualified: dq,
                });

                if (dq) {
                  assert.equal(res.finalScoreMilli, 0);
                  assert.equal(res.appliedBonusMilli, 0);
                  assert.equal(res.passed, false);
                  continue;
                }

                const expBaseMilli = easy * 5000 + med * 7500 + hard * 30000;
                const expEligMilli =
                  (easyBonus ? easy * 250 : 0) +
                  (medBonus ? med * 375 : 0) +
                  (hardBonus ? hard * 1500 : 0);
                const expAppliedMilli =
                  expBaseMilli >= 100000
                    ? 0
                    : Math.min(expEligMilli, 100000 - expBaseMilli);
                const expFinalMilli = Math.min(100000, expBaseMilli + expAppliedMilli);

                assert.equal(res.totalBaseScoreMilli, expBaseMilli);
                assert.equal(res.totalEligibleBonusMilli, expEligMilli);
                assert.equal(res.appliedBonusMilli, expAppliedMilli);
                assert.equal(res.finalScoreMilli, expFinalMilli);
                assert.equal(res.passed, expFinalMilli >= 90000);
                assert.ok(res.actualFinalScore <= 100);
              }
            }
          }
        }
      }
    }
  }
  assert.equal(count, 720);
});

test('Mode normalization & strict 8-question validator', () => {
  assert.equal(isCompetencyMode('competency'), true);
  assert.equal(isCompetencyMode('tes_kompeten_akhir'), true);
  assert.equal(normalizeAssessmentMode('tes_belajar'), 'learning');

  const valid = makeValid8Questions();
  assert.equal(validateCompetencyQuestions(valid).valid, true);

  // 7 soal -> ditolak
  assert.equal(validateCompetencyQuestions(valid.slice(0, 7)).valid, false);

  // Distribusi salah -> ditolak
  const wrongDist = makeValid8Questions();
  wrongDist[0].difficulty = 'hard';
  assert.equal(validateCompetencyQuestions(wrongDist).valid, false);

  // ID duplikat -> ditolak
  const dupId = makeValid8Questions();
  dupId[1].id = dupId[0].id;
  assert.equal(validateCompetencyQuestions(dupId).valid, false);

  // Rubrik kosong -> ditolak
  const emptyRubric = makeValid8Questions();
  emptyRubric[3].rubric = '   ';
  assert.equal(validateCompetencyQuestions(emptyRubric).valid, false);
});

test('VerujiDurableStore: session persistence, revision-safe draft, and incident deduplication', async () => {
  const store = new VerujiDurableStore();
  const session: PersistedAssessmentSession = {
    sessionId: 'sess_test_1',
    userId: 'user_1',
    track: 'backend',
    level: 6,
    mode: 'competency',
    configVersion: COMPETENCY_CONFIG.version,
    jobApplicationId: 'app_1',
    questions: makeValid8Questions(),
    status: 'READY',
    createdAtMs: Date.now(),
    expiresAtMs: Date.now() + 3600_000,
    currentQuestionIndex: 0,
    currentGroup: 'easy',
    groups: {
      easy: { locked: false },
      medium: { locked: false },
      hard: { locked: false },
    },
    drafts: {},
    warningCount: 0,
    incidents: [],
  };

  await store.saveSession(session);
  const loaded = await store.getSession('sess_test_1');
  assert.ok(loaded);
  assert.equal(loaded.questions.length, 8);

  // Revision 2 disimpan, lalu revision 1 (lebih lama) TIDAK boleh menimpa!
  await store.saveDraft('sess_test_1', {
    questionId: 'sess_q1',
    answer: 'Jawaban revisi terbaru',
    revision: 2,
    updatedAtMs: Date.now(),
  });
  await store.saveDraft('sess_test_1', {
    questionId: 'sess_q1',
    answer: 'Jawaban lama',
    revision: 1,
    updatedAtMs: Date.now() - 1000,
  });
  const afterDraft = await store.getSession('sess_test_1');
  assert.equal(afterDraft?.drafts['sess_q1']?.answer, 'Jawaban revisi terbaru');

  // Insiden proctoring terdeduplikasi berdasarkan incidentId; 3 insiden unik -> disqualified
  const r1 = await store.recordIncident('sess_test_1', {
    incidentId: 'inc_1',
    reason: 'Menoleh > 3 detik',
    occurredAtMs: Date.now(),
    durationMs: 3200,
  });
  const r1Dup = await store.recordIncident('sess_test_1', {
    incidentId: 'inc_1',
    reason: 'Menoleh > 3 detik',
    occurredAtMs: Date.now(),
    durationMs: 3200,
  });
  assert.equal(r1?.warningCount, 1);
  assert.equal(r1Dup?.warningCount, 1);

  await store.recordIncident('sess_test_1', {
    incidentId: 'inc_2',
    reason: 'Pindah layar',
    occurredAtMs: Date.now(),
    durationMs: 4000,
  });
  const r3 = await store.recordIncident('sess_test_1', {
    incidentId: 'inc_3',
    reason: 'Kamera tertutup',
    occurredAtMs: Date.now(),
    durationMs: 3500,
  });
  assert.equal(r3?.warningCount, 3);
  assert.equal(r3?.disqualified, true);
});
