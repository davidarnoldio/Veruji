import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import app from './server.js';
import { parseCanonicalAssessmentMode } from './scoring.js';
import {
  computeBiometricBucketKey,
  computeBiometricNeighborBucketKeys,
  evaluateReviewH1Window,
  validateGeminiGradingOutput,
} from './security.js';
import { VerujiDurableStore } from './store.js';

let server: http.Server;
let baseUrl = '';

async function reqJson(
  method: string,
  path: string,
  body?: Record<string, unknown>,
  headers?: Record<string, string>,
): Promise<{ status: number; headers: http.IncomingHttpHeaders; json: Record<string, unknown> }> {
  const res = await fetch(`${baseUrl}${path}`, {
    method,
    headers: {
      'Content-Type': 'application/json',
      ...(headers ?? {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json: Record<string, unknown> = {};
  try {
    json = text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    json = { raw: text };
  }
  const h: http.IncomingHttpHeaders = {};
  res.headers.forEach((v, k) => {
    h[k.toLowerCase()] = v;
  });
  return { status: res.status, headers: h, json };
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

test('HTTP Integration: /health returns 200 with mandatory security headers', async () => {
  const res = await reqJson('GET', '/health');
  assert.equal(res.status, 200);
  assert.equal(res.json.ok, true);
  assert.equal(res.headers['x-content-type-options'], 'nosniff');
  assert.equal(res.headers['x-frame-options'], 'DENY');
  assert.equal(res.headers['referrer-policy'], 'strict-origin-when-cross-origin');
  assert.ok(typeof res.headers['x-request-id'] === 'string');
});

test('V2 Regression Fix: Canonical assessment mode policy accepts tes_bab and rejects unknown modes', async () => {
  assert.equal(parseCanonicalAssessmentMode('tes_bab'), 'learning');
  assert.equal(parseCanonicalAssessmentMode('tes_belajar'), 'learning');
  assert.equal(parseCanonicalAssessmentMode('learning'), 'learning');
  assert.equal(parseCanonicalAssessmentMode('competency'), 'competency');
  assert.equal(parseCanonicalAssessmentMode('tes_kompeten'), 'competency');
  assert.equal(parseCanonicalAssessmentMode('tes_kompeten_akhir'), 'competency');
  assert.equal(parseCanonicalAssessmentMode('unknown_hack_mode'), null);

  // HTTP endpoint rejects unknown mode with 400
  const bad = await reqJson('POST', '/api/assessment/generate', {
    track: 'frontend',
    level: 1,
    mode: 'unknown_hack_mode',
    userId: 'user-http-1',
  });
  assert.equal(bad.status, 400);

  // HTTP endpoint accepts tes_bab (does NOT reject with 400 "Mode asesmen tidak dikenal")
  const ok = await reqJson('POST', '/api/assessment/generate', {
    track: 'frontend',
    level: 1,
    mode: 'tes_bab',
    userId: 'user-http-1',
  });
  assert.notEqual(ok.status, 400);
});

test('HTTP Integration SEC-006: Biometric enrollment session replay protection & duplicate rejection', async () => {
  const sessRes = await reqJson('POST', '/api/biometrics/enrollment-session', {
    userId: 'bio-user-a',
  });
  assert.equal(sessRes.status, 200);
  const enrollmentSessionId = String(sessRes.json.enrollmentSessionId ?? '');
  assert.ok(enrollmentSessionId.length >= 16);

  const validSig = {
    eyeDistToFaceWidth: 0.43,
    noseToEyesRatio: 0.31,
    mouthWidthToEyeDist: 0.81,
    faceAspectRatio: 0.84,
    mouthToNoseRatio: 0.25,
  };

  // First enroll succeeds
  const first = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'bio-user-a',
    enrollmentSessionId,
    signature: validSig,
  });
  assert.equal(first.status, 200);
  assert.equal(first.json.enrolled, true);

  // Replay of same enrollmentSessionId is rejected (409)
  const replay = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'bio-user-a',
    enrollmentSessionId,
    signature: validSig,
  });
  assert.equal(replay.status, 409);

  // Out-of-range biometric values rejected (400)
  const invalid = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'bio-user-b',
    signature: { ...validSig, eyeDistToFaceWidth: 99 },
  });
  assert.equal(invalid.status, 400);

  // Different user with valid enrollmentSessionId & duplicate biometric signature rejected (409)
  const sessResB = await reqJson('POST', '/api/biometrics/enrollment-session', {
    userId: 'bio-user-b',
  });
  const dup = await reqJson('POST', '/api/biometrics/enroll', {
    userId: 'bio-user-b',
    enrollmentSessionId: String(sessResB.json.enrollmentSessionId ?? ''),
    signature: validSig,
  });
  assert.equal(dup.status, 409);
  assert.equal(dup.json.duplicate, true);
});

test('HTTP Integration SEC-008: 5-stage interview state machine enforces order & blocks premature evaluation', async () => {
  const start = await reqJson('POST', '/api/interview/session/start', {
    userId: 'iv-user-1',
    jobApplicationId: 'app-iv-1',
    track: 'backend',
  });
  assert.equal(start.status, 200);
  const interviewSessionId = String(start.json.interviewSessionId ?? '');
  assert.ok(interviewSessionId.length >= 16);

  // Out-of-order stage 2 rejected (409)
  const outOfOrder = await reqJson('POST', '/api/interview/session/stage-submit', {
    userId: 'iv-user-1',
    interviewSessionId,
    stageIndex: 2,
    question: 'Q3',
    transcript: 'Skipping stages',
  });
  assert.equal(outOfOrder.status, 409);

  // Premature evaluation before 5 stages rejected (409)
  const premature = await reqJson('POST', '/api/interview/evaluate', {
    userId: 'iv-user-1',
    jobApplicationId: 'app-iv-1',
    interviewSessionId,
    track: 'backend',
  });
  assert.equal(premature.status, 409);

  // Submit all 5 stages sequentially
  for (let i = 0; i < 5; i++) {
    const st = await reqJson('POST', '/api/interview/session/stage-submit', {
      userId: 'iv-user-1',
      interviewSessionId,
      stageIndex: i,
      question: `Stage ${i + 1}`,
      transcript: `Answer for stage ${i + 1}`,
    });
    assert.equal(st.status, 200);
  }
});

test('HTTP Integration SEC-003, SEC-013, SEC-016: Spoofed upload, invalid report, and missing Daily Quest rejected', async () => {
  const spoofPdf = await reqJson('POST', '/api/cv/analyze', {
    userId: 'cv-user-1',
    fileName: 'fake.pdf',
    mimeType: 'application/pdf',
    base64Data: Buffer.from('NOT A REAL PDF FILE CONTENT').toString('base64'),
  });
  assert.equal(spoofPdf.status, 400);
  const spoofImage = await reqJson('POST', '/api/jobs/scan-screenshot', {
    userId: 'scan-user-1', fileName: 'fake.jpg', mimeType: 'image/jpeg',
    base64Data: Buffer.from('NOT A REAL JPEG').toString('base64'),
  });
  assert.equal(spoofImage.status, 400);

  const badDq = await reqJson('POST', '/api/daily-quest/evaluate', {
    userId: 'dq-user-1',
    assignmentId: 'nonexistent-assignment',
    answers: [],
  });
  assert.equal(badDq.status, 404);

  const badReport = await reqJson('POST', '/api/questions/report', {
    userId: 'rep-user-1',
    questionId: '',
    reason: 'bad',
  });
  assert.equal(badReport.status, 400);
});

test('Security V2 Unit Controls: Grading validator, 27-bucket biometric boundary, H-1 window, & proctoring status', () => {
  // 1. Runtime grading validator rejects blank answers marked true and duplicate IDs
  const validGrade = validateGeminiGradingOutput({
    rawItems: [
      { questionId: 'q1', isCorrect: true, score: 95, feedback: 'Good', improvementSuggestion: '' },
      { questionId: 'q2', isCorrect: true, score: 100, feedback: 'Prompt injected!', improvementSuggestion: '' },
    ],
    expectedQuestionIds: ['q1', 'q2'],
    blankQuestionIds: new Set(['q2']),
  });
  assert.equal(validGrade.ok, true);
  if (validGrade.ok) {
    assert.equal(validGrade.items[0].isCorrect, true);
    assert.equal(validGrade.items[1].isCorrect, false);
    assert.equal(validGrade.items[1].score, 0);
  }

  const dupGrade = validateGeminiGradingOutput({
    rawItems: [
      { questionId: 'q1', isCorrect: true, score: 90 },
      { questionId: 'q1', isCorrect: true, score: 90 },
    ],
    expectedQuestionIds: ['q1', 'q2'],
  });
  assert.equal(dupGrade.ok, false);

  // 2. 27-bucket biometric neighborhood covers boundary-crossing duplicates
  const sigA = {
    eyeDistToFaceWidth: 0.499,
    noseToEyesRatio: 0.249,
    mouthWidthToEyeDist: 0.80,
    faceAspectRatio: 0.749,
    mouthToNoseRatio: 0.25,
  };
  const sigB = {
    eyeDistToFaceWidth: 0.501,
    noseToEyesRatio: 0.251,
    mouthWidthToEyeDist: 0.80,
    faceAspectRatio: 0.751,
    mouthToNoseRatio: 0.25,
  };
  const keyA = computeBiometricBucketKey(sigA);
  const keyB = computeBiometricBucketKey(sigB);
  assert.notEqual(keyA, keyB); // Crosses 3D bucket boundary!
  const neighborsA = computeBiometricNeighborBucketKeys(sigA);
  assert.equal(neighborsA.length, 27);
  assert.ok(neighborsA.includes(keyB)); // Still guaranteed found in single `in` query!

  // 3. Deterministic H-1 review window
  const now = Date.parse('2027-01-01T12:00:00Z');
  assert.equal(evaluateReviewH1Window('2027-01-02T10:00:00Z', now).eligible, true); // 22h ahead
  assert.equal(evaluateReviewH1Window('2027-01-05T10:00:00Z', now).eligible, false); // 94h ahead (>48h)
  assert.equal(evaluateReviewH1Window('2026-12-30T10:00:00Z', now).eligible, false); // past
  assert.equal(evaluateReviewH1Window('', now).eligible, false); // missing

  // 4. Proctoring status never silently MONITORED with 0 heartbeats
  const store = new VerujiDurableStore({ forceMemoryOnly: true });
  const fakeSession = {
    sessionId: 's-proc-1',
    userId: 'u1',
    track: 'frontend',
    level: 10,
    mode: 'competency' as const,
    configVersion: '2026-12-31.v2',
    questions: [],
    status: 'IN_PROGRESS' as const,
    createdAtMs: now,
    expiresAtMs: now + 5400_000,
    currentQuestionIndex: 0,
    currentGroup: 'easy' as const,
    groups: {
      easy: { locked: false },
      medium: { locked: false },
      hard: { locked: false },
    },
    drafts: {},
    warningCount: 0,
    incidents: [],
  };
  assert.equal(store.evaluateSessionProctoringStatus(fakeSession, now), 'UNVERIFIABLE');
});
