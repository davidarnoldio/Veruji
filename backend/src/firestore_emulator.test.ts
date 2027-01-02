import test from 'node:test';
import assert from 'node:assert/strict';
import { getFirestore } from 'firebase-admin/firestore';
import { VerujiDurableStore } from './store.js';
import { computeBiometricBucketKey } from './security.js';

const EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST?.trim() || '';
const PROJECT_ID = process.env.GCLOUD_PROJECT || 'veruji-gdgoc-app';

function makeEmulatorJwt(uid: string, email: string, emailVerified = true): string {
  const header = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const payload = Buffer.from(
    JSON.stringify({
      iss: `https://securetoken.google.com/${PROJECT_ID}`,
      aud: PROJECT_ID,
      sub: uid,
      user_id: uid,
      email,
      email_verified: emailVerified,
      iat: now,
      auth_time: now,
      exp: now + 3600,
    }),
  ).toString('base64url');
  return `${header}.${payload}.`;
}

async function restFirestore(
  method: 'GET' | 'PATCH' | 'POST' | 'DELETE',
  docPath: string,
  options?: { jwt?: string; body?: Record<string, unknown> },
): Promise<number> {
  const url = `http://${EMULATOR_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents/${docPath}`;
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  if (options?.jwt) {
    headers['Authorization'] = `Bearer ${options.jwt}`;
  }
  const res = await fetch(url, {
    method,
    headers,
    body: options?.body ? JSON.stringify(options.body) : undefined,
  });
  return res.status;
}

test('Firestore Emulator Release Gate: Security Rules (positive & negative authorization)', { skip: !EMULATOR_HOST }, async () => {
  const aliceJwt = makeEmulatorJwt('alice_uid', 'alice@example.com', true);
  const bobJwt = makeEmulatorJwt('bob_uid', 'bob@example.com', true);

  // 1. Unauthenticated read to users/alice_uid -> DENIED (403)
  assert.equal(await restFirestore('GET', 'users/alice_uid'), 403);

  // 2. Owner creates valid initial profile (selectedTrack=null, isTrackLocked=false) -> ALLOWED (200)
  const createStatus = await restFirestore('PATCH', 'users/alice_uid', {
    jwt: aliceJwt,
    body: {
      fields: {
        userName: { stringValue: 'Alice' },
        userEmail: { stringValue: 'alice@example.com' },
        selectedTrack: { nullValue: null },
        isTrackLocked: { booleanValue: false },
      },
    },
  });
  assert.equal(createStatus, 200);

  const unverifiedJwt = makeEmulatorJwt('alice_uid', 'alice@example.com', false);
  assert.equal(await restFirestore('GET', 'users/alice_uid', { jwt: unverifiedJwt }), 200);
  assert.equal(await restFirestore('GET', 'users/alice_uid/attempts/att_1', { jwt: unverifiedJwt }), 403);
  assert.equal(await restFirestore('PATCH', 'users/alice_uid?updateMask.fieldPaths=userName', {
    jwt: unverifiedJwt, body: { fields: { userName: { stringValue: 'Changed' } } },
  }), 403);
  // 3. Non-owner (Bob) reading Alice's profile -> DENIED (403)
  assert.equal(await restFirestore('GET', 'users/alice_uid', { jwt: bobJwt }), 403);

  // 4. Owner modifying server-protected `selectedTrack` directly -> DENIED (403)
  const mutateTrack = await restFirestore(
    'PATCH',
    'users/alice_uid?updateMask.fieldPaths=selectedTrack',
    {
      jwt: aliceJwt,
      body: { fields: { selectedTrack: { stringValue: 'backend' } } },
    },
  );
  assert.equal(mutateTrack, 403);

  // 5. Owner deleting own protected profile directly -> DENIED (403) (V3.1 P0-02 closure)
  assert.equal(await restFirestore('DELETE', 'users/alice_uid', { jwt: aliceJwt }), 403);

  // 6. Owner creating official attempt directly -> DENIED (403)
  const writeAttempt = await restFirestore('PATCH', 'users/alice_uid/attempts/att_1', {
    jwt: aliceJwt,
    body: { fields: { score: { integerValue: '100' } } },
  });
  assert.equal(writeAttempt, 403);

  // 7. Owner creating official interview directly -> DENIED (403)
  const writeInterview = await restFirestore('PATCH', 'users/alice_uid/interviews/app_1', {
    jwt: aliceJwt,
    body: { fields: { contentScore: { integerValue: '100' } } },
  });
  assert.equal(writeInterview, 403);

  // 8. Owner writing face_registry directly -> DENIED (403)
  assert.equal(
    await restFirestore('PATCH', 'face_registry/alice_uid', {
      jwt: aliceJwt,
      body: { fields: { uid: { stringValue: 'alice_uid' } } },
    }),
    403,
  );

  // 9. Owner writing email_registry directly -> DENIED (403)
  assert.equal(
    await restFirestore('PATCH', 'email_registry/YWxpY2VAZXhhbXBsZS5jb20', {
      jwt: aliceJwt,
      body: {
        fields: {
          uid: { stringValue: 'alice_uid' },
          exists: { booleanValue: true },
        },
      },
    }),
    403,
  );

  // 10. Server-only collections (`assessmentSessions`, `face_bucket_locks`, `activeCompetencyLocks`) -> DENIED (403)
  assert.equal(await restFirestore('GET', 'assessmentSessions/s1', { jwt: aliceJwt }), 403);
  assert.equal(await restFirestore('GET', 'face_bucket_locks/1:1:3', { jwt: aliceJwt }), 403);
  assert.equal(await restFirestore('GET', 'activeCompetencyLocks/lock1', { jwt: aliceJwt }), 403);
});

test('Firestore Emulator Release Gate: P0-01 V2 Legacy Biometric Detection & Real Firestore Concurrency', { skip: !EMULATOR_HOST }, async () => {
  const store = new VerujiDurableStore();
  await store.ensureReady();
  assert.equal(store.isFirestoreBacked, true);
  const db = getFirestore();

  const v2Sig = {
    eyeDistToFaceWidth: 0.41,
    noseToEyesRatio: 0.31,
    mouthWidthToEyeDist: 0.80,
    faceAspectRatio: 0.83,
    mouthToNoseRatio: 0.25,
  };
  const v2Bucket = computeBiometricBucketKey(v2Sig);

  // Seed a V2 record WITH bucketKey but WITHOUT any face_bucket_locks entry!
  await db.collection('face_registry').doc('v2_legacy_owner').set({
    uid: 'v2_legacy_owner',
    bucketKey: v2Bucket,
    signature: v2Sig,
    updatedAt: new Date().toISOString(),
  });

  // New user attempting to register the same face MUST be rejected as duplicate!
  const sDup = await store.createBiometricEnrollmentSession('new_dup_user');
  const dupRes = await store.enrollFaceBiometric('new_dup_user', v2Sig, {
    enrollmentSessionId: sDup.enrollmentSessionId,
  });
  assert.equal(dupRes.duplicate, true);
  assert.equal(dupRes.enrolled, false);

  // Real Firestore concurrent duplicate enrollment: at most ONE succeeds!
  const freshSig = {
    eyeDistToFaceWidth: 0.62,
    noseToEyesRatio: 0.48,
    mouthWidthToEyeDist: 1.05,
    faceAspectRatio: 1.12,
    mouthToNoseRatio: 0.40,
  };
  const [sa, sb] = await Promise.all([
    store.createBiometricEnrollmentSession('conc_user_a'),
    store.createBiometricEnrollmentSession('conc_user_b'),
  ]);
  const [ra, rb] = await Promise.all([
    store.enrollFaceBiometric('conc_user_a', freshSig, {
      enrollmentSessionId: sa.enrollmentSessionId,
    }),
    store.enrollFaceBiometric('conc_user_b', freshSig, {
      enrollmentSessionId: sb.enrollmentSessionId,
    }),
  ]);
  const winners = [ra, rb].filter((r) => r.enrolled);
  assert.equal(winners.length, 1);
});

test('Firestore Emulator Release Gate: P0-02 Legacy Track Migration & P1-02 Atomic Competency Slot Lock', { skip: !EMULATOR_HOST }, async () => {
  const store = new VerujiDurableStore();
  await store.ensureReady();
  const db = getFirestore();

  // Seed legacy user with 20% frontend progress in legacy `bestScores` (no `trackProgress`)
  await db.collection('users').doc('legacy_track_user').set({
    selectedTrack: 'frontend',
    isTrackLocked: true,
    bestScores: { '1': 90, '2': 92 },
    unlockedLevel: 3,
  });

  // Switching at 20% MUST be rejected
  const rejectPartial = await store.selectCareerTrack('legacy_track_user', 'backend', false);
  assert.equal(rejectPartial.ok, false);
  assert.equal(rejectPartial.reason, 'track_switch_forbidden');

  // Complete all 10 chapters in legacy `bestScores` -> switch to backend succeeds & preserves frontend scores!
  const fullScores: Record<string, number> = {};
  for (let i = 1; i <= 10; i++) fullScores[String(i)] = 95;
  await db.collection('users').doc('legacy_track_user').set(
    { bestScores: fullScores, unlockedLevel: 10 },
    { merge: true },
  );
  const okSwitch = await store.selectCareerTrack('legacy_track_user', 'backend', false);
  assert.equal(okSwitch.ok, true);
  // A newly selected track after completing the prior track starts unlocked.
  assert.equal(okSwitch.isTrackLocked, false);
  const locked = await store.selectCareerTrack('legacy_track_user', 'backend', true);
  assert.equal(locked.isTrackLocked, true);
  const bypass = await store.selectCareerTrack('legacy_track_user', 'mobile', false);
  assert.equal(bypass.ok, false);

  const afterSnap = await db.collection('users').doc('legacy_track_user').get();
  const afterData = afterSnap.data() ?? {};
  assert.equal(afterData.selectedTrack, 'backend');
  assert.equal(afterData.trackProgress?.frontend?.completedChapterCount, 10);
  assert.deepEqual(afterData.bestScores, {}); // No score transfer to backend!

  // P1-02: Real Firestore concurrent competency slot reservation -> at most 1 winner!
  const [slot1, slot2] = await Promise.all([
    store.reserveCompetencySessionSlot('race_comp_u', 'app_race', 'sess_1'),
    store.reserveCompetencySessionSlot('race_comp_u', 'app_race', 'sess_2'),
  ]);
  const slotWinners = [slot1, slot2].filter((s) => s.reserved);
  assert.equal(slotWinners.length, 1);
});

test('official assessment outcome persists attempt and progress atomically, with safe concurrent retries', { skip: !EMULATOR_HOST }, async () => {
  const store = new VerujiDurableStore();
  await store.ensureReady();
  const db = getFirestore();
  const uid = 'assessment_atomic_user';
  const user = db.collection('users').doc(uid);
  const app = user.collection('applications').doc('app1');
  const now = Date.now();
  const session = {
    sessionId: 'atomic-session', userId: uid, track: 'frontend', level: 10,
    mode: 'competency' as const, jobApplicationId: 'app1', configVersion: 'test',
    questions: [], status: 'GRADED' as const, createdAtMs: now, expiresAtMs: now + 60000,
    currentQuestionIndex: 0, currentGroup: 'easy' as const,
    groups: { easy: { locked: true }, medium: { locked: true }, hard: { locked: true } },
    drafts: {}, warningCount: 0, incidents: [],
  };
  const outcome = {
    uid, session, actualScore: 95, passed: true, disqualified: false,
    proctoringVerified: true, completedAtUtc: new Date(now).toISOString(),
    attemptRecord: { actualScore: 95, passed: true },
  };
  assert.equal((await store.writeOfficialAssessmentOutcome(outcome)).persisted, false);
  assert.equal((await user.collection('attempts').doc(session.sessionId).get()).exists, false);
  await app.set({ competencyPassed: false });
  const results = await Promise.all([store.writeOfficialAssessmentOutcome(outcome), store.writeOfficialAssessmentOutcome(outcome)]);
  assert.ok(results.every(result => result.persisted));
  assert.equal((await app.get()).data()?.competencyPassed, true);
  assert.equal((await user.collection('attempts').doc(session.sessionId).get()).data()?.officialOutcomeApplied, true);
});
