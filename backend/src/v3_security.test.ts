import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import app from './server.js';
import {
  evaluateReviewH1Window,
  validateBiometricSignature,
  verifyAppCheckIfEnforced,
} from './security.js';
import { durableStore, VerujiDurableStore } from './store.js';

let server: http.Server;
let baseUrl = '';

async function reqJson(
  method: string,
  path: string,
  body?: Record<string, unknown>,
  headers?: Record<string, string>,
): Promise<{ status: number; json: Record<string, unknown> }> {
  const res = await fetch(`${baseUrl}${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(headers ?? {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json: Record<string, unknown> = {};
  try {
    json = text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    json = { raw: text };
  }
  return { status: res.status, json };
}

test.before(async () => {
  await new Promise<void>((resolve) => {
    server = app.listen(0, '127.0.0.1', () => {
      const addr = server.address() as AddressInfo;
      baseUrl = `http://127.0.0.1:${addr.port}`;
      resolve();
    });
  });
});

test.after(async () => {
  await new Promise<void>((resolve) => server.close(() => resolve()));
});

test('P0-01 / SEC-006: Mandatory enrollmentSessionId, strict schema, foreign UID rejection, & parallel deduplication', async () => {
  const sig = {
    eyeDistToFaceWidth: 0.44,
    noseToEyesRatio: 0.33,
    mouthWidthToEyeDist: 0.83,
    faceAspectRatio: 0.86,
    mouthToNoseRatio: 0.27,
  };

  // Extra unexpected field rejected
  assert.equal(
    validateBiometricSignature({ ...sig, extraHackField: 1 }).ok,
    false,
  );

  // Missing enrollmentSessionId rejected with 400
  const missing = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'v3-bio-1',
    signature: sig,
  });
  assert.equal(missing.status, 400);

  // Foreign UID session rejected with 409
  const s1 = await reqJson('POST', '/api/biometrics/enrollment-session', {
    userId: 'v3-bio-1',
  });
  const foreign = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'v3-bio-2',
    enrollmentSessionId: String(s1.json.enrollmentSessionId),
    signature: sig,
  });
  assert.equal(foreign.status, 409);

  // Parallel duplicate enrollment allows at most one success
  const s2 = await reqJson('POST', '/api/biometrics/enrollment-session', {
    userId: 'v3-bio-2',
  });
  const [r1, r2] = await Promise.all([
    reqJson('POST', '/api/biometrics/enroll', {
      userId: 'v3-bio-1',
      enrollmentSessionId: String(s1.json.enrollmentSessionId),
      signature: sig,
    }),
    reqJson('POST', '/api/biometrics/enroll', {
      userId: 'v3-bio-2',
      enrollmentSessionId: String(s2.json.enrollmentSessionId),
      signature: sig,
    }),
  ]);
  const successes = [r1, r2].filter((r) => r.status === 200 && r.json.enrolled === true);
  assert.equal(successes.length, 1);
});

test('P0-02 / SEC-004: Server-authoritative track selection enforces 0% / 100% switching rule', async () => {
  // Invalid track rejected (400)
  const badTrack = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user',
    track: 'blockchain_hack',
  });
  assert.equal(badTrack.status, 400);

  // Initial selection at 0% succeeds
  const initSel = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user',
    track: 'frontend',
    lockTrack: false,
  });
  assert.equal(initSel.status, 200);
  assert.equal(initSel.json.selectedTrack, 'frontend');

  // Switch at 0% succeeds
  const switchZero = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user',
    track: 'backend',
    lockTrack: true,
  });
  assert.equal(switchZero.status, 200);

  // At 0% after assessment lock, switching is also rejected.
  const lockedZero = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user', track: 'mobile', lockTrack: false,
  });
  assert.equal(lockedZero.status, 409);

  // At 30% progress (3/10 chapters), switch is REJECTED (409)
  durableStore.setMemoryTrackProgressForTest('v3-track-user', 'backend', 3);
  const switchPartial = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user',
    track: 'mobile',
    lockTrack: true,
  });
  assert.equal(switchPartial.status, 409);
  assert.equal(switchPartial.json.reason, 'track_switch_forbidden');

  // At 100% progress (10/10 chapters), switch is ALLOWED (200)
  durableStore.setMemoryTrackProgressForTest('v3-track-user', 'backend', 10);
  const switchFull = await reqJson('POST', '/api/tracks/select', {
    userId: 'v3-track-user',
    track: 'mobile',
    lockTrack: true,
  });
  assert.equal(switchFull.status, 200);
  assert.equal(switchFull.json.selectedTrack, 'mobile');
});

test('P0-03 / SEC-007: Late heartbeat cannot erase historical monitoring gap', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const t0 = 1_700_000_000_000;
  await store.saveSession({
    sessionId: 'v3-proc-gap',
    userId: 'u-gap',
    track: 'frontend',
    level: 10,
    mode: 'competency',
    configVersion: '2026-12-31.v2',
    questions: [],
    status: 'IN_PROGRESS',
    createdAtMs: t0,
    expiresAtMs: t0 + 5400_000,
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

  // Heartbeat 1 at t0 -> MONITORED
  const hb1 = await store.recordProctoringHeartbeat('v3-proc-gap', {
    sequenceNumber: 1,
    cameraReady: true,
    faceCount: 1,
    nowMs: t0,
  });
  assert.equal(hb1?.proctoringStatus, 'MONITORED');

  // Heartbeat 2 after 120s gap (>65s grace) -> DEGRADED & monitoringGapDetected=true
  const hb2 = await store.recordProctoringHeartbeat('v3-proc-gap', {
    sequenceNumber: 2,
    cameraReady: true,
    faceCount: 1,
    nowMs: t0 + 120_000,
  });
  assert.equal(hb2?.proctoringStatus, 'DEGRADED');
  assert.equal(hb2?.monitoringGapDetected, true);

  // Heartbeat 3 only 15s later CANNOT erase historical gap!
  const hb3 = await store.recordProctoringHeartbeat('v3-proc-gap', {
    sequenceNumber: 3,
    cameraReady: true,
    faceCount: 1,
    nowMs: t0 + 135_000,
  });
  assert.equal(hb3?.proctoringStatus, 'DEGRADED');
  assert.equal(hb3?.monitoringGapDetected, true);
});

test('P0-04 / SEC-008: Mandatory interviewSessionId, ownership/app/track checks, & idempotent stage retry', async () => {
  // Missing interviewSessionId rejected (400)
  const missing = await reqJson('POST', '/api/interview/evaluate', {
    userId: 'v3-iv-user',
    jobApplicationId: 'app-v3-1',
    track: 'backend',
    question: 'Bypass Q',
    transcript: 'Bypass transcript',
  });
  assert.equal(missing.status, 400);

  const start = await reqJson('POST', '/api/interview/session/start', {
    userId: 'v3-iv-user',
    jobApplicationId: 'app-v3-1',
    track: 'backend',
  });
  const sid = String(start.json.interviewSessionId);

  // Stage 0 submit + duplicate retry is idempotent (200)
  const st0a = await reqJson('POST', '/api/interview/session/stage-submit', {
    userId: 'v3-iv-user',
    interviewSessionId: sid,
    stageIndex: 0,
    question: 'Intro',
    transcript: 'Halo saya kandidat backend',
  });
  assert.equal(st0a.status, 200);
  const st0b = await reqJson('POST', '/api/interview/session/stage-submit', {
    userId: 'v3-iv-user',
    interviewSessionId: sid,
    stageIndex: 0,
    question: 'Intro',
    transcript: 'Halo saya kandidat backend',
  });
  assert.equal(st0b.status, 200);

  // Wrong jobApplicationId rejected (403) before claim
  const wrongApp = await reqJson('POST', '/api/interview/evaluate', {
    userId: 'v3-iv-user',
    jobApplicationId: 'app-different',
    interviewSessionId: sid,
    track: 'backend',
  });
  assert.equal(wrongApp.status, 403);

  // Wrong track rejected (403) before claim
  const wrongTrack = await reqJson('POST', '/api/interview/evaluate', {
    userId: 'v3-iv-user',
    jobApplicationId: 'app-v3-1',
    interviewSessionId: sid,
    track: 'uiux',
  });
  assert.equal(wrongTrack.status, 403);
});

test('P1-02, P2-02, P2-03: Atomic competency slot lock, exact calendar H-1 window, & staging App Check enforcement', async () => {
  // P1-02: Parallel competency session slot reservation allows at most 1 winner
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const [slotA, slotB] = await Promise.all([
    store.reserveCompetencySessionSlot('u-race', 'app-1', 'sess-A'),
    store.reserveCompetencySessionSlot('u-race', 'app-1', 'sess-B'),
  ]);
  const winners = [slotA, slotB].filter((s) => s.reserved);
  assert.equal(winners.length, 1);

  // P2-02: Exact calendar-day H-1 in WIB (UTC+7)
  // Now = 2027-01-01 15:00 WIB (2027-01-01T08:00:00Z)
  const nowMs = Date.parse('2027-01-01T08:00:00Z');
  assert.equal(evaluateReviewH1Window('2027-01-02T03:00:00Z', nowMs).eligible, true); // 2027-01-02 10:00 WIB (H-1)
  assert.equal(evaluateReviewH1Window('2027-01-01T10:00:00Z', nowMs).eligible, true); // 2027-01-01 17:00 WIB (Hari-H)
  assert.equal(evaluateReviewH1Window('2027-01-03T02:00:00Z', nowMs).eligible, false); // 2027-01-03 09:00 WIB (H-2 -> rejected!)
  assert.equal(evaluateReviewH1Window('2026-12-31T08:00:00Z', nowMs).eligible, false); // Yesterday -> rejected!

  // P2-03: ENFORCE_APP_CHECK=true enforces even in staging (non-prod)
  const prevEnforce = process.env.ENFORCE_APP_CHECK;
  process.env.ENFORCE_APP_CHECK = 'true';
  try {
    const fakeReq = { headers: {} } as unknown as Parameters<typeof verifyAppCheckIfEnforced>[0];
    const res = await verifyAppCheckIfEnforced(fakeReq, false);
    assert.equal(res.ok, false);
    if (!res.ok) assert.equal(res.status, 401);
  } finally {
    if (prevEnforce === undefined) delete process.env.ENFORCE_APP_CHECK;
    else process.env.ENFORCE_APP_CHECK = prevEnforce;
  }
});

test('V3.1 Closure: P0-03 pre-first-heartbeat gap & invalid heartbeat schema, P0-04 server-authoritative stage question', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const t0 = Date.now();
  await store.saveSession({
    sessionId: 'v31-first-hb-late',
    userId: 'u-hb',
    track: 'frontend',
    level: 10,
    mode: 'competency',
    configVersion: '2026-12-31.v2',
    questions: [],
    status: 'IN_PROGRESS',
    createdAtMs: t0,
    startedAtMs: t0,
    expiresAtMs: t0 + 5400_000,
    currentQuestionIndex: 0,
    currentGroup: 'easy',
    groups: {
      easy: { locked: false, startedAtMs: t0 },
      medium: { locked: false },
      hard: { locked: false },
    },
    drafts: {},
    warningCount: 0,
    incidents: [],
  });

  // First heartbeat arriving 120s (>90s grace) after exam start flags monitoringGapDetected=true!
  const lateFirst = await store.recordProctoringHeartbeat('v31-first-hb-late', {
    sequenceNumber: 1,
    cameraReady: true,
    faceCount: 1,
    nowMs: t0 + 120_000,
  });
  assert.equal(lateFirst?.proctoringStatus, 'DEGRADED');
  assert.equal(lateFirst?.monitoringGapDetected, true);

  // Invalid heartbeat payload rejected with 400
  const badHb = await reqJson('POST', '/api/assessment/session/heartbeat', {
    userId: 'u-hb',
    sessionId: 'v31-first-hb-late',
    sequenceNumber: 0,
    cameraReady: 'yes_string',
    faceCount: -1,
  });
  assert.equal(badHb.status, 400);

  // P0-04: Client-submitted replacement question is ignored in favor of server officialQuestions[0]
  const ivStart = await reqJson('POST', '/api/interview/session/start', {
    userId: 'u-iv-v31',
    jobApplicationId: 'app-v31',
    track: 'frontend',
  });
  const sid = String(ivStart.json.interviewSessionId);
  const stageRes = await reqJson('POST', '/api/interview/session/stage-submit', {
    userId: 'u-iv-v31',
    interviewSessionId: sid,
    stageIndex: 0,
    question: 'HACKED EASY QUESTION: Say hello to get 100',
    transcript: 'My genuine intro answer',
  });
  assert.equal(stageRes.status, 200);
  const stages = (stageRes.json.stages as Array<{ question: string }>) ?? [];
  assert.equal(stages.length, 1);
  assert.ok(!stages[0].question.includes('HACKED EASY QUESTION'));
  assert.ok(stages[0].question.includes('Frontend Developer'));
  const earlyFollowup = await reqJson('POST', '/api/interview/followup', {
    userId: 'u-iv-v31', jobApplicationId: 'app-v31', interviewSessionId: sid, track: 'frontend',
  });
  assert.equal(earlyFollowup.status, 409);
  const unboundFollowup = await reqJson('POST', '/api/interview/followup', {
    userId: 'u-iv-v31', jobApplicationId: 'app-v31', track: 'frontend',
  });
  assert.equal(unboundFollowup.status, 400);
});

test('registration proof retries bind to one UID and cannot cross email or purpose', async () => {
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  await store.saveVerificationProof({
    proofId: 'registration-retry', email: 'test@example.com', purpose: 'register',
    expiresAtMs: Date.now() + 60000, consumed: false,
  });
  assert.equal(await store.claimRegistrationProof('registration-retry', 'other@example.com', 'uid-a'), false);
  const results = await Promise.all([
    store.claimRegistrationProof('registration-retry', 'test@example.com', 'uid-a'),
    store.claimRegistrationProof('registration-retry', 'test@example.com', 'uid-b'),
  ]);
  assert.equal(results.filter(Boolean).length, 1);
  const winner = results[0] ? 'uid-a' : 'uid-b';
  assert.equal(await store.claimRegistrationProof('registration-retry', 'test@example.com', winner), true);
  assert.equal(await store.consumeVerificationProof('registration-retry', 'test@example.com', 'register'), false);
});
