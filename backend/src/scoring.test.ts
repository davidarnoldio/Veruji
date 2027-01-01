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
import {
  stripUndefinedForFirestore,
  VerujiDurableStore,
  type PersistedAssessmentSession,
} from './store.js';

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

  // Start easy group before saving drafts (SEC-005: group must be started first)
  await store.startGroup('sess_test_1', 'easy');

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

test('Firestore serialization: stripUndefinedForFirestore removes all nested undefined fields', () => {
  const raw = {
    sessionId: 's1',
    jobApplicationId: undefined,
    startedAtMs: undefined,
    questions: [
      {
        id: 'q1',
        prompt: 'Esai tanpa codeBefore dan codeAfter',
        codeBefore: undefined,
        codeAfter: undefined,
      },
    ],
    nullableField: null,
  };

  const clean = stripUndefinedForFirestore(raw) as Record<string, unknown>;
  assert.equal('jobApplicationId' in clean, false);
  assert.equal('startedAtMs' in clean, false);
  assert.equal(clean.nullableField, null);
  const q0 = (clean.questions as Array<Record<string, unknown>>)[0];
  assert.equal('codeBefore' in q0, false);
  assert.equal('codeAfter' in q0, false);
});

test('E2E Skenario 1, 2, 4: Server-authoritative group-start (idempotent), concurrent drafts, group lock, & 91.875 scoring', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const t0 = Date.UTC(2027, 0, 1, 10, 0, 0);
  const session: PersistedAssessmentSession = {
    sessionId: 'e2e_sess_1',
    userId: 'uid_e2e',
    track: 'backend',
    level: 6,
    mode: 'competency',
    configVersion: COMPETENCY_CONFIG.version,
    jobApplicationId: 'app_e2e',
    questions: makeValid8Questions(),
    status: 'READY',
    createdAtMs: t0,
    expiresAtMs: t0 + 3 * 3600_000,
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

  // 1. Start Easy group idempotently: repeated startGroup MUST NOT move deadline!
  const easyStart1 = await store.startGroup('e2e_sess_1', 'easy', t0);
  const easyStart2 = await store.startGroup('e2e_sess_1', 'easy', t0 + 60_000);
  assert.equal(easyStart1.ok, true);
  assert.equal(easyStart2.ok, true);
  if (easyStart1.ok && easyStart2.ok) {
    assert.equal(easyStart1.group.deadlineAtMs, t0 + 600_000);
    assert.equal(easyStart2.group.deadlineAtMs, easyStart1.group.deadlineAtMs);
  }

  // 2. Concurrent drafts on Q1 & Q2 -> zero lost updates!
  await Promise.all([
    store.saveDraft(
      'e2e_sess_1',
      {
        questionId: 'sess_q1',
        answer: 'Jawaban Q1',
        revision: 1,
        updatedAtMs: t0 + 10_000,
      },
      0,
      t0 + 10_000,
    ),
    store.saveDraft(
      'e2e_sess_1',
      {
        questionId: 'sess_q2',
        answer: 'Jawaban Q2',
        revision: 1,
        updatedAtMs: t0 + 10_000,
      },
      1,
      t0 + 10_000,
    ),
  ]);

  // 3. Submit Easy at 7 minutes (420,000 ms < 510,000 ms -> bonus eligible)
  const easySub = await store.submitGroup('e2e_sess_1', 'easy', [], t0 + 7 * 60_000);
  assert.equal(easySub?.officialElapsedMs, 7 * 60_000);
  assert.equal(easySub?.locked, true);

  // Locked group rejects further drafts!
  const lockedWrite = await store.saveDraft('e2e_sess_1', {
    questionId: 'sess_q1',
    answer: 'Coba ubah setelah dikunci',
    revision: 99,
    updatedAtMs: t0 + 8 * 60_000,
  });
  assert.equal(lockedWrite.saved, false);
  assert.equal(lockedWrite.reason, 'group_locked');

  // 4. Medium (24m) & Hard (40m) using official server timestamps
  const tMedStart = t0 + 8 * 60_000;
  await store.startGroup('e2e_sess_1', 'medium', tMedStart);
  const medSub = await store.submitGroup('e2e_sess_1', 'medium', [], tMedStart + 24 * 60_000);

  const tHardStart = tMedStart + 25 * 60_000;
  await store.startGroup('e2e_sess_1', 'hard', tHardStart);
  const hardSub = await store.submitGroup('e2e_sess_1', 'hard', [], tHardStart + 40 * 60_000);

  // 5. Compute official score using ONLY server officialElapsedMs
  const breakdown = computeCompetencyScore({
    easyCorrectCount: 1,
    easyElapsedMs: easySub!.officialElapsedMs!,
    mediumCorrectCount: 3,
    mediumElapsedMs: medSub!.officialElapsedMs!,
    hardCorrectCount: 2,
    hardElapsedMs: hardSub!.officialElapsedMs!,
  });
  assert.equal(breakdown.actualFinalScore, 91.875);
  assert.equal(breakdown.formattedFinalScore, '91.88');
  assert.equal(breakdown.passed, true);
});

test('Autosave revision conflict & idempotent retry + atomic grading claim', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const now = Date.now();
  await store.saveSession({
    sessionId: 'sess_conflict',
    userId: 'u1',
    track: 'frontend',
    level: 6,
    mode: 'competency',
    configVersion: COMPETENCY_CONFIG.version,
    questions: makeValid8Questions(),
    status: 'IN_PROGRESS',
    createdAtMs: now,
    expiresAtMs: now + 3600_000,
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
  });

  // Start easy group before drafts (SEC-005)
  await store.startGroup('sess_conflict', 'easy', now);

  // Save rev 2
  const first = await store.saveDraft(
    'sess_conflict',
    { questionId: 'sess_q1', answer: 'Jawaban A', revision: 2, updatedAtMs: now },
    1,
  );
  assert.equal(first.saved, true);

  // Idempotent retry: same rev 2, same text -> saved: true, reason: idempotent_retry
  const idem = await store.saveDraft('sess_conflict', {
    questionId: 'sess_q1',
    answer: 'Jawaban A',
    revision: 2,
    updatedAtMs: now + 10,
  });
  assert.equal(idem.saved, true);
  assert.equal(idem.reason, 'idempotent_retry');

  // Revision conflict: same rev 2, DIFFERENT text -> conflict: true, does NOT overwrite!
  const conflict = await store.saveDraft('sess_conflict', {
    questionId: 'sess_q1',
    answer: 'Jawaban B Berbeda',
    revision: 2,
    updatedAtMs: now + 20,
  });
  assert.equal(conflict.saved, false);
  assert.equal(conflict.conflict, true);
  assert.equal(conflict.reason, 'revision_conflict');
  const loaded = await store.getSession('sess_conflict');
  assert.equal(loaded?.drafts['sess_q1']?.answer, 'Jawaban A');
  assert.equal(loaded?.currentQuestionIndex, 1);

  // Atomic grading claim: 1st claim succeeds, 2nd concurrent claim sees already_processing!
  const c1 = await store.claimGrading('sess_conflict', now);
  const c2 = await store.claimGrading('sess_conflict', now + 500);
  assert.equal(c1.outcome, 'claimed');
  assert.equal(c2.outcome, 'already_processing');
  assert.ok(c1.claimId);

  // Lease expired (> 90s) -> new claim succeeds, and stale claimId CANNOT overwrite newer claim!
  const c3 = await store.claimGrading('sess_conflict', now + 95_000);
  assert.equal(c3.outcome, 'claimed');
  assert.notEqual(c3.claimId, c1.claimId);

  const staleCommit = await store.completeGrading(
    'sess_conflict',
    c1.claimId!,
    'GRADED',
    { score: 50 },
  );
  assert.equal(staleCommit.committed, false);
  assert.equal(staleCommit.reason, 'stale_claim_rejected');

  const validCommit = await store.completeGrading(
    'sess_conflict',
    c3.claimId!,
    'GRADED',
    { score: 92 },
  );
  assert.equal(validCommit.committed, true);
  assert.equal(validCommit.persisted, false); // jujur: memory store -> persisted: false
});

test('Scoring boundary: 509999/510000/510001, 1529999/1530000/1530001, 2549999/2550000/2550001, 89.999 vs 90.000', () => {
  // Easy boundary
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 1,
      easyElapsedMs: 509_999,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).easy.bonusEligible,
    true,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 1,
      easyElapsedMs: 510_000,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).easy.bonusEligible,
    false,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 1,
      easyElapsedMs: 510_001,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).easy.bonusEligible,
    false,
  );

  // Medium boundary
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 1,
      mediumElapsedMs: 1_529_999,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).medium.bonusEligible,
    true,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 1,
      mediumElapsedMs: 1_530_000,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).medium.bonusEligible,
    false,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 1,
      mediumElapsedMs: 1_530_001,
      hardCorrectCount: 0,
      hardElapsedMs: 3_000_000,
    }).medium.bonusEligible,
    false,
  );

  // Hard boundary
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 1,
      hardElapsedMs: 2_549_999,
    }).hard.bonusEligible,
    true,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 1,
      hardElapsedMs: 2_550_000,
    }).hard.bonusEligible,
    false,
  );
  assert.equal(
    computeCompetencyScore({
      easyCorrectCount: 0,
      easyElapsedMs: 600_000,
      mediumCorrectCount: 0,
      mediumElapsedMs: 1_800_000,
      hardCorrectCount: 1,
      hardElapsedMs: 2_550_001,
    }).hard.bonusEligible,
    false,
  );
});

test('Immutable lockedSnapshot, expired group auto-finalization, cross-user session isolation, & atomic Daily Quest claim', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const t0 = Date.UTC(2027, 0, 1, 12, 0, 0);

  await store.saveSession({
    sessionId: 'sess_uA',
    userId: 'uid_A',
    track: 'backend',
    level: 6,
    mode: 'competency',
    configVersion: COMPETENCY_CONFIG.version,
    jobApplicationId: 'app_A',
    questions: makeValid8Questions(),
    status: 'READY',
    createdAtMs: t0,
    expiresAtMs: t0 + 3 * 3600_000,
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
  });

  // Cross-user isolation: uid_B tidak boleh menemukan sesi milik uid_A!
  const activeA = await store.findActiveSessionsForUser('uid_A');
  const activeB = await store.findActiveSessionsForUser('uid_B');
  assert.equal(activeA.length, 1);
  assert.equal(activeB.length, 0);

  // Start easy, save draft Q1, biarkan Q2 kosong, lalu lewat deadline -> auto-finalize!
  await store.startGroup('sess_uA', 'easy', t0);
  await store.saveDraft(
    'sess_uA',
    {
      questionId: 'sess_q1',
      answer: 'Jawaban resmi Q1',
      revision: 1,
      updatedAtMs: t0 + 10_000,
    },
    0,
    t0 + 10_000,
  );

  const finalized = await store.finalizeExpiredGroups('sess_uA', t0 + 700_000);
  assert.ok(finalized);
  assert.equal(finalized.groups.easy.locked, true);
  assert.equal(finalized.groups.easy.timedOut, true);
  assert.equal(finalized.groups.easy.officialElapsedMs, 600_000); // maxMs -> 0 bonus!
  assert.equal(finalized.groups.easy.lockedSnapshot?.['sess_q1']?.answer, 'Jawaban resmi Q1');
  assert.equal(finalized.groups.easy.lockedSnapshot?.['sess_q2']?.answer, '');

  // Atomic Daily Quest claim: 2 request paralel -> 1 claimed, 2nd generating, setelah save -> existing!
  const dqId = 'uid_A_app_A_2027-01-02';
  const dq1 = await store.claimOrGetDailyQuestAssignment(
    dqId,
    {
      id: dqId,
      userId: 'uid_A',
      jobApplicationId: 'app_A',
      track: 'backend',
      utcDateKey: '2027-01-02',
      missedUtcDays: 0,
      createdAtUtc: new Date(t0).toISOString(),
    },
    t0,
  );
  const dq2 = await store.claimOrGetDailyQuestAssignment(
    dqId,
    {
      id: dqId,
      userId: 'uid_A',
      jobApplicationId: 'app_A',
      track: 'backend',
      utcDateKey: '2027-01-02',
      missedUtcDays: 0,
      createdAtUtc: new Date(t0).toISOString(),
    },
    t0 + 100,
  );
  assert.equal(dq1.outcome, 'claimed');
  assert.equal(dq2.outcome, 'generating');

  await store.saveDailyQuestAssignment({
    ...dq1.assignment!,
    questions: [
      { id: `${dqId}_q1`, topic: 'SQL Indexing', difficulty: 'medium', prompt: 'P1', hint: 'H1' },
    ],
  });
  const dq3 = await store.claimOrGetDailyQuestAssignment(dqId, dq1.assignment!, t0 + 200);
  assert.equal(dq3.outcome, 'existing');
  assert.equal(dq3.assignment?.questions.length, 1);
});

test('Durable OTP single-use verification, lockout, rate limit, & user seen question history', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const now = Date.now();
  const hashFn = (code: string, salt: string) => `${salt}:${code}`;

  // Rate limit cooldown
  const rl1 = await store.checkAndIncrementOtpRateLimit('google_email:a@b.com', now, 60_000, 3);
  const rl2 = await store.checkAndIncrementOtpRateLimit('google_email:a@b.com', now + 5_000, 60_000, 3);
  assert.equal(rl1.allowed, true);
  assert.equal(rl2.allowed, false);

  await store.saveOtpChallenge({
    challengeId: 'ch_1',
    channel: 'google_email',
    purpose: 'register',
    target: 'a@b.com',
    codeHash: hashFn('123456', 's1'),
    salt: 's1',
    expiresAt: now + 300_000,
    remainingAttempts: 5,
    consumed: false,
    createdAtMs: now,
  });

  // Wrong code decrements attempts
  const bad = await store.verifyAndConsumeOtpChallenge('ch_1', '000000', hashFn);
  assert.equal(bad.status, 'invalid');
  assert.equal(bad.remainingAttempts, 4);

  // Correct code verifies & consumes (replay MUST be rejected as already_used!)
  const ok = await store.verifyAndConsumeOtpChallenge('ch_1', '123456', hashFn);
  assert.equal(ok.status, 'verified');
  const replay = await store.verifyAndConsumeOtpChallenge('ch_1', '123456', hashFn);
  assert.equal(replay.status, 'already_used');

  // Durable seen question history
  await store.appendUserSeenPrompts('uid_1:frontend:competency:app_1', ['Soal A', 'Soal B']);
  const seen = await store.getUserSeenPrompts('uid_1:frontend:competency:app_1');
  assert.deepEqual(seen, ['Soal A', 'Soal B']);
});

test('Deadline validation: saveDraft & submitGroup reject post-deadline answers and keep only valid pre-deadline drafts', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const t0 = Date.UTC(2027, 0, 1, 14, 0, 0);
  await store.saveSession({
    sessionId: 'sess_deadline',
    userId: 'uid_dl',
    track: 'backend',
    level: 6,
    mode: 'competency',
    configVersion: COMPETENCY_CONFIG.version,
    jobApplicationId: 'app_dl',
    questions: makeValid8Questions(),
    status: 'READY',
    createdAtMs: t0,
    expiresAtMs: t0 + 3 * 3600_000,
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
  });

  // Start easy group -> deadline = t0 + 600_000 ms
  await store.startGroup('sess_deadline', 'easy', t0);

  // Draft Q1 diterima SEBELUM deadline -> sah!
  const beforeDl = await store.saveDraft(
    'sess_deadline',
    { questionId: 'sess_q1', answer: 'Draft sah sebelum deadline', revision: 1, updatedAtMs: t0 + 100_000 },
    0,
    t0 + 100_000,
  );
  assert.equal(beforeDl.saved, true);

  // Draft Q2 diterima SETELAH deadline (t0 + 600_001 ms) -> WAJIB ditolak!
  const afterDl = await store.saveDraft(
    'sess_deadline',
    { questionId: 'sess_q2', answer: 'Draft telat setelah deadline', revision: 1, updatedAtMs: t0 + 600_001 },
    1,
    t0 + 600_001,
  );
  assert.equal(afterDl.saved, false);
  assert.equal(afterDl.reason, 'deadline_passed');

  // submitGroup setelah deadline dengan payload jawaban telat -> WAJIB abaikan payload telat!
  // Q1 pakai draft sah sebelum deadline, Q2 tetap kosong ""!
  const lockedEasy = await store.submitGroup(
    'sess_deadline',
    'easy',
    [
      { questionId: 'sess_q1', answer: 'Coba ubah Q1 setelah deadline', revision: 99 },
      { questionId: 'sess_q2', answer: 'Coba sisipkan Q2 setelah deadline', revision: 99 },
    ],
    t0 + 605_000,
  );
  assert.ok(lockedEasy);
  assert.equal(lockedEasy.locked, true);
  assert.equal(lockedEasy.timedOut, true);
  assert.equal(lockedEasy.officialElapsedMs, 600_000);
  assert.equal(lockedEasy.lockedSnapshot?.['sess_q1']?.answer, 'Draft sah sebelum deadline');
  assert.equal(lockedEasy.lockedSnapshot?.['sess_q2']?.answer, '');
});
