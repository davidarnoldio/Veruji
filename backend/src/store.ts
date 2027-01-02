import crypto from 'node:crypto';
import type { Firestore } from 'firebase-admin/firestore';
import {
  COMPETENCY_CONFIG,
  type AssessmentMode,
  type Difficulty,
  type StoredQuestion,
} from './scoring.js';
import {
  canonicalEmailRegistryKeys,
  computeBiometricBucketKey,
  computeBiometricNeighborBucketKeys,
  normalizeCanonicalTrack,
  type BiometricSignatureInput,
} from './security.js';

export type SessionLifecycleStatus =
  | 'CREATED'
  | 'PREPARING'
  | 'READY'
  | 'IN_PROGRESS'
  | 'SUBMITTED'
  | 'GRADING'
  | 'PENDING_GRADING'
  | 'GRADED'
  | 'DISQUALIFIED'
  | 'EXPIRED';

export interface LockedAnswerSnapshot {
  sessionId: string;
  questionId: string;
  difficulty: Difficulty;
  answer: string;
  revision: number;
  startedAt: number;
  submittedAt: number;
  deadline: number;
  officialElapsedMs: number;
  timedOut: boolean;
  locked: true;
}

export interface GroupTimingState {
  startedAtMs?: number;
  deadlineAtMs?: number;
  submittedAtMs?: number;
  officialElapsedMs?: number;
  timedOut?: boolean;
  locked: boolean;
  lockedSnapshot?: Record<string, LockedAnswerSnapshot>;
}

export interface AnswerDraftRecord {
  questionId: string;
  answer: string;
  revision: number;
  updatedAtMs: number;
}

export interface ProctoringIncidentRecord {
  incidentId: string;
  reason: string;
  occurredAtMs: number;
  durationMs: number;
}

export interface PersistedAssessmentSession {
  sessionId: string;
  userId: string;
  track: string;
  level: number;
  mode: AssessmentMode;
  configVersion: string;
  jobApplicationId?: string;
  requirementsSnapshot?: string;
  questions: StoredQuestion[];
  status: SessionLifecycleStatus;
  createdAtMs: number;
  startedAtMs?: number;
  expiresAtMs: number;
  finalizedAtMs?: number;
  gradingClaimedAtMs?: number;
  gradingClaimId?: string;
  currentQuestionIndex: number;
  currentGroup: Difficulty;
  groups: Record<Difficulty, GroupTimingState>;
  drafts: Record<string, AnswerDraftRecord>;
  warningCount: number;
  incidents: ProctoringIncidentRecord[];
  lastHeartbeatAtMs?: number;
  lastHeartbeatSeq?: number;
  heartbeatCount?: number;
  monitoringGapDetected?: boolean;
  maxHeartbeatGapMs?: number;
  proctoringStatus?: 'PENDING' | 'MONITORED' | 'DEGRADED' | 'UNVERIFIABLE';
  gradedResult?: Record<string, unknown>;
}

export interface InterviewStageRecord {
  stageIndex: number;
  stageId: string;
  question: string;
  transcript: string;
  startedAtMs: number;
  submittedAtMs: number;
  officialElapsedSec: number;
}

export interface PersistedInterviewSession {
  interviewSessionId: string;
  userId: string;
  jobApplicationId: string;
  competencySessionId?: string;
  track: string;
  officialQuestions?: string[];
  followUpQuestionGenerated?: boolean;
  startedAtMs: number;
  expiresAtMs: number;
  currentStage: number;
  stages: InterviewStageRecord[];
  status: 'IN_PROGRESS' | 'COMPLETED' | 'EVALUATING' | 'PENDING_EVALUATION' | 'EVALUATED';
  evaluationClaimedAtMs?: number;
  evaluationClaimId?: string;
  evaluation?: Record<string, unknown>;
}

export interface DailyQuestEvaluationRecord {
  correctCount: number;
  wrongCount: number;
  weakTopics: string[];
  improvedTopics: string[];
  feedback: string;
  completedAtUtc: string;
  durationSeconds: number;
  evaluationStatus: 'EVALUATED' | 'PENDING_EVALUATION';
}

export interface DailyQuestAssignmentRecord {
  id: string;
  userId: string;
  jobApplicationId: string;
  track: string;
  utcDateKey: string;
  missedUtcDays: number;
  generationStatus?: 'GENERATING' | 'READY';
  generationClaimedAtMs?: number;
  questions: Array<{
    id: string;
    topic: string;
    difficulty: Difficulty;
    prompt: string;
    hint: string;
  }>;
  createdAtUtc: string;
  completedAtUtc?: string;
  durationSeconds?: number;
  evaluationClaimedAtMs?: number;
  evaluationClaimId?: string;
  evaluation?: DailyQuestEvaluationRecord;
}

export interface ReviewH1CacheRecord {
  id: string;
  userId: string;
  jobApplicationId: string;
  companyName: string;
  position: string;
  interviewDateIso?: string;
  items: Array<{
    topic: string;
    previousQuestion: string;
    userAnswer: string;
    mistakeSummary: string;
    correctConcept: string;
    improvedAnswer: string;
    improvementReason: string;
  }>;
  finalTips: string[];
  generatedAtUtc: string;
}

export interface DurableOtpChallenge {
  challengeId: string;
  channel: 'google_email';
  purpose: 'register' | 'forgot_password';
  target: string;
  codeHash: string;
  salt: string;
  expiresAt: number;
  remainingAttempts: number;
  consumed: boolean;
  createdAtMs: number;
}

export interface OtpVerificationProofRecord {
  proofId: string;
  email: string;
  purpose: 'register' | 'forgot_password';
  expiresAtMs: number;
  consumed: boolean;
  registrationUid?: string;
  registrationClaimedAtMs?: number;
}

export interface UserEligibilitySnapshot {
  completedChapterCount: number;
  unlockedLevel: number;
  selectedTrack?: string | null;
  applicationExists: boolean;
  applicationTrack?: string | null;
  interviewDate?: string | null;
  competencyPassed: boolean;
  latestCompetencyScore: number | null;
  interviewCompleted: boolean;
  competencyCompletedAtUtc?: string | null;
  interviewCompletedAtUtc?: string | null;
  firstDailyQuestAvailableAtUtc?: string | null;
  dailyQuestCompletedDatesUtc: string[];
  emailVerifiedByVeruji?: boolean;
  trackProgress?: Record<
    string,
    {
      bestScores: Record<string, number>;
      unlockedLevel: number;
      completedChapterCount: number;
      progressPercent: number;
    }
  >;
}

/**
 * Menghapus semua properti bernilai `undefined` secara rekursif sebelum dikirim
 * ke Cloud Firestore agar tidak pernah melempar error serialisasi `undefined`,
 * sembari tetap menjaga `null` dan tipe primitif/Date/native object.
 */
export function stripUndefinedForFirestore<T>(input: T): T {
  if (input === null || input === undefined) {
    return input;
  }
  if (Array.isArray(input)) {
    return input
      .filter((item) => item !== undefined)
      .map((item) => stripUndefinedForFirestore(item)) as unknown as T;
  }
  if (typeof input === 'object') {
    const proto = Object.getPrototypeOf(input);
    if (proto !== Object.prototype && proto !== null) {
      return input;
    }
    const cleaned: Record<string, unknown> = {};
    for (const [key, val] of Object.entries(input as Record<string, unknown>)) {
      if (val !== undefined) {
        cleaned[key] = stripUndefinedForFirestore(val);
      }
    }
    return cleaned as T;
  }
  return input;
}

function safeDocId(raw: string): string {
  return crypto.createHash('sha256').update(raw).digest('hex').slice(0, 48);
}

let firestoreDb: Firestore | null = null;
let initAttempted = false;
let initErrorSummary: string | null = null;

async function ensureAdminFirestore(): Promise<Firestore | null> {
  if (initAttempted) return firestoreDb;
  initAttempted = true;
  const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  const adcPath = process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  const projectId = process.env.FIREBASE_PROJECT_ID?.trim();
  const clientEmail = process.env.FIREBASE_CLIENT_EMAIL?.trim();
  const privateKey = process.env.FIREBASE_PRIVATE_KEY?.replace(/\\n/g, '\n').trim();

  const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST?.trim();
  if (
    !emulatorHost &&
    !rawJson &&
    !adcPath &&
    !(projectId && clientEmail && privateKey)
  ) {
    initErrorSummary = 'Kredensial Firebase Admin belum dikonfigurasi.';
    return null;
  }
  try {
    const appMod = await import('firebase-admin/app');
    const fsMod = await import('firebase-admin/firestore');
    if (appMod.getApps().length > 0) {
      firestoreDb = fsMod.getFirestore();
      return firestoreDb;
    }
    if (emulatorHost && process.env.NODE_ENV !== 'production') {
      appMod.initializeApp({
        projectId: projectId || process.env.GCLOUD_PROJECT || 'veruji-gdgoc-app',
      });
      firestoreDb = fsMod.getFirestore();
      return firestoreDb;
    }
    if (rawJson) {
      const parsed = JSON.parse(rawJson);
      appMod.initializeApp({
        credential: appMod.cert(parsed),
        projectId:
          parsed.project_id ||
          process.env.FIREBASE_PROJECT_ID ||
          'veruji-gdgoc-app',
      });
      firestoreDb = fsMod.getFirestore();
      return firestoreDb;
    }
    if (projectId && clientEmail && privateKey) {
      appMod.initializeApp({
        credential: appMod.cert({
          projectId,
          clientEmail,
          privateKey,
        }),
      });
      firestoreDb = fsMod.getFirestore();
      return firestoreDb;
    }
    if (adcPath) {
      appMod.initializeApp({
        credential: appMod.applicationDefault(),
      });
      firestoreDb = fsMod.getFirestore();
      return firestoreDb;
    }
  } catch (err) {
    initErrorSummary = 'Inisialisasi Firebase Admin gagal.';
    console.warn('[VerujiStore] Firebase Admin init skipped:', (err as Error).message);
  }
  return null;
}

export function getAdminFirestore(): Firestore | null {
  return firestoreDb;
}

/**
 * Memverifikasi Firebase ID Token dari header `Authorization: Bearer <token>`
 * menggunakan dynamic import `firebase-admin/auth` dengan dukungan `checkRevoked`.
 */
export async function verifyFirebaseBearerToken(
  authHeader: string | undefined,
  options?: { checkRevoked?: boolean },
): Promise<
  | {
      ok: true;
      uid: string;
      email?: string;
      emailVerified: boolean;
      authTimeSec: number;
      signInProvider?: string;
    }
  | {
      ok: false;
      reason: 'missing' | 'revoked' | 'disabled' | 'expired' | 'invalid';
    }
> {
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return { ok: false, reason: 'missing' };
  }
  const token = authHeader.slice(7).trim();
  if (!token) return { ok: false, reason: 'missing' };
  const db = await ensureAdminFirestore();
  if (!db) return { ok: false, reason: 'invalid' };
  try {
    const appMod = await import('firebase-admin/app');
    const authMod = await import('firebase-admin/auth');
    const adminApp = appMod.getApps()[0];
    if (!adminApp) {
      console.error('[verifyIdToken] no_admin_app');
      return { ok: false, reason: 'invalid' };
    }
    const decoded = await authMod
      .getAuth(adminApp)
      .verifyIdToken(token, Boolean(options?.checkRevoked));
    return {
      ok: true,
      uid: decoded.uid,
      email: decoded.email,
      emailVerified: decoded.email_verified === true,
      authTimeSec: Number(decoded.auth_time ?? 0),
      signInProvider: decoded.firebase?.sign_in_provider,
    };
  } catch (err) {
    const code = (err as { code?: string })?.code ?? '';
    console.error('[verifyIdToken]', code || 'unknown', (err as Error)?.message ?? '');
    if (code === 'auth/id-token-revoked') {
      return { ok: false, reason: 'revoked' };
    }
    if (code === 'auth/user-disabled') {
      return { ok: false, reason: 'disabled' };
    }
    if (code === 'auth/id-token-expired') {
      return { ok: false, reason: 'expired' };
    }
    return { ok: false, reason: 'invalid' };
  }
}

export class VerujiDurableStore {
  constructor(options?: { forceMemoryOnly?: boolean }) {
    this.forceMemoryOnly = Boolean(options?.forceMemoryOnly);
  }

  private readonly forceMemoryOnly: boolean;
  private readonly memSessions = new Map<string, PersistedAssessmentSession>();
  private readonly memDailyQuests = new Map<string, DailyQuestAssignmentRecord>();
  private readonly memReviewH1 = new Map<string, ReviewH1CacheRecord>();
  private readonly memReports = new Map<
    string,
    { questionId: string; reason: string; reportedAtMs: number }
  >();
  private readonly memOtpChallenges = new Map<string, DurableOtpChallenge>();
  private readonly memOtpProofs = new Map<string, OtpVerificationProofRecord>();
  private readonly memInterviewSessions = new Map<string, PersistedInterviewSession>();
  private readonly memFaceRegistry = new Map<
    string,
    {
      uid: string;
      signature: {
        eyeDistToFaceWidth: number;
        noseToEyesRatio: number;
        mouthWidthToEyeDist: number;
        faceAspectRatio: number;
        mouthToNoseRatio: number;
      };
    }
  >();
  private readonly memOtpRateLimits = new Map<
    string,
    { lastSentAt: number; count: number }
  >();
  private readonly memAttemptLimits = new Map<
    string,
    { windowStart: number; count: number }
  >();
  private readonly memQuestionBank = new Map<
    string,
    Array<Omit<StoredQuestion, 'id'>>
  >();
  private readonly memUserQuestionFingerprints = new Map<string, string[]>();

  private async getDb(): Promise<Firestore | null> {
    if (this.forceMemoryOnly) return null;
    return ensureAdminFirestore();
  }

  /**
   * Memastikan inisialisasi lazy Firebase Admin selesai sebelum pengecekan
   * `isFirestoreBacked` / `isDurableWriteBlockedInProduction` pada cold start serverless.
   */
  async ensureReady(): Promise<boolean> {
    await this.getDb();
    return this.isFirestoreBacked;
  }

  get isFirestoreBacked(): boolean {
    if (this.forceMemoryOnly) return false;
    return firestoreDb !== null;
  }

  get storageMode(): 'firestore' | 'memory' {
    return this.isFirestoreBacked ? 'firestore' : 'memory';
  }

  get isProductionEnvironment(): boolean {
    return (
      process.env.VERCEL_ENV === 'production' ||
      process.env.NODE_ENV === 'production'
    );
  }

  /**
   * Di lingkungan produksi, Firestore WAJIB aktif untuk seluruh proses resmi.
   * Tidak ada fallback memory storage di production.
   */
  get isDurableWriteBlockedInProduction(): boolean {
    return this.isProductionEnvironment && !this.isFirestoreBacked;
  }

  get statusSummary(): {
    mode: 'firestore' | 'memory';
    isProduction: boolean;
    durableReady: boolean;
    note: string | null;
  } {
    return {
      mode: this.storageMode,
      isProduction: this.isProductionEnvironment,
      durableReady: this.isFirestoreBacked,
      note: this.isFirestoreBacked ? null : initErrorSummary,
    };
  }

  async saveSession(session: PersistedAssessmentSession): Promise<{ persisted: boolean }> {
    const clean = stripUndefinedForFirestore(session);
    this.memSessions.set(clean.sessionId, clean);
    const db = await this.getDb();
    if (!db) {
      return { persisted: false };
    }
    await db
      .collection('assessmentSessions')
      .doc(clean.sessionId)
      .set(clean, { merge: true });
    return { persisted: true };
  }

  async getSession(sessionId: string): Promise<PersistedAssessmentSession | null> {
    const db = await this.getDb();
    if (db) {
      const snap = await db.collection('assessmentSessions').doc(sessionId).get();
      if (snap.exists) {
        const data = snap.data() as PersistedAssessmentSession;
        this.memSessions.set(sessionId, data);
        return data;
      }
      return null;
    }
    return this.memSessions.get(sessionId) ?? null;
  }

  /**
   * Menemukan sesi aktif pengguna (READY / IN_PROGRESS / SUBMITTED / GRADING / PENDING_GRADING)
   * lintas perangkat/restart tanpa bergantung pada sessionId lokal di Flutter.
   */
  async findActiveSessionsForUser(
    userId: string,
    filters?: {
      track?: string;
      jobApplicationId?: string;
      mode?: AssessmentMode;
    },
  ): Promise<PersistedAssessmentSession[]> {
    const activeStatuses: SessionLifecycleStatus[] = [
      'READY',
      'IN_PROGRESS',
      'SUBMITTED',
      'GRADING',
      'PENDING_GRADING',
    ];
    const nowMs = Date.now();
    const db = await this.getDb();
    let candidates: PersistedAssessmentSession[] = [];
    if (db) {
      const snap = await db
        .collection('assessmentSessions')
        .where('userId', '==', userId)
        .where('status', 'in', activeStatuses)
        .orderBy('createdAtMs', 'desc')
        .limit(10)
        .get();
      candidates = snap.docs.map((d) => d.data() as PersistedAssessmentSession);
    } else {
      for (const sess of this.memSessions.values()) {
        if (sess.userId === userId && activeStatuses.includes(sess.status)) {
          candidates.push(sess);
        }
      }
      candidates.sort((a, b) => b.createdAtMs - a.createdAtMs);
    }

    return candidates.filter((s) => {
      if (
        (s.status === 'READY' || s.status === 'IN_PROGRESS') &&
        s.expiresAtMs < nowMs
      ) {
        return false;
      }
      if (filters?.track && s.track !== filters.track) return false;
      if (
        filters?.jobApplicationId &&
        s.jobApplicationId !== filters.jobApplicationId
      ) {
        return false;
      }
      if (filters?.mode && s.mode !== filters.mode) return false;
      return true;
    });
  }

  /**
   * Penyimpanan draft jawaban secara atomik (Firestore Transaction + targeted field update):
   * - Validasi deadline server: tolak draft jika `nowMs > deadlineAtMs` (`deadline_passed`)
   * - Revision lebih kecil -> abaikan (stale_revision_ignored)
   * - Revision sama & isi sama -> idempotent_retry (sukses)
   * - Revision sama & isi berbeda -> revision_conflict (tolak, jangan timpa diam-diam!)
   * - Kelompok terkunci -> tolak (group_locked)
   */
  async saveDraft(
    sessionId: string,
    draft: AnswerDraftRecord,
    currentQuestionIndex?: number,
    nowMs: number = Date.now(),
  ): Promise<{ saved: boolean; persisted: boolean; conflict?: boolean; reason?: string }> {
    const cleanDraft = stripUndefinedForFirestore({
      ...draft,
      updatedAtMs: nowMs,
    });
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      const outcome = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { saved: false, reason: 'session_not_found' };
        const session = snap.data() as PersistedAssessmentSession;
        const q = session.questions.find((item) => item.id === cleanDraft.questionId);
        if (!q) return { saved: false, reason: 'question_not_found' };
        const grp = session.groups[q.difficulty];
        if (grp?.locked) {
          return { saved: false, reason: 'group_locked' };
        }
        if (session.mode === 'competency' && !grp?.startedAtMs) {
          return { saved: false, reason: 'group_not_started' };
        }
        if (grp?.deadlineAtMs && nowMs > grp.deadlineAtMs) {
          return { saved: false, reason: 'deadline_passed' };
        }
        const existing = session.drafts?.[cleanDraft.questionId];
        if (existing) {
          if (cleanDraft.revision < existing.revision) {
            return { saved: true, reason: 'stale_revision_ignored' };
          }
          if (cleanDraft.revision === existing.revision) {
            if (existing.answer === cleanDraft.answer) {
              return { saved: true, reason: 'idempotent_retry' };
            }
            return { saved: false, conflict: true, reason: 'revision_conflict' };
          }
        }
        const updates: Record<string, unknown> = {
          [`drafts.${cleanDraft.questionId}`]: cleanDraft,
        };
        if (
          typeof currentQuestionIndex === 'number' &&
          currentQuestionIndex >= 0 &&
          currentQuestionIndex < session.questions.length
        ) {
          const targetQ = session.questions[currentQuestionIndex];
          if (!session.groups[targetQ.difficulty]?.locked) {
            updates.currentQuestionIndex = currentQuestionIndex;
          }
        }
        tx.update(ref, updates);
        return { saved: true };
      });
      return {
        saved: outcome.saved,
        persisted: outcome.saved,
        conflict: outcome.conflict,
        reason: outcome.reason,
      };
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return { saved: false, persisted: false, reason: 'session_not_found' };
    const q = session.questions.find((item) => item.id === cleanDraft.questionId);
    if (!q) return { saved: false, persisted: false, reason: 'question_not_found' };
    const grp = session.groups[q.difficulty];
    if (grp?.locked) {
      return { saved: false, persisted: false, reason: 'group_locked' };
    }
    if (session.mode === 'competency' && !grp?.startedAtMs) {
      return { saved: false, persisted: false, reason: 'group_not_started' };
    }
    if (grp?.deadlineAtMs && nowMs > grp.deadlineAtMs) {
      return { saved: false, persisted: false, reason: 'deadline_passed' };
    }
    const existing = session.drafts[cleanDraft.questionId];
    if (existing) {
      if (cleanDraft.revision < existing.revision) {
        return { saved: true, persisted: false, reason: 'stale_revision_ignored' };
      }
      if (cleanDraft.revision === existing.revision) {
        if (existing.answer === cleanDraft.answer) {
          return { saved: true, persisted: false, reason: 'idempotent_retry' };
        }
        return { saved: false, persisted: false, conflict: true, reason: 'revision_conflict' };
      }
    }
    session.drafts[cleanDraft.questionId] = cleanDraft;
    if (
      typeof currentQuestionIndex === 'number' &&
      currentQuestionIndex >= 0 &&
      currentQuestionIndex < session.questions.length
    ) {
      const targetQ = session.questions[currentQuestionIndex];
      if (!session.groups[targetQ.difficulty]?.locked) {
        session.currentQuestionIndex = currentQuestionIndex;
      }
    }
    return { saved: true, persisted: false };
  }

  /**
   * Atomic claim untuk pekerjaan grading agar 2 request paralel tidak memanggil Gemini ganda,
   * disertai `claimId` unik agar pekerjaan lama (stale lease) tidak dapat menimpa hasil klaim baru.
   */
  async claimGrading(
    sessionId: string,
    nowMs: number = Date.now(),
    leaseMs: number = 90_000,
  ): Promise<{
    outcome: 'claimed' | 'already_graded' | 'already_processing' | 'not_found';
    claimId?: string;
    session?: PersistedAssessmentSession;
  }> {
    const newClaimId = crypto.randomUUID();
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { outcome: 'not_found' as const };
        const session = snap.data() as PersistedAssessmentSession;
        if (
          session.gradedResult ||
          session.status === 'GRADED' ||
          session.status === 'DISQUALIFIED'
        ) {
          return { outcome: 'already_graded' as const, session };
        }
        if (
          session.status === 'GRADING' &&
          session.gradingClaimedAtMs &&
          nowMs - session.gradingClaimedAtMs < leaseMs
        ) {
          return { outcome: 'already_processing' as const, session };
        }
        tx.update(ref, {
          status: 'GRADING',
          gradingClaimedAtMs: nowMs,
          gradingClaimId: newClaimId,
        });
        session.status = 'GRADING';
        session.gradingClaimedAtMs = nowMs;
        session.gradingClaimId = newClaimId;
        return { outcome: 'claimed' as const, claimId: newClaimId, session };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return { outcome: 'not_found' };
    if (
      session.gradedResult ||
      session.status === 'GRADED' ||
      session.status === 'DISQUALIFIED'
    ) {
      return { outcome: 'already_graded', session };
    }
    if (
      session.status === 'GRADING' &&
      session.gradingClaimedAtMs &&
      nowMs - session.gradingClaimedAtMs < leaseMs
    ) {
      return { outcome: 'already_processing', session };
    }
    session.status = 'GRADING';
    session.gradingClaimedAtMs = nowMs;
    session.gradingClaimId = newClaimId;
    return { outcome: 'claimed', claimId: newClaimId, session };
  }

  /**
   * Menyimpan hasil grading resmi secara atomik HANYA jika `claimId` masih aktif,
   * sehingga worker yang terlambat/expired tidak dapat menimpa hasil klaim yang lebih baru.
   */
  async completeGrading(
    sessionId: string,
    claimId: string,
    nextStatus: 'GRADED' | 'DISQUALIFIED' | 'PENDING_GRADING',
    gradedResult?: Record<string, unknown>,
  ): Promise<{ committed: boolean; persisted: boolean; reason?: string }> {
    const nowMs = Date.now();
    const cleanResult = gradedResult
      ? stripUndefinedForFirestore(gradedResult)
      : undefined;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      const outcome = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { committed: false, reason: 'not_found' };
        const session = snap.data() as PersistedAssessmentSession;
        if (session.status === 'GRADED' || session.status === 'DISQUALIFIED') {
          return { committed: false, reason: 'already_finalized' };
        }
        if (session.gradingClaimId && session.gradingClaimId !== claimId) {
          return { committed: false, reason: 'stale_claim_rejected' };
        }
        const updates: Record<string, unknown> = {
          status: nextStatus,
        };
        if (nextStatus === 'GRADED' || nextStatus === 'DISQUALIFIED') {
          updates.finalizedAtMs = nowMs;
        }
        if (cleanResult !== undefined) {
          updates.gradedResult = cleanResult;
        }
        tx.update(ref, updates);
        return { committed: true };
      });
      return {
        committed: outcome.committed,
        persisted: outcome.committed,
        reason: outcome.reason,
      };
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return { committed: false, persisted: false, reason: 'not_found' };
    if (session.status === 'GRADED' || session.status === 'DISQUALIFIED') {
      return { committed: false, persisted: false, reason: 'already_finalized' };
    }
    if (session.gradingClaimId && session.gradingClaimId !== claimId) {
      return { committed: false, persisted: false, reason: 'stale_claim_rejected' };
    }
    session.status = nextStatus;
    if (nextStatus === 'GRADED' || nextStatus === 'DISQUALIFIED') {
      session.finalizedAtMs = nowMs;
    }
    if (cleanResult !== undefined) {
      session.gradedResult = cleanResult;
    }
    return { committed: true, persisted: false };
  }

  /**
   * Memulai kelompok kesulitan secara idempoten dengan timestamp resmi server.
   * SEC-005: Menegakkan urutan ketat EASY -> MEDIUM -> HARD (menolak start di luar urutan).
   */
  async startGroup(
    sessionId: string,
    diff: Difficulty,
    nowMs: number = Date.now(),
  ): Promise<
    | { ok: true; group: GroupTimingState; questions: StoredQuestion[] }
    | { ok: false; reason: 'not_found' | 'group_out_of_order' }
  > {
    const durationMs = COMPETENCY_CONFIG.groups[diff].durationSeconds * 1000;
    const isOrderValid = (session: PersistedAssessmentSession): boolean => {
      if (session.mode !== 'competency') return true;
      if (diff === 'medium' && !session.groups.easy?.locked) return false;
      if (diff === 'hard' && (!session.groups.easy?.locked || !session.groups.medium?.locked)) {
        return false;
      }
      return true;
    };

    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { ok: false as const, reason: 'not_found' as const };
        const session = snap.data() as PersistedAssessmentSession;
        if (!isOrderValid(session)) {
          return { ok: false as const, reason: 'group_out_of_order' as const };
        }
        const groupQuestions = session.questions.filter((q) => q.difficulty === diff);
        if (session.status === 'DISQUALIFIED' || session.status === 'GRADED') {
          return { ok: true as const, group: session.groups[diff], questions: groupQuestions };
        }
        const current = session.groups[diff];
        if (!current.startedAtMs) {
          const firstIdx = session.questions.findIndex((q) => q.difficulty === diff);
          const updated: GroupTimingState = {
            startedAtMs: nowMs,
            deadlineAtMs: nowMs + durationMs,
            locked: false,
          };
          tx.update(ref, {
            [`groups.${diff}`]: updated,
            currentGroup: diff,
            ...(firstIdx >= 0 ? { currentQuestionIndex: firstIdx } : {}),
            status: 'IN_PROGRESS',
            startedAtMs: session.startedAtMs ?? nowMs,
          });
          return { ok: true as const, group: updated, questions: groupQuestions };
        }
        return { ok: true as const, group: current, questions: groupQuestions };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return { ok: false, reason: 'not_found' };
    if (!isOrderValid(session)) {
      return { ok: false, reason: 'group_out_of_order' };
    }
    const groupQuestions = session.questions.filter((q) => q.difficulty === diff);
    if (session.status === 'DISQUALIFIED' || session.status === 'GRADED') {
      return { ok: true, group: session.groups[diff], questions: groupQuestions };
    }
    const current = session.groups[diff];
    if (!current.startedAtMs) {
      const firstIdx = session.questions.findIndex((q) => q.difficulty === diff);
      current.startedAtMs = nowMs;
      current.deadlineAtMs = nowMs + durationMs;
      session.currentGroup = diff;
      if (firstIdx >= 0) session.currentQuestionIndex = firstIdx;
      session.status = 'IN_PROGRESS';
      session.startedAtMs = session.startedAtMs ?? nowMs;
    }
    return { ok: true, group: current, questions: groupQuestions };
  }

  /**
   * Menutup kelompok kesulitan secara atomik, memvalidasi bahwa setiap questionId
   * milik sesi & kelompok yang sesuai, mencatat jawaban kosong sebagai "",
   * dan membekukan immutable `lockedSnapshot` + `officialElapsedMs` server.
   */
  async submitGroup(
    sessionId: string,
    diff: Difficulty,
    answers: Array<{ questionId: string; answer: string; revision?: number }>,
    nowMs: number = Date.now(),
    options?: { forceTimedOut?: boolean },
  ): Promise<GroupTimingState | null> {
    const maxMs = COMPETENCY_CONFIG.groups[diff].durationSeconds * 1000;

    const buildLockedGroup = (
      session: PersistedAssessmentSession,
    ): {
      updatedGroup: GroupTimingState;
      draftUpdates: Record<string, AnswerDraftRecord>;
      nextIndex: number;
    } => {
      const current = session.groups[diff];
      const startedMs = current.startedAtMs ?? session.startedAtMs ?? nowMs;
      const deadlineMs = current.deadlineAtMs ?? startedMs + maxMs;
      const isTimedOut = Boolean(options?.forceTimedOut) || nowMs > deadlineMs;
      // Jika melewati deadline, durasi resmi dikunci ke maxMs (tidak pernah mendapat bonus waktu).
      const officialElapsedMs = isTimedOut
        ? maxMs
        : Math.max(0, Math.min(maxMs, nowMs - startedMs));

      const groupQuestions = session.questions.filter((q) => q.difficulty === diff);
      const validIds = new Set(groupQuestions.map((q) => q.id));
      const incomingById = new Map<
        string,
        { answer: string; revision: number }
      >();
      for (const item of answers) {
        if (item?.questionId && validIds.has(String(item.questionId))) {
          incomingById.set(String(item.questionId), {
            answer: String(item.answer ?? ''),
            revision: Number(item.revision ?? 1),
          });
        }
      }

      const lockedSnapshot: Record<string, LockedAnswerSnapshot> = {};
      const draftUpdates: Record<string, AnswerDraftRecord> = {};

      for (const q of groupQuestions) {
        const existingDraft = session.drafts?.[q.id];
        const validPreDeadlineDraft =
          existingDraft && existingDraft.updatedAtMs <= deadlineMs
            ? existingDraft
            : undefined;
        const incoming = incomingById.get(q.id);

        // ATURAN KETAT DEADLINE:
        // - Jika sudah melewati deadline (`isTimedOut`), TOLAK seluruh jawaban baru dari request!
        //   Gunakan HANYA draft sah yang diterima server sebelum/saat deadline.
        //   Jika tidak ada draft sah, pertahankan jawaban kosong "".
        let chosenAnswer = '';
        let chosenRev = 0;
        if (isTimedOut) {
          if (validPreDeadlineDraft) {
            chosenAnswer = validPreDeadlineDraft.answer;
            chosenRev = validPreDeadlineDraft.revision;
          }
        } else if (existingDraft && incoming) {
          if (incoming.revision >= existingDraft.revision) {
            chosenAnswer = incoming.answer;
            chosenRev = incoming.revision;
          } else {
            chosenAnswer = existingDraft.answer;
            chosenRev = existingDraft.revision;
          }
        } else if (existingDraft) {
          chosenAnswer = existingDraft.answer;
          chosenRev = existingDraft.revision;
        } else if (incoming) {
          chosenAnswer = incoming.answer;
          chosenRev = incoming.revision;
        }

        lockedSnapshot[q.id] = {
          sessionId: session.sessionId,
          questionId: q.id,
          difficulty: diff,
          answer: chosenAnswer,
          revision: chosenRev,
          startedAt: startedMs,
          submittedAt: nowMs,
          deadline: deadlineMs,
          officialElapsedMs,
          timedOut: isTimedOut,
          locked: true,
        };
        draftUpdates[q.id] = {
          questionId: q.id,
          answer: chosenAnswer,
          revision: chosenRev,
          updatedAtMs: nowMs,
        };
      }

      const updatedGroup: GroupTimingState = stripUndefinedForFirestore({
        startedAtMs: startedMs,
        deadlineAtMs: deadlineMs,
        submittedAtMs: nowMs,
        officialElapsedMs,
        timedOut: isTimedOut,
        locked: true,
        lockedSnapshot,
      });

      const lastGroupIdx = session.questions.reduce(
        (acc, q, idx) => (q.difficulty === diff ? idx : acc),
        -1,
      );
      const nextIndex = Math.min(
        session.questions.length - 1,
        Math.max(0, lastGroupIdx + 1),
      );

      return { updatedGroup, draftUpdates, nextIndex };
    };

    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return null;
        const session = snap.data() as PersistedAssessmentSession;
        const current = session.groups[diff];
        if (current.locked) return current;
        if (session.mode === 'competency' && !current.startedAtMs) {
          return null;
        }

        const { updatedGroup, draftUpdates, nextIndex } = buildLockedGroup(session);
        const updates: Record<string, unknown> = {
          [`groups.${diff}`]: updatedGroup,
          currentQuestionIndex: nextIndex,
        };
        for (const [qId, d] of Object.entries(draftUpdates)) {
          updates[`drafts.${qId}`] = d;
        }
        tx.update(ref, updates);
        return updatedGroup;
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    const current = session.groups[diff];
    if (session.mode === 'competency' && !current.startedAtMs && !current.locked) {
      return null;
    }
    if (!current.locked) {
      const { updatedGroup, draftUpdates, nextIndex } = buildLockedGroup(session);
      session.groups[diff] = updatedGroup;
      session.currentQuestionIndex = nextIndex;
      for (const [qId, d] of Object.entries(draftUpdates)) {
        session.drafts[qId] = d;
      }
      return updatedGroup;
    }
    return current;
  }

  /**
   * Memfinalisasi otomatis kelompok yang deadline resminya sudah terlewati di server
   * berdasarkan draft valid terakhir yang sudah diterima server.
   */
  async finalizeExpiredGroups(
    sessionId: string,
    nowMs: number = Date.now(),
  ): Promise<PersistedAssessmentSession | null> {
    const session = await this.getSession(sessionId);
    if (!session) return null;
    const order: Difficulty[] = ['easy', 'medium', 'hard'];
    for (const diff of order) {
      const g = session.groups[diff];
      if (!g.locked && g.deadlineAtMs && nowMs > g.deadlineAtMs) {
        await this.submitGroup(sessionId, diff, [], nowMs, {
          forceTimedOut: true,
        });
      }
    }
    return this.getSession(sessionId);
  }

  /**
   * Pencatatan insiden proctoring secara atomik & terdeduplikasi berdasarkan incidentId.
   */
  async recordIncident(
    sessionId: string,
    incident: ProctoringIncidentRecord,
  ): Promise<{
    accepted: boolean;
    duplicate: boolean;
    warningCount: number;
    sessionStatus: SessionLifecycleStatus;
    disqualified: boolean;
  } | null> {
    const cleanIncident = stripUndefinedForFirestore(incident);
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return null;
        const session = snap.data() as PersistedAssessmentSession;
        const incidents = Array.isArray(session.incidents)
          ? [...session.incidents]
          : [];
        const isDuplicate = incidents.some(
          (i) => i.incidentId === cleanIncident.incidentId,
        );
        if (!isDuplicate) {
          incidents.push(cleanIncident);
          const warningCount = incidents.length;
          const disqualified = warningCount >= 3;
          const nextStatus: SessionLifecycleStatus = disqualified
            ? 'DISQUALIFIED'
            : session.status;
          const updates: Record<string, unknown> = {
            incidents,
            warningCount,
          };
          if (disqualified) {
            updates.status = 'DISQUALIFIED';
          }
          tx.update(ref, updates);
          return {
            accepted: true,
            duplicate: false,
            warningCount,
            sessionStatus: nextStatus,
            disqualified,
          };
        }
        return {
          accepted: true,
          duplicate: true,
          warningCount: incidents.length,
          sessionStatus: session.status,
          disqualified: incidents.length >= 3,
        };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    const isDuplicate = session.incidents.some(
      (i) => i.incidentId === cleanIncident.incidentId,
    );
    if (!isDuplicate) {
      session.incidents.push(cleanIncident);
      session.warningCount = session.incidents.length;
      if (session.warningCount >= 3) {
        session.status = 'DISQUALIFIED';
      }
    }
    return {
      accepted: true,
      duplicate: isDuplicate,
      warningCount: session.warningCount,
      sessionStatus: session.status,
      disqualified: session.warningCount >= 3,
    };
  }

  /**
   * Atomic claim untuk pembuatan Daily Quest agar 2 request paralel untuk
   * (uid, jobApplicationId, utcDateKey) menghasilkan TEPAT 1 assignment resmi.
   */
  async claimOrGetDailyQuestAssignment(
    assignmentId: string,
    skeleton: Omit<DailyQuestAssignmentRecord, 'questions'>,
    nowMs: number = Date.now(),
    leaseMs: number = 60_000,
  ): Promise<{
    outcome: 'existing' | 'claimed' | 'generating';
    assignment?: DailyQuestAssignmentRecord;
  }> {
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('dailyQuestAssignments').doc(assignmentId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (snap.exists) {
          const existing = snap.data() as DailyQuestAssignmentRecord;
          if (existing.questions && existing.questions.length > 0) {
            return { outcome: 'existing' as const, assignment: existing };
          }
          if (
            existing.generationStatus === 'GENERATING' &&
            existing.generationClaimedAtMs &&
            nowMs - existing.generationClaimedAtMs < leaseMs
          ) {
            return { outcome: 'generating' as const, assignment: existing };
          }
        }
        const claimedRecord: DailyQuestAssignmentRecord = stripUndefinedForFirestore({
          ...skeleton,
          questions: [],
          generationStatus: 'GENERATING',
          generationClaimedAtMs: nowMs,
        });
        tx.set(ref, claimedRecord, { merge: true });
        return { outcome: 'claimed' as const, assignment: claimedRecord };
      });
    }

    const existing = this.memDailyQuests.get(assignmentId);
    if (existing) {
      if (existing.questions.length > 0) {
        return { outcome: 'existing', assignment: existing };
      }
      if (
        existing.generationStatus === 'GENERATING' &&
        existing.generationClaimedAtMs &&
        nowMs - existing.generationClaimedAtMs < leaseMs
      ) {
        return { outcome: 'generating', assignment: existing };
      }
    }
    const claimedRecord: DailyQuestAssignmentRecord = stripUndefinedForFirestore({
      ...skeleton,
      questions: [],
      generationStatus: 'GENERATING',
      generationClaimedAtMs: nowMs,
    });
    this.memDailyQuests.set(assignmentId, claimedRecord);
    return { outcome: 'claimed', assignment: claimedRecord };
  }

  async getDailyQuestAssignment(
    key: string,
  ): Promise<DailyQuestAssignmentRecord | null> {
    const db = await this.getDb();
    if (db) {
      const snap = await db.collection('dailyQuestAssignments').doc(key).get();
      if (snap.exists) {
        const data = snap.data() as DailyQuestAssignmentRecord;
        this.memDailyQuests.set(key, data);
        return data;
      }
      return null;
    }
    return this.memDailyQuests.get(key) ?? null;
  }

  async saveDailyQuestAssignment(
    assignment: DailyQuestAssignmentRecord,
  ): Promise<{ persisted: boolean }> {
    const clean = stripUndefinedForFirestore({
      ...assignment,
      generationStatus: assignment.questions.length > 0 ? 'READY' : assignment.generationStatus,
    });
    this.memDailyQuests.set(clean.id, clean);
    const db = await this.getDb();
    if (!db) return { persisted: false };
    await db
      .collection('dailyQuestAssignments')
      .doc(clean.id)
      .set(clean, { merge: true });
    return { persisted: true };
  }

  async getReviewH1(key: string): Promise<ReviewH1CacheRecord | null> {
    const db = await this.getDb();
    if (db) {
      const snap = await db.collection('reviewH1Cache').doc(key).get();
      if (snap.exists) {
        const data = snap.data() as ReviewH1CacheRecord;
        this.memReviewH1.set(key, data);
        return data;
      }
      return null;
    }
    return this.memReviewH1.get(key) ?? null;
  }

  async saveReviewH1(record: ReviewH1CacheRecord): Promise<{ persisted: boolean }> {
    const clean = stripUndefinedForFirestore(record);
    this.memReviewH1.set(clean.id, clean);
    const db = await this.getDb();
    if (!db) return { persisted: false };
    await db.collection('reviewH1Cache').doc(clean.id).set(clean, { merge: true });
    return { persisted: true };
  }

  /**
   * P0-03 / SEC-007: Evaluasi status proctoring resmi pada saat group-start, group-submit,
   * recovery, atau grading. Memeriksa keseluruhan siklus hidup sesi — heartbeat telat TIDAK
   * dapat menghapus celah pengawasan historis (`monitoringGapDetected`).
   */
  evaluateSessionProctoringStatus(
    session: PersistedAssessmentSession,
    nowMs: number = Date.now(),
  ): 'PENDING' | 'MONITORED' | 'DEGRADED' | 'UNVERIFIABLE' {
    const GRACE_MS = 90_000;
    const count = session.heartbeatCount ?? (session.lastHeartbeatSeq ? 1 : 0);
    if (count <= 0 || !session.lastHeartbeatAtMs) {
      return 'UNVERIFIABLE';
    }
    if (session.proctoringStatus === 'UNVERIFIABLE') {
      return 'UNVERIFIABLE';
    }
    if (session.monitoringGapDetected === true) {
      return 'DEGRADED';
    }
    if (nowMs - session.lastHeartbeatAtMs > GRACE_MS) {
      return 'DEGRADED';
    }
    return session.proctoringStatus ?? 'MONITORED';
  }

  /**
   * P0-03 / SEC-007: Heartbeat pengawasan kamera berkala dengan:
   * - Satu ambang grace period konsisten (`GRACE_MS = 90_000` ms)
   * - Validasi lifecycle sesi (tolak heartbeat pada sesi terminal)
   * - Pengecekan cakupan SEBELUM heartbeat pertama (dari mulai ujian/kelompok)
   * - Deteksi celah historis permanen (`monitoringGapDetected`) yang tidak dapat dihapus heartbeat telat.
   */
  async recordProctoringHeartbeat(
    sessionId: string,
    params: {
      sequenceNumber: number;
      cameraReady: boolean;
      faceCount: number;
      nowMs?: number;
    },
  ): Promise<{
    accepted: boolean;
    reason?: string;
    proctoringStatus: 'PENDING' | 'MONITORED' | 'DEGRADED' | 'UNVERIFIABLE';
    heartbeatCount: number;
    monitoringGapDetected: boolean;
    serverNowMs: number;
  } | null> {
    const nowMs = params.nowMs ?? Date.now();
    const GRACE_MS = 90_000;
    const TERMINAL_STATES = new Set(['GRADED', 'DISQUALIFIED', 'EXPIRED']);
    const computeNext = (
      session: PersistedAssessmentSession,
      cameraReady: boolean,
    ): {
      status: 'MONITORED' | 'DEGRADED' | 'UNVERIFIABLE';
      gapDetected: boolean;
      maxGapMs: number;
    } => {
      const baselineStartMs =
        session.startedAtMs ??
        session.groups?.easy?.startedAtMs ??
        session.createdAtMs;
      const gap = session.lastHeartbeatAtMs
        ? Math.max(0, nowMs - session.lastHeartbeatAtMs)
        : Math.max(0, nowMs - baselineStartMs);
      const maxGapMs = Math.max(session.maxHeartbeatGapMs ?? 0, gap);
      const gapDetected = session.monitoringGapDetected === true || gap > GRACE_MS;
      if (!cameraReady || session.proctoringStatus === 'UNVERIFIABLE') {
        return { status: 'UNVERIFIABLE', gapDetected, maxGapMs };
      }
      if (gapDetected) {
        return { status: 'DEGRADED', gapDetected: true, maxGapMs };
      }
      return { status: 'MONITORED', gapDetected: false, maxGapMs };
    };

    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return null;
        const session = snap.data() as PersistedAssessmentSession;
        const prevSeq = session.lastHeartbeatSeq ?? 0;
        const prevCount = session.heartbeatCount ?? 0;
        if (TERMINAL_STATES.has(session.status)) {
          return {
            accepted: false,
            reason: 'session_terminal',
            proctoringStatus: session.proctoringStatus ?? 'UNVERIFIABLE',
            heartbeatCount: prevCount,
            monitoringGapDetected: session.monitoringGapDetected === true,
            serverNowMs: nowMs,
          };
        }
        if (params.sequenceNumber <= prevSeq) {
          return {
            accepted: false,
            reason: 'stale_sequence',
            proctoringStatus: session.proctoringStatus ?? 'PENDING',
            heartbeatCount: prevCount,
            monitoringGapDetected: session.monitoringGapDetected === true,
            serverNowMs: nowMs,
          };
        }
        const next = computeNext(session, params.cameraReady);
        const nextCount = prevCount + 1;
        tx.update(ref, {
          lastHeartbeatAtMs: nowMs,
          lastHeartbeatSeq: params.sequenceNumber,
          heartbeatCount: nextCount,
          monitoringGapDetected: next.gapDetected,
          maxHeartbeatGapMs: next.maxGapMs,
          proctoringStatus: next.status,
        });
        return {
          accepted: true,
          proctoringStatus: next.status,
          heartbeatCount: nextCount,
          monitoringGapDetected: next.gapDetected,
          serverNowMs: nowMs,
        };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    const prevSeq = session.lastHeartbeatSeq ?? 0;
    const prevCount = session.heartbeatCount ?? 0;
    if (TERMINAL_STATES.has(session.status)) {
      return {
        accepted: false,
        reason: 'session_terminal',
        proctoringStatus: session.proctoringStatus ?? 'UNVERIFIABLE',
        heartbeatCount: prevCount,
        monitoringGapDetected: session.monitoringGapDetected === true,
        serverNowMs: nowMs,
      };
    }
    if (params.sequenceNumber <= prevSeq) {
      return {
        accepted: false,
        reason: 'stale_sequence',
        proctoringStatus: session.proctoringStatus ?? 'PENDING',
        heartbeatCount: prevCount,
        monitoringGapDetected: session.monitoringGapDetected === true,
        serverNowMs: nowMs,
      };
    }
    const next = computeNext(session, params.cameraReady);
    const nextCount = prevCount + 1;
    session.lastHeartbeatAtMs = nowMs;
    session.lastHeartbeatSeq = params.sequenceNumber;
    session.heartbeatCount = nextCount;
    session.monitoringGapDetected = next.gapDetected;
    session.maxHeartbeatGapMs = next.maxGapMs;
    session.proctoringStatus = next.status;
    return {
      accepted: true,
      proctoringStatus: next.status,
      heartbeatCount: nextCount,
      monitoringGapDetected: next.gapDetected,
      serverNowMs: nowMs,
    };
  }

  /**
   * SEC-013: Memastikan questionId yang dilaporkan benar-benar berasal dari
   * sesi asesmen atau Daily Quest milik pengguna terautentikasi.
   */
  async verifyUserOwnsQuestion(
    uid: string,
    questionId: string,
  ): Promise<boolean> {
    if (!uid || uid === 'anonymous' || !questionId) return false;
    const db = await this.getDb();
    if (db) {
      const sessSnap = await db
        .collection('assessmentSessions')
        .where('userId', '==', uid)
        .limit(50)
        .get();
      for (const doc of sessSnap.docs) {
        const qs = (doc.data()?.questions ?? []) as Array<{ id?: string }>;
        if (qs.some((q) => q.id === questionId)) return true;
      }
      const dqSnap = await db
        .collection('dailyQuestAssignments')
        .where('userId', '==', uid)
        .limit(50)
        .get();
      for (const doc of dqSnap.docs) {
        const qs = (doc.data()?.questions ?? []) as Array<{ id?: string }>;
        if (qs.some((q) => q.id === questionId)) return true;
      }
      return false;
    }
    for (const s of this.memSessions.values()) {
      if (s.userId === uid && s.questions.some((q) => q.id === questionId)) {
        return true;
      }
    }
    for (const dq of this.memDailyQuests.values()) {
      if (dq.userId === uid && dq.questions.some((q) => q.id === questionId)) {
        return true;
      }
    }
    return false;
  }

  /**
   * SEC-016: Atomic claim evaluasi Daily Quest untuk mencegah race condition ganda.
   */
  async claimDailyQuestEvaluation(
    assignmentId: string,
    uid: string,
    nowMs: number = Date.now(),
  ): Promise<{
    outcome: 'claimed' | 'already_evaluated' | 'already_processing' | 'not_found' | 'forbidden';
    assignment?: DailyQuestAssignmentRecord;
    claimId?: string;
  }> {
    const claimId = crypto.randomUUID();
    const STALE_MS = 90_000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('dailyQuestAssignments').doc(assignmentId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { outcome: 'not_found' };
        const rec = snap.data() as DailyQuestAssignmentRecord;
        if (rec.userId !== uid) return { outcome: 'forbidden' };
        if (rec.evaluation?.evaluationStatus === 'EVALUATED') {
          return { outcome: 'already_evaluated', assignment: rec };
        }
        if (
          rec.evaluationClaimedAtMs &&
          nowMs - rec.evaluationClaimedAtMs < STALE_MS
        ) {
          return { outcome: 'already_processing', assignment: rec };
        }
        tx.update(ref, {
          evaluationClaimedAtMs: nowMs,
          evaluationClaimId: claimId,
        });
        return { outcome: 'claimed', assignment: rec, claimId };
      });
    }
    const rec = this.memDailyQuests.get(assignmentId);
    if (!rec) return { outcome: 'not_found' };
    if (rec.userId !== uid) return { outcome: 'forbidden' };
    if (rec.evaluation?.evaluationStatus === 'EVALUATED') {
      return { outcome: 'already_evaluated', assignment: rec };
    }
    if (rec.evaluationClaimedAtMs && nowMs - rec.evaluationClaimedAtMs < STALE_MS) {
      return { outcome: 'already_processing', assignment: rec };
    }
    rec.evaluationClaimedAtMs = nowMs;
    rec.evaluationClaimId = claimId;
    return { outcome: 'claimed', assignment: rec, claimId };
  }

  async releaseDailyQuestEvaluationClaim(
    assignmentId: string,
    claimId: string,
  ): Promise<void> {
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('dailyQuestAssignments').doc(assignmentId);
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return;
        const rec = snap.data() as DailyQuestAssignmentRecord;
        if (rec.evaluationClaimId === claimId) {
          tx.update(ref, { evaluationClaimedAtMs: 0, evaluationClaimId: '' });
        }
      });
      return;
    }
    const rec = this.memDailyQuests.get(assignmentId);
    if (rec && rec.evaluationClaimId === claimId) {
      rec.evaluationClaimedAtMs = 0;
      rec.evaluationClaimId = '';
    }
  }

  /**
   * SEC-013: Pelaporan soal terisolasi per (uid, questionId) sehingga satu user
   * tidak bisa menimpa laporan user lain, dengan proteksi duplikat.
   */
  async saveQuestionReport(
    uid: string,
    questionId: string,
    reason: string,
  ): Promise<{ saved: boolean; duplicate: boolean }> {
    const docId = safeDocId(`qrep:${uid}:${questionId}`);
    const record = stripUndefinedForFirestore({
      uid,
      questionId,
      reason: reason.slice(0, 500),
      reportedAtMs: Date.now(),
    });
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('questionReports').doc(docId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (snap.exists) return { saved: true, duplicate: true };
        tx.set(ref, record);
        return { saved: true, duplicate: false };
      });
    }
    if (this.memReports.has(docId)) {
      return { saved: true, duplicate: true };
    }
    this.memReports.set(docId, {
      questionId,
      reason: record.reason,
      reportedAtMs: record.reportedAtMs,
    });
    return { saved: true, duplicate: false };
  }

  // =========================================================================
  // DURABLE OTP, RATE LIMIT, & QUESTION BANK (Lintas Instance Serverless)
  // =========================================================================

  async checkAndIncrementOtpRateLimit(
    rateKey: string,
    nowMs: number,
    cooldownMs: number,
    maxResends: number,
    windowMs: number = 15 * 60 * 1000,
  ): Promise<{ allowed: boolean; waitSeconds?: number; limitReached?: boolean }> {
    const docId = safeDocId(`otp_rate:${rateKey}`);
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('otpRateLimits').doc(docId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const existing = snap.exists
          ? (snap.data() as { lastSentAt: number; count: number })
          : null;
        if (existing) {
          const elapsed = nowMs - existing.lastSentAt;
          if (elapsed < cooldownMs) {
            return {
              allowed: false,
              waitSeconds: Math.ceil((cooldownMs - elapsed) / 1000),
            };
          }
          if (existing.count >= maxResends && elapsed < windowMs) {
            return { allowed: false, limitReached: true };
          }
        }
        const nextCount =
          existing && nowMs - existing.lastSentAt < windowMs
            ? existing.count + 1
            : 1;
        tx.set(ref, { lastSentAt: nowMs, count: nextCount }, { merge: true });
        return { allowed: true };
      });
    }

    const existing = this.memOtpRateLimits.get(rateKey);
    if (existing) {
      const elapsed = nowMs - existing.lastSentAt;
      if (elapsed < cooldownMs) {
        return {
          allowed: false,
          waitSeconds: Math.ceil((cooldownMs - elapsed) / 1000),
        };
      }
      if (existing.count >= maxResends && elapsed < windowMs) {
        return { allowed: false, limitReached: true };
      }
    }
    const nextCount =
      existing && nowMs - existing.lastSentAt < windowMs ? existing.count + 1 : 1;
    this.memOtpRateLimits.set(rateKey, { lastSentAt: nowMs, count: nextCount });
    return { allowed: true };
  }

  /**
   * SEC-001: Membatalkan challenge OTP lama yang belum terpakai untuk pasangan (target, purpose)
   * ketika kode OTP baru diterbitkan.
   */
  async invalidatePriorOtpChallenges(
    target: string,
    purpose: 'register' | 'forgot_password',
  ): Promise<void> {
    const normTarget = target.trim().toLowerCase();
    for (const [k, rec] of this.memOtpChallenges.entries()) {
      if (rec.target === normTarget && rec.purpose === purpose && !rec.consumed) {
        rec.consumed = true;
        this.memOtpChallenges.set(k, rec);
      }
    }
    const db = await this.getDb();
    if (!db) return;
    const snap = await db
      .collection('otpChallenges')
      .where('target', '==', normTarget)
      .where('purpose', '==', purpose)
      .where('consumed', '==', false)
      .limit(20)
      .get();
    if (snap.empty) return;
    const batch = db.batch();
    for (const doc of snap.docs) {
      batch.update(doc.ref, { consumed: true });
    }
    await batch.commit();
  }

  async saveOtpChallenge(challenge: DurableOtpChallenge): Promise<void> {
    const docId = safeDocId(`otp:${challenge.challengeId}`);
    const clean = stripUndefinedForFirestore(challenge);
    this.memOtpChallenges.set(docId, clean);
    const db = await this.getDb();
    if (!db) return;
    await db.collection('otpChallenges').doc(docId).set(clean);
  }

  /**
   * SEC-001: Verifikasi & konsumsi atomik OTP challenge opaque (server-only):
   * - Wajib cocok target email & purpose (menolak cross-purpose replay)
   * - Menggunakan keyed HMAC + timingSafeEqual
   * - Tidak pernah memulihkan hash/salt dari token klien
   */
  async verifyAndConsumeOtpChallenge(
    challengeId: string,
    candidateCode: string,
    hmacFn: (code: string, salt: string) => string,
    expected?: { target?: string; purpose?: 'register' | 'forgot_password' },
  ): Promise<{
    status:
      | 'verified'
      | 'invalid'
      | 'expired'
      | 'locked'
      | 'not_found'
      | 'already_used'
      | 'mismatch';
    remainingAttempts: number;
    target?: string;
    purpose?: 'register' | 'forgot_password';
  }> {
    const docId = safeDocId(`otp:${challengeId}`);
    const nowMs = Date.now();
    const constantTimeEqual = (a: string, b: string): boolean => {
      const bufA = Buffer.from(a, 'utf8');
      const bufB = Buffer.from(b, 'utf8');
      if (bufA.length !== bufB.length) return false;
      return crypto.timingSafeEqual(bufA, bufB);
    };

    const matchesExpected = (record: DurableOtpChallenge): boolean => {
      if (
        expected?.target &&
        record.target !== expected.target.trim().toLowerCase()
      ) {
        return false;
      }
      if (expected?.purpose && record.purpose !== expected.purpose) {
        return false;
      }
      return true;
    };

    const db = await this.getDb();
    if (db) {
      const ref = db.collection('otpChallenges').doc(docId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) {
          return { status: 'not_found' as const, remainingAttempts: 0 };
        }
        const record = snap.data() as DurableOtpChallenge;
        if (!matchesExpected(record)) {
          return { status: 'mismatch' as const, remainingAttempts: 0 };
        }
        if (record.consumed) {
          return { status: 'already_used' as const, remainingAttempts: 0 };
        }
        if (nowMs > record.expiresAt) {
          tx.set(ref, { ...record, consumed: true }, { merge: true });
          return { status: 'expired' as const, remainingAttempts: 0 };
        }
        if (record.remainingAttempts <= 0) {
          return { status: 'locked' as const, remainingAttempts: 0 };
        }
        const candHash = hmacFn(candidateCode.trim(), record.salt);
        if (constantTimeEqual(candHash, record.codeHash)) {
          tx.set(ref, { ...record, consumed: true }, { merge: true });
          return {
            status: 'verified' as const,
            remainingAttempts: record.remainingAttempts,
            target: record.target,
            purpose: record.purpose,
          };
        }
        const nextRem = record.remainingAttempts - 1;
        tx.set(
          ref,
          { ...record, remainingAttempts: nextRem, consumed: nextRem <= 0 },
          { merge: true },
        );
        return {
          status: nextRem <= 0 ? ('locked' as const) : ('invalid' as const),
          remainingAttempts: nextRem,
        };
      });
    }

    const record = this.memOtpChallenges.get(docId) ?? null;
    if (!record) return { status: 'not_found', remainingAttempts: 0 };
    if (!matchesExpected(record)) {
      return { status: 'mismatch', remainingAttempts: 0 };
    }
    if (record.consumed) return { status: 'already_used', remainingAttempts: 0 };
    if (nowMs > record.expiresAt) {
      record.consumed = true;
      return { status: 'expired', remainingAttempts: 0 };
    }
    if (record.remainingAttempts <= 0) {
      return { status: 'locked', remainingAttempts: 0 };
    }
    const candHash = hmacFn(candidateCode.trim(), record.salt);
    if (constantTimeEqual(candHash, record.codeHash)) {
      record.consumed = true;
      return {
        status: 'verified',
        remainingAttempts: record.remainingAttempts,
        target: record.target,
        purpose: record.purpose,
      };
    }
    record.remainingAttempts -= 1;
    if (record.remainingAttempts <= 0) {
      record.consumed = true;
      return { status: 'locked', remainingAttempts: 0 };
    }
    return { status: 'invalid', remainingAttempts: record.remainingAttempts };
  }

  async saveVerificationProof(proof: OtpVerificationProofRecord): Promise<void> {
    const docId = safeDocId(`otp_proof:${proof.proofId}`);
    const clean = stripUndefinedForFirestore(proof);
    this.memOtpProofs.set(docId, clean);
    const db = await this.getDb();
    if (!db) return;
    await db.collection('otpVerificationProofs').doc(docId).set(clean);
  }

  async consumeVerificationProof(
    proofId: string,
    expectedEmail: string,
    expectedPurpose: 'register' | 'forgot_password',
  ): Promise<boolean> {
    const docId = safeDocId(`otp_proof:${proofId}`);
    const normEmail = expectedEmail.trim().toLowerCase();
    const nowMs = Date.now();
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('otpVerificationProofs').doc(docId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return false;
        const p = snap.data() as OtpVerificationProofRecord;
        if (
          p.consumed ||
          nowMs > p.expiresAtMs ||
          p.email !== normEmail ||
          p.purpose !== expectedPurpose
        ) {
          return false;
        }
        tx.update(ref, { consumed: true });
        return true;
      });
    }
    const p = this.memOtpProofs.get(docId);
    if (
      !p ||
      p.consumed ||
      nowMs > p.expiresAtMs ||
      p.email !== normEmail ||
      p.purpose !== expectedPurpose
    ) {
      return false;
    }
    p.consumed = true;
    return true;
  }

  async claimRegistrationProof(proofId: string, email: string, uid: string): Promise<boolean> {
    const docId = safeDocId(`otp_proof:${proofId}`);
    const nowMs = Date.now();
    const normEmail = email.trim().toLowerCase();
    const canRetry = (p: OtpVerificationProofRecord) =>
      p.email === normEmail && p.purpose === 'register' && p.consumed &&
      p.registrationUid === uid && typeof p.registrationClaimedAtMs === 'number' &&
      nowMs - p.registrationClaimedAtMs <= 15 * 60_000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('otpVerificationProofs').doc(docId);
      return db.runTransaction(async tx => {
        const snap = await tx.get(ref);
        if (!snap.exists) return false;
        const p = snap.data() as OtpVerificationProofRecord;
        if (canRetry(p)) return true;
        if (p.consumed || p.email !== normEmail || p.purpose !== 'register' ||
            nowMs > p.expiresAtMs) return false;
        tx.update(ref, { consumed: true, registrationUid: uid, registrationClaimedAtMs: nowMs });
        return true;
      });
    }
    const p = this.memOtpProofs.get(docId);
    if (!p) return false;
    if (canRetry(p)) return true;
    if (p.consumed || p.email !== normEmail || p.purpose !== 'register' ||
        nowMs > p.expiresAtMs) return false;
    p.consumed = true;
    p.registrationUid = uid;
    p.registrationClaimedAtMs = nowMs;
    return true;
  }

  async markEmailVerifiedAdmin(uid: string): Promise<boolean> {
    const db = await this.getDb();
    if (!db) return false;
    try {
      const authMod = await import('firebase-admin/auth');
      await authMod.getAuth().updateUser(uid, { emailVerified: true });
      await db.collection('users').doc(uid).set({ emailVerifiedByVeruji: true }, { merge: true });
      return true;
    } catch {
      return false;
    }
  }

  async checkAndIncrementAttemptRateLimit(
    rateKey: string,
    nowMs: number,
    windowMs: number,
    maxPerWindow: number,
  ): Promise<{ allowed: boolean; count: number }> {
    const docId = safeDocId(`attempt_rate:${rateKey}`);
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('attemptLimits').doc(docId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const entry = snap.exists
          ? (snap.data() as { windowStart: number; count: number })
          : null;
        if (entry && nowMs - entry.windowStart < windowMs) {
          if (entry.count >= maxPerWindow) {
            return { allowed: false, count: entry.count };
          }
          const next = { windowStart: entry.windowStart, count: entry.count + 1 };
          tx.set(ref, next);
          return { allowed: true, count: next.count };
        }
        tx.set(ref, { windowStart: nowMs, count: 1 });
        return { allowed: true, count: 1 };
      });
    }

    const entry = this.memAttemptLimits.get(rateKey);
    if (entry && nowMs - entry.windowStart < windowMs) {
      if (entry.count >= maxPerWindow) {
        return { allowed: false, count: entry.count };
      }
      entry.count += 1;
      return { allowed: true, count: entry.count };
    }
    this.memAttemptLimits.set(rateKey, { windowStart: nowMs, count: 1 });
    return { allowed: true, count: 1 };
  }

  async getQuestionBankBucket(
    bucketKey: string,
  ): Promise<Array<Omit<StoredQuestion, 'id'>>> {
    const docId = safeDocId(`qbank:${bucketKey}`);
    const db = await this.getDb();
    if (db) {
      const snap = await db.collection('questionBank').doc(docId).get();
      if (snap.exists) {
        const data = snap.data() as { questions?: Array<Omit<StoredQuestion, 'id'>> };
        const list = Array.isArray(data.questions) ? data.questions : [];
        this.memQuestionBank.set(bucketKey, list);
        return list;
      }
    }
    return this.memQuestionBank.get(bucketKey) ?? [];
  }

  async saveQuestionBankBucket(
    bucketKey: string,
    questions: Array<Omit<StoredQuestion, 'id'>>,
  ): Promise<void> {
    const clean = stripUndefinedForFirestore(questions);
    this.memQuestionBank.set(bucketKey, clean);
    const db = await this.getDb();
    if (!db) return;
    const docId = safeDocId(`qbank:${bucketKey}`);
    await db
      .collection('questionBank')
      .doc(docId)
      .set({ bucketKey, questions: clean, updatedAtMs: Date.now() }, { merge: true });
  }

  async getUserSeenPrompts(userScopeKey: string): Promise<string[]> {
    const docId = safeDocId(`qhist:${userScopeKey}`);
    const db = await this.getDb();
    if (db) {
      const snap = await db.collection('userQuestionHistory').doc(docId).get();
      if (snap.exists) {
        const data = snap.data() as { prompts?: string[] };
        const list = Array.isArray(data.prompts) ? data.prompts : [];
        this.memUserQuestionFingerprints.set(userScopeKey, list);
        return list;
      }
    }
    return this.memUserQuestionFingerprints.get(userScopeKey) ?? [];
  }

  async appendUserSeenPrompts(
    userScopeKey: string,
    newPrompts: string[],
  ): Promise<void> {
    const existing = await this.getUserSeenPrompts(userScopeKey);
    const merged = [...existing];
    for (const p of newPrompts) {
      const cleaned = p.trim();
      if (cleaned && !merged.includes(cleaned)) {
        merged.push(cleaned);
      }
    }
    const capped = merged.length > 120 ? merged.slice(merged.length - 120) : merged;
    this.memUserQuestionFingerprints.set(userScopeKey, capped);
    const db = await this.getDb();
    if (!db) return;
    const docId = safeDocId(`qhist:${userScopeKey}`);
    await db
      .collection('userQuestionHistory')
      .doc(docId)
      .set({ scopeKey: userScopeKey, prompts: capped, updatedAtMs: Date.now() }, { merge: true });
  }

  /**
   * Memeriksa duplikasi biometrik wajah lintas akun di server (Admin SDK)
   * sehingga klien TIDAK perlu membaca koleksi `face_registry` milik pengguna lain.
   */
  async checkFaceDuplicateServerSide(
    excludeUid: string,
    candidate: {
      eyeDistToFaceWidth: number;
      noseToEyesRatio: number;
      mouthWidthToEyeDist: number;
      faceAspectRatio: number;
      mouthToNoseRatio: number;
    },
    threshold: number = 0.12,
  ): Promise<{ duplicate: boolean; checkedCount: number }> {
    const db = await this.getDb();
    if (!db) return { duplicate: false, checkedCount: 0 };
    const snap = await db.collection('face_registry').limit(300).get();
    let checked = 0;
    for (const doc of snap.docs) {
      if (doc.id === excludeUid) continue;
      const sig = doc.data()?.signature;
      if (!sig || typeof sig !== 'object') continue;
      checked += 1;
      const d1 = candidate.eyeDistToFaceWidth - Number(sig.eyeDistToFaceWidth ?? 0.42);
      const d2 = candidate.noseToEyesRatio - Number(sig.noseToEyesRatio ?? 0.32);
      const d3 = candidate.mouthWidthToEyeDist - Number(sig.mouthWidthToEyeDist ?? 0.82);
      const d4 = candidate.faceAspectRatio - Number(sig.faceAspectRatio ?? 0.85);
      const d5 = candidate.mouthToNoseRatio - Number(sig.mouthToNoseRatio ?? 0.26);
      const dist = Math.sqrt(d1 * d1 + d2 * d2 + d3 * d3 + d4 * d4 + d5 * d5);
      if (dist <= threshold) {
        return { duplicate: true, checkedCount: checked };
      }
    }
    return { duplicate: false, checkedCount: checked };
  }

  private readonly memEnrollmentSessions = new Map<
    string,
    { uid: string; expiresAtMs: number; consumed: boolean }
  >();

  /**
   * SEC-006: Menerbitkan sesi pendaftaran biometrik jangka pendek (5 menit, sekali pakai).
   */
  async createBiometricEnrollmentSession(
    uid: string,
    nowMs: number = Date.now(),
  ): Promise<{ enrollmentSessionId: string; expiresAtMs: number }> {
    const enrollmentSessionId = crypto.randomUUID();
    const expiresAtMs = nowMs + 5 * 60 * 1000;
    const record = { uid, expiresAtMs, consumed: false };
    this.memEnrollmentSessions.set(enrollmentSessionId, record);
    const db = await this.getDb();
    if (db) {
      await db
        .collection('biometricEnrollmentSessions')
        .doc(enrollmentSessionId)
        .set(record);
    }
    return { enrollmentSessionId, expiresAtMs };
  }

  /**
   * P0-01 / SEC-006: Pendaftaran biometrik wajah terotorisasi di server (Admin SDK):
   * - WAJIB menyertakan `enrollmentSessionId` sekali pakai yang terikat UID & belum kedaluwarsa.
   * - Serialisasi konkurensi atomik melalui dokumen lock bucket (`face_bucket_locks/{bucketKey}`)
   *   pada seluruh 27 bucket tetangga 3D di dalam transaksi Firestore sehingga dua pendaftaran
   *   simultan yang awalnya tidak melihat duplikat TIDAK mungkin sama-sama berhasil commit!
   */
  async enrollFaceBiometric(
    uid: string,
    candidate: BiometricSignatureInput,
    options: {
      enrollmentSessionId: string;
      threshold?: number;
      nowMs?: number;
    },
  ): Promise<{
    enrolled: boolean;
    duplicate: boolean;
    persisted: boolean;
    reason?: string;
  }> {
    const threshold = options.threshold ?? 0.12;
    const nowMs = options.nowMs ?? Date.now();
    const sessionId = (options.enrollmentSessionId ?? '').trim();
    if (!sessionId) {
      return {
        enrolled: false,
        duplicate: false,
        persisted: false,
        reason: 'enrollment_session_required',
      };
    }
    const distance = (a: BiometricSignatureInput, b: BiometricSignatureInput): number => {
      const d1 = a.eyeDistToFaceWidth - b.eyeDistToFaceWidth;
      const d2 = a.noseToEyesRatio - b.noseToEyesRatio;
      const d3 = a.mouthWidthToEyeDist - b.mouthWidthToEyeDist;
      const d4 = a.faceAspectRatio - b.faceAspectRatio;
      const d5 = a.mouthToNoseRatio - b.mouthToNoseRatio;
      return Math.sqrt(d1 * d1 + d2 * d2 + d3 * d3 + d4 * d4 + d5 * d5);
    };

    const bucketKey = computeBiometricBucketKey(candidate);
    const neighborKeys = computeBiometricNeighborBucketKeys(candidate).sort();
    const nowIso = new Date(nowMs).toISOString();
    const db = await this.getDb();

    if (db) {
      // 1. P0-01: Ambil seluruh kandidat V2 + V3 pada 27 bucket tetangga via `face_registry`
      //    agar catatan V2 yang memiliki `bucketKey` tetapi belum terdaftar di `face_bucket_locks`
      //    TIDAK pernah luput dari deteksi duplikat!
      const v2NeighborSnap = await db
        .collection('face_registry')
        .where('bucketKey', 'in', neighborKeys)
        .get();
      const preTxNeighborUids = new Set<string>(
        v2NeighborSnap.docs.filter((d) => d.id !== uid).map((d) => d.id),
      );

      // 2. Cek catatan legacy tanpa bucketKey secara terpaginasi penuh sebelum transaksi
      let lastDoc: FirebaseFirestore.QueryDocumentSnapshot | undefined;
      while (true) {
        let q = db.collection('face_registry').orderBy('__name__').limit(250);
        if (lastDoc) q = q.startAfter(lastDoc);
        const page = await q.get();
        if (page.empty) break;
        for (const doc of page.docs) {
          if (doc.id === uid) continue;
          const data = doc.data();
          if (typeof data?.bucketKey === 'string' && data.bucketKey.includes(':')) {
            continue;
          }
          const sig = data?.signature as BiometricSignatureInput | undefined;
          if (sig && distance(candidate, sig) <= threshold) {
            return { enrolled: false, duplicate: true, persisted: false };
          }
        }
        if (page.size < 250) break;
        lastDoc = page.docs[page.docs.length - 1];
      }

      const faceRef = db.collection('face_registry').doc(uid);
      const userRef = db.collection('users').doc(uid);
      const sessRef = db.collection('biometricEnrollmentSessions').doc(sessionId);
      const lockRefs = neighborKeys.map((k) =>
        db.collection('face_bucket_locks').doc(k),
      );
      const ownLockRef = db.collection('face_bucket_locks').doc(bucketKey);

      return db.runTransaction(async (tx) => {
        const sSnap = await tx.get(sessRef);
        if (!sSnap.exists) {
          return {
            enrolled: false,
            duplicate: false,
            persisted: false,
            reason: 'enrollment_session_invalid',
          };
        }
        const sData = sSnap.data() as {
          uid: string;
          expiresAtMs: number;
          consumed: boolean;
        };
        if (sData.uid !== uid || sData.consumed || nowMs > sData.expiresAtMs) {
          return {
            enrolled: false,
            duplicate: false,
            persisted: false,
            reason: 'enrollment_session_expired_or_used',
          };
        }

        // Baca seluruh 27 dokumen lock bucket secara deterministik di dalam transaksi
        // dan gabungkan dengan kandidat V2 dari query `face_registry` agar 100% duplikat
        // (legacy, V2, V3, maupun paralel) terdeteksi atomik!
        const candidateUids = new Set<string>(preTxNeighborUids);
        const ownLockSnap = await tx.get(ownLockRef);
        const ownLockUids = Array.isArray(ownLockSnap.data()?.uids)
          ? ([...(ownLockSnap.data()!.uids as string[])] as string[])
          : [];
        for (const ref of lockRefs) {
          const snap = await tx.get(ref);
          const uids = snap.exists ? snap.data()?.uids : null;
          if (Array.isArray(uids)) {
            for (const otherUid of uids) {
              if (typeof otherUid === 'string' && otherUid !== uid) {
                candidateUids.add(otherUid);
              }
            }
          }
        }

        for (const otherUid of candidateUids) {
          const fSnap = await tx.get(db.collection('face_registry').doc(otherUid));
          if (!fSnap.exists) continue;
          const sig = fSnap.data()?.signature as BiometricSignatureInput | undefined;
          if (sig && distance(candidate, sig) <= threshold) {
            return { enrolled: false, duplicate: true, persisted: false };
          }
        }

        // Backfill idempoten keanggotaan lock bucket untuk akun ini
        if (!ownLockUids.includes(uid)) {
          ownLockUids.push(uid);
        }
        tx.update(sessRef, { consumed: true, consumedAtMs: nowMs });
        tx.set(
          ownLockRef,
          { bucketKey, uids: ownLockUids, updatedAt: nowIso },
          { merge: true },
        );
        tx.set(
          faceRef,
          stripUndefinedForFirestore({
            uid,
            bucketKey,
            signature: candidate,
            updatedAt: nowIso,
          }),
          { merge: true },
        );
        tx.set(
          userRef,
          stripUndefinedForFirestore({
            faceRegistered: true,
            updatedAt: nowIso,
          }),
          { merge: true },
        );
        return { enrolled: true, duplicate: false, persisted: true };
      });
    }

    const sData = this.memEnrollmentSessions.get(sessionId);
    if (!sData || sData.uid !== uid || sData.consumed || nowMs > sData.expiresAtMs) {
      return {
        enrolled: false,
        duplicate: false,
        persisted: false,
        reason: 'enrollment_session_expired_or_used',
      };
    }
    for (const [otherUid, entry] of this.memFaceRegistry.entries()) {
      if (otherUid !== uid && distance(candidate, entry.signature) <= threshold) {
        return { enrolled: false, duplicate: true, persisted: false };
      }
    }
    sData.consumed = true;
    this.memFaceRegistry.set(uid, { uid, signature: candidate });
    return { enrolled: true, duplicate: false, persisted: false };
  }

  private readonly memTrackState = new Map<
    string,
    {
      selectedTrack: string | null;
      isTrackLocked: boolean;
      trackProgress: Record<
        string,
        {
          bestScores: Record<string, number>;
          unlockedLevel: number;
          completedChapterCount: number;
          progressPercent: number;
        }
      >;
    }
  >();

  /**
   * P0-02 / SEC-004: Pemilihan & pergantian bidang karier resmi di server.
   * Menegakkan aturan produk: pergantian bidang HANYA diizinkan pada progres 0% atau 100%,
   * dan tidak pernah mentransfer skor antarbidang.
   */
  async selectCareerTrack(
    uid: string,
    targetTrack: string,
    lockTrack: boolean = true,
  ): Promise<{
    ok: boolean;
    selectedTrack?: string;
    isTrackLocked?: boolean;
    reason?: string;
    error?: string;
  }> {
    const ALLOWED_TRACKS = new Set(['frontend', 'backend', 'mobile', 'uiux']);
    const normalizedTrack = String(targetTrack || '').trim().toLowerCase();
    if (!ALLOWED_TRACKS.has(normalizedTrack)) {
      return {
        ok: false,
        reason: 'invalid_track',
        error: 'Bidang karier tidak valid. Pilih Frontend, Backend, Mobile, atau UI/UX.',
      };
    }
    const nowIso = new Date().toISOString();
    const db = await this.getDb();

    if (db) {
      const userRef = db.collection('users').doc(uid);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(userRef);
        const data = snap.exists ? (snap.data() ?? {}) : {};
        const currentTrack = (data.selectedTrack as string | undefined) ?? null;
        const rawProgress = {
          ...((data.trackProgress ?? {}) as Record<
            string,
            {
              bestScores?: Record<string, number>;
              unlockedLevel?: number;
              completedChapterCount?: number;
              progressPercent?: number;
            }
          >),
        };

        // P0-02: Migrasi aman & atomik dari legacy `bestScores` ke `trackProgress[currentTrack]`
        // SEBELUM perpindahan bidang, tanpa pernah menimpa `trackProgress` yang sudah ada.
        if (
          currentTrack &&
          !rawProgress[currentTrack] &&
          data.legacyTrackMigrated !== true &&
          data.bestScores &&
          typeof data.bestScores === 'object' &&
          Object.keys(data.bestScores as Record<string, unknown>).length > 0
        ) {
          const legacyScores = data.bestScores as Record<string, number>;
          const legacyComp = Object.values(legacyScores).filter(
            (s) => typeof s === 'number' && s >= 85,
          ).length;
          rawProgress[currentTrack] = {
            bestScores: legacyScores,
            unlockedLevel: Math.max(
              1,
              Math.min(10, Number(data.unlockedLevel ?? legacyComp + 1)),
            ),
            completedChapterCount: legacyComp,
            progressPercent: Math.round((legacyComp / 10) * 100),
          };
        }

        if (currentTrack && currentTrack !== normalizedTrack) {
          const curEntry = rawProgress[currentTrack];
          const curScores = (curEntry?.bestScores ?? {}) as Record<string, number>;
          const completed = Object.values(curScores).filter(
            (s) => typeof s === 'number' && s >= 85,
          ).length;
          if ((completed === 0 && data.isTrackLocked === true) ||
              (completed > 0 && completed < 10)) {
            return {
              ok: false,
              reason: 'track_switch_forbidden',
              error: `Pergantian bidang hanya diizinkan pada progres 0% atau 100% (progres bidang saat ini: ${completed * 10}%).`,
            };
          }
        }

        // P0-02: Klien TIDAK BOLEH membuka kunci (`isTrackLocked = false`) bidang yang sudah terkunci.
        const nextLocked = currentTrack === normalizedTrack
          ? data.isTrackLocked === true || lockTrack
          : lockTrack;
        const targetEntry = rawProgress[normalizedTrack];
        const targetBestScores = targetEntry?.bestScores ?? {};
        const targetUnlocked = Math.max(1, Math.min(10, Number(targetEntry?.unlockedLevel ?? 1)));

        tx.set(
          userRef,
          stripUndefinedForFirestore({
            selectedTrack: normalizedTrack,
            isTrackLocked: nextLocked,
            trackProgress: rawProgress,
            bestScores: targetBestScores,
            unlockedLevel: targetUnlocked,
            legacyTrackMigrated: true,
            updatedAt: nowIso,
          }),
          { merge: true },
        );
        return {
          ok: true,
          selectedTrack: normalizedTrack,
          isTrackLocked: nextLocked,
        };
      });
    }

    const mem = this.memTrackState.get(uid) ?? {
      selectedTrack: null,
      isTrackLocked: false,
      trackProgress: {},
    };
    if (mem.selectedTrack && mem.selectedTrack !== normalizedTrack) {
      const cur = mem.trackProgress[mem.selectedTrack];
      const completed = cur?.completedChapterCount ?? 0;
      if ((completed === 0 && mem.isTrackLocked) || (completed > 0 && completed < 10)) {
        return {
          ok: false,
          reason: 'track_switch_forbidden',
          error: `Pergantian bidang hanya diizinkan pada progres 0% atau 100% (progres bidang saat ini: ${completed * 10}%).`,
        };
      }
    }
    mem.isTrackLocked = mem.selectedTrack === normalizedTrack
      ? mem.isTrackLocked || lockTrack
      : lockTrack;
    mem.selectedTrack = normalizedTrack;
    this.memTrackState.set(uid, mem);
    return { ok: true, selectedTrack: normalizedTrack, isTrackLocked: mem.isTrackLocked };
  }

  /**
   * Helper untuk pengujian & sinkronisasi in-memory track progress.
   */
  setMemoryTrackProgressForTest(
    uid: string,
    track: string,
    completedChapters: number,
  ): void {
    const mem = this.memTrackState.get(uid) ?? {
      selectedTrack: track,
      isTrackLocked: true,
      trackProgress: {},
    };
    const scores: Record<string, number> = {};
    for (let i = 1; i <= completedChapters; i++) scores[String(i)] = 90;
    mem.trackProgress[track] = {
      bestScores: scores,
      unlockedLevel: Math.min(10, completedChapters + 1),
      completedChapterCount: completedChapters,
      progressPercent: completedChapters * 10,
    };
    this.memTrackState.set(uid, mem);
  }

  private readonly memCompetencyLocks = new Map<
    string,
    { sessionId: string; expiresAtMs: number }
  >();

  /**
   * P1-02 / SEC-005: Reservasi slot sesi Tes Kompeten secara atomik (Firestore transaction)
   * sehingga dua permintaan paralel untuk user + lowongan yang sama tidak bisa membuat 2 sesi aktif.
   */
  async reserveCompetencySessionSlot(
    uid: string,
    jobApplicationId: string,
    sessionId: string,
    nowMs: number = Date.now(),
  ): Promise<{ reserved: boolean; activeSessionId?: string }> {
    const lockKey = safeDocId(`comp_lock:${uid}:${jobApplicationId || 'default'}`);
    const LOCK_TTL_MS = 3 * 60 * 60 * 1000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('activeCompetencyLocks').doc(lockKey);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (snap.exists) {
          const data = snap.data() as { sessionId?: string; expiresAtMs?: number };
          if (
            data.sessionId &&
            data.sessionId !== sessionId &&
            typeof data.expiresAtMs === 'number' &&
            nowMs < data.expiresAtMs
          ) {
            return { reserved: false, activeSessionId: data.sessionId };
          }
        }
        tx.set(ref, {
          uid,
          jobApplicationId: jobApplicationId || 'default',
          sessionId,
          reservedAtMs: nowMs,
          expiresAtMs: nowMs + LOCK_TTL_MS,
        });
        return { reserved: true };
      });
    }

    const existing = this.memCompetencyLocks.get(lockKey);
    if (existing && existing.sessionId !== sessionId && nowMs < existing.expiresAtMs) {
      return { reserved: false, activeSessionId: existing.sessionId };
    }
    this.memCompetencyLocks.set(lockKey, {
      sessionId,
      expiresAtMs: nowMs + LOCK_TTL_MS,
    });
    return { reserved: true };
  }

  async releaseCompetencySessionSlot(
    uid: string,
    jobApplicationId: string,
    sessionId: string,
  ): Promise<void> {
    const lockKey = safeDocId(`comp_lock:${uid}:${jobApplicationId || 'default'}`);
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('activeCompetencyLocks').doc(lockKey);
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (snap.exists && snap.data()?.sessionId === sessionId) {
          tx.delete(ref);
        }
      });
      return;
    }
    const existing = this.memCompetencyLocks.get(lockKey);
    if (existing?.sessionId === sessionId) {
      this.memCompetencyLocks.delete(lockKey);
    }
  }

  /**
   * P1-05 / SEC-009: Pemeliharaan `email_registry` secara eksklusif di server (Admin SDK)
   * menggunakan kunci kanonik Base64URL tanpa padding, terikat ke email terverifikasi pemilik akun.
   */
  async upsertEmailRegistryAdmin(uid: string, email: string): Promise<void> {
    const db = await this.getDb();
    const normalized = email.trim().toLowerCase();
    if (!db || !uid || !normalized.includes('@')) return;
    const { canonical } = canonicalEmailRegistryKeys(normalized);
    const ref = db.collection('email_registry').doc(canonical);
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (snap.exists && snap.data()?.uid && snap.data()?.uid !== uid) {
        return; // Jangan pernah mengambil alih entri email milik UID lain!
      }
      tx.set(
        ref,
        {
          uid,
          exists: true,
          updatedAt: new Date().toISOString(),
        },
        { merge: true },
      );
    });
  }

  // =========================================================================
  // P0-04 / SEC-008: Server-Managed 5-Stage Interview Session
  // =========================================================================

  async startInterviewSession(params: {
    userId: string;
    jobApplicationId: string;
    competencySessionId?: string;
    track: string;
    nowMs?: number;
  }): Promise<PersistedInterviewSession> {
    const nowMs = params.nowMs ?? Date.now();
    const canonicalTrack = normalizeCanonicalTrack(params.track) ?? 'frontend';
    const roleLabelMap: Record<string, string> = {
      frontend: 'Frontend Developer',
      backend: 'Backend Developer',
      mobile: 'Mobile Developer',
      uiux: 'UI/UX Designer',
    };
    const roleLabel = roleLabelMap[canonicalTrack] ?? 'Software Engineer';
    const officialQuestions = [
      `Perkenalkan diri Anda, latar belakang, pengalaman relevan, dan motivasi Anda melamar posisi ${roleLabel}.`,
      'Ceritakan pengalaman nyata saat Anda menghadapi konflik atau tenggat ketat dalam tim. Bagaimana Anda mengambil keputusan dan menjaga tanggung jawab hingga tuntas?',
      `Jelaskan arsitektur atau keputusan teknis terpenting yang pernah Anda buat di bidang ${roleLabel}, termasuk trade-off dan hasil akhirnya.`,
      `Bayangkan terjadi insiden produksi atau penurunan performa kritis pada sistem ${roleLabel} Anda. Jelaskan langkah diagnosis, mitigasi, dan pencegahan permanen yang Anda lakukan.`,
      `Berdasarkan jawaban Anda sebelumnya pada bidang ${roleLabel}, apa satu hal teknis atau kolaboratif yang akan Anda tingkatkan jika mengulang proyek tersebut dari awal?`,
    ];
    const session: PersistedInterviewSession = {
      interviewSessionId: crypto.randomUUID(),
      userId: params.userId,
      jobApplicationId: params.jobApplicationId,
      competencySessionId: params.competencySessionId,
      track: canonicalTrack,
      officialQuestions,
      startedAtMs: nowMs,
      expiresAtMs: nowMs + 20 * 60 * 1000, // Maksimal 20 menit
      currentStage: 0,
      stages: [],
      status: 'IN_PROGRESS',
    };
    const clean = stripUndefinedForFirestore(session);
    this.memInterviewSessions.set(clean.interviewSessionId, clean);
    const db = await this.getDb();
    if (db) {
      await db
        .collection('interviewSessions')
        .doc(clean.interviewSessionId)
        .set(clean);
    }
    return clean;
  }

  /**
   * P0-04: Menyimpan pertanyaan adaptive follow-up (Tahap 5) yang dihasilkan server
   * ke `officialQuestions[4]` sebelum dapat dijawab klien.
   */
  async setInterviewFollowUpQuestion(
    interviewSessionId: string,
    uid: string,
    followUpQuestion: string,
  ): Promise<boolean> {
    const cleaned = followUpQuestion.trim().slice(0, 1000);
    if (!cleaned) return false;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('interviewSessions').doc(interviewSessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return false;
        const session = snap.data() as PersistedInterviewSession;
        if (session.userId !== 'anonymous' && session.userId !== uid) return false;
        if (session.status !== 'IN_PROGRESS' || session.currentStage !== 4 ||
            session.stages.length !== 4 || session.followUpQuestionGenerated) return false;
        const qs = [...(session.officialQuestions ?? ['', '', '', '', ''])];
        qs[4] = cleaned;
        tx.update(ref, { officialQuestions: qs, followUpQuestionGenerated: true });
        return true;
      });
    }
    const session = this.memInterviewSessions.get(interviewSessionId);
    if (!session || (session.userId !== 'anonymous' && session.userId !== uid)) {
      return false;
    }
    if (session.status !== 'IN_PROGRESS' || session.currentStage !== 4 ||
        session.stages.length !== 4 || session.followUpQuestionGenerated) return false;
    const qs = [...(session.officialQuestions ?? ['', '', '', '', ''])];
    qs[4] = cleaned;
    session.officialQuestions = qs;
    session.followUpQuestionGenerated = true;
    return true;
  }

  async getInterviewSession(
    interviewSessionId: string,
  ): Promise<PersistedInterviewSession | null> {
    const db = await this.getDb();
    if (db) {
      const snap = await db
        .collection('interviewSessions')
        .doc(interviewSessionId)
        .get();
      if (snap.exists) {
        const data = snap.data() as PersistedInterviewSession;
        this.memInterviewSessions.set(interviewSessionId, data);
        return data;
      }
      return null;
    }
    return this.memInterviewSessions.get(interviewSessionId) ?? null;
  }

  async submitInterviewStage(
    interviewSessionId: string,
    params: {
      stageIndex: number;
      question: string;
      transcript: string;
      nowMs?: number;
    },
  ): Promise<{ ok: boolean; reason?: string; session?: PersistedInterviewSession }> {
    const nowMs = params.nowMs ?? Date.now();
    const STAGE_MAX_SEC = [120, 180, 300, 300, 300];
    const STAGE_GRACE_MS = 15_000;
    const applyStage = (session: PersistedInterviewSession) => {
      // Idempotent retry: jika klien mengulang pengiriman tahap yang barusan tersimpan
      // akibat gangguan jaringan, kembalikan sukses tanpa menggandakan stage.
      if (
        params.stageIndex === session.currentStage - 1 &&
        session.stages[params.stageIndex] &&
        session.stages[params.stageIndex].transcript === params.transcript.slice(0, 4000)
      ) {
        return { ok: true, session };
      }
      if (session.status !== 'IN_PROGRESS') {
        return { ok: false, reason: 'interview_not_in_progress' };
      }
      if (params.stageIndex !== session.currentStage) {
        return { ok: false, reason: 'stage_out_of_order' };
      }
      if (params.stageIndex < 0 || params.stageIndex >= 5) {
        return { ok: false, reason: 'invalid_stage' };
      }
      if (nowMs > session.expiresAtMs + STAGE_GRACE_MS) {
        return { ok: false, reason: 'interview_expired' };
      }
      const prevEnd =
        session.stages.length > 0
          ? session.stages[session.stages.length - 1].submittedAtMs
          : session.startedAtMs;
      const stageDeadlineMs =
        prevEnd + STAGE_MAX_SEC[params.stageIndex] * 1000 + STAGE_GRACE_MS;
      if (nowMs > stageDeadlineMs) {
        return { ok: false, reason: 'stage_deadline_exceeded' };
      }
      const officialElapsedSec = Math.max(
        0,
        Math.min(
          STAGE_MAX_SEC[params.stageIndex],
          Math.round((nowMs - prevEnd) / 1000),
        ),
      );
      // P0-04: Gunakan pertanyaan resmi server (`officialQuestions[stageIndex]`) jika tersedia
      // agar klien tidak dapat mengganti pertanyaan evaluasi resmi secara sepihak.
      const authoritativeQuestion =
        session.officialQuestions?.[params.stageIndex]?.trim() ||
        params.question.slice(0, 1000);
      session.stages.push({
        stageIndex: params.stageIndex,
        stageId: `${session.interviewSessionId}_s${params.stageIndex + 1}`,
        question: authoritativeQuestion,
        transcript: params.transcript.slice(0, 4000),
        startedAtMs: prevEnd,
        submittedAtMs: nowMs,
        officialElapsedSec,
      });
      session.currentStage += 1;
      if (session.currentStage >= 5) {
        session.status = 'COMPLETED';
      }
      return { ok: true, session };
    };

    const db = await this.getDb();
    if (db) {
      const ref = db.collection('interviewSessions').doc(interviewSessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { ok: false, reason: 'not_found' };
        const session = snap.data() as PersistedInterviewSession;
        const res = applyStage(session);
        if (!res.ok) return res;
        tx.set(ref, stripUndefinedForFirestore(session), { merge: true });
        return res;
      });
    }

    const session = this.memInterviewSessions.get(interviewSessionId);
    if (!session) return { ok: false, reason: 'not_found' };
    return applyStage(session);
  }

  /**
   * SEC-008: Atomic claim evaluasi wawancara agar tidak dapat dievaluasi ganda
   * atau menimpa hasil resmi yang sudah final.
   */
  async claimInterviewEvaluation(
    interviewSessionId: string,
    uid: string,
    nowMs: number = Date.now(),
  ): Promise<{
    outcome:
      | 'claimed'
      | 'already_evaluated'
      | 'already_processing'
      | 'incomplete'
      | 'not_found'
      | 'forbidden';
    session?: PersistedInterviewSession;
    claimId?: string;
  }> {
    const claimId = crypto.randomUUID();
    const STALE_MS = 90_000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('interviewSessions').doc(interviewSessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { outcome: 'not_found' };
        const session = snap.data() as PersistedInterviewSession;
        if (session.userId !== uid) return { outcome: 'forbidden' };
        if (session.status === 'EVALUATED' && session.evaluation) {
          return { outcome: 'already_evaluated', session };
        }
        if (session.stages.length < 5) {
          return { outcome: 'incomplete', session };
        }
        if (
          session.status === 'EVALUATING' &&
          session.evaluationClaimedAtMs &&
          nowMs - session.evaluationClaimedAtMs < STALE_MS
        ) {
          return { outcome: 'already_processing', session };
        }
        tx.update(ref, {
          status: 'EVALUATING',
          evaluationClaimedAtMs: nowMs,
          evaluationClaimId: claimId,
        });
        session.status = 'EVALUATING';
        session.evaluationClaimedAtMs = nowMs;
        session.evaluationClaimId = claimId;
        return { outcome: 'claimed', session, claimId };
      });
    }
    const session = this.memInterviewSessions.get(interviewSessionId);
    if (!session) return { outcome: 'not_found' };
    if (session.userId !== uid) return { outcome: 'forbidden' };
    if (session.status === 'EVALUATED' && session.evaluation) {
      return { outcome: 'already_evaluated', session };
    }
    if (session.stages.length < 5) {
      return { outcome: 'incomplete', session };
    }
    if (
      session.status === 'EVALUATING' &&
      session.evaluationClaimedAtMs &&
      nowMs - session.evaluationClaimedAtMs < STALE_MS
    ) {
      return { outcome: 'already_processing', session };
    }
    session.status = 'EVALUATING';
    session.evaluationClaimedAtMs = nowMs;
    session.evaluationClaimId = claimId;
    return { outcome: 'claimed', session, claimId };
  }

  async finalizeInterviewSessionEvaluation(
    interviewSessionId: string,
    claimId: string,
    status: 'EVALUATED' | 'PENDING_EVALUATION',
    evaluation?: Record<string, unknown>,
  ): Promise<{ committed: boolean }> {
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('interviewSessions').doc(interviewSessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { committed: false };
        const session = snap.data() as PersistedInterviewSession;
        if (session.evaluationClaimId && session.evaluationClaimId !== claimId) {
          return { committed: false };
        }
        tx.set(
          ref,
          stripUndefinedForFirestore({
            status,
            evaluation: evaluation ?? session.evaluation,
          }),
          { merge: true },
        );
        return { committed: true };
      });
    }
    const session = this.memInterviewSessions.get(interviewSessionId);
    if (!session || (session.evaluationClaimId && session.evaluationClaimId !== claimId)) {
      return { committed: false };
    }
    session.status = status;
    if (evaluation) session.evaluation = evaluation;
    return { committed: true };
  }

  /**
   * SEC-014: Penghapusan akun dan seluruh data milik pengguna secara tuntas,
   * terpaginasi penuh (tanpa batas 200 dokumen), memverifikasi kepemilikan registry,
   * serta idempoten di backend.
   */
  async deleteAllUserDataAdmin(
    uid: string,
    email?: string,
  ): Promise<{ deleted: boolean; deletedCollections: string[]; deletedDocCount: number }> {
    const deletedCollections: string[] = [];
    let deletedDocCount = 0;
    const db = await this.getDb();
    if (!db) {
      return { deleted: false, deletedCollections, deletedDocCount };
    }

    const deleteAllQueryDocs = async (col: string, field: string, val: string) => {
      let colCount = 0;
      while (true) {
        const snap = await db.collection(col).where(field, '==', val).limit(200).get();
        if (snap.empty) break;
        const batch = db.batch();
        for (const doc of snap.docs) batch.delete(doc.ref);
        await batch.commit();
        colCount += snap.size;
        deletedDocCount += snap.size;
        if (snap.size < 200) break;
      }
      if (colCount > 0) deletedCollections.push(col);
    };

    const deleteAllSubcol = async (sub: string) => {
      let subCount = 0;
      while (true) {
        const snap = await db.collection('users').doc(uid).collection(sub).limit(200).get();
        if (snap.empty) break;
        const batch = db.batch();
        for (const doc of snap.docs) batch.delete(doc.ref);
        await batch.commit();
        subCount += snap.size;
        deletedDocCount += snap.size;
        if (snap.size < 200) break;
      }
      if (subCount > 0) deletedCollections.push(`users/${sub}`);
    };

    await deleteAllSubcol('applications');
    await deleteAllSubcol('attempts');
    await deleteAllSubcol('interviews');
    await db.collection('users').doc(uid).delete();
    deletedCollections.push('users');
    deletedDocCount += 1;

    // P0-01: Bersihkan keanggotaan UID di `face_bucket_locks` sebelum menghapus `face_registry/{uid}`
    const faceRef = db.collection('face_registry').doc(uid);
    const faceSnap = await faceRef.get();
    if (faceSnap.exists) {
      const bKey = faceSnap.data()?.bucketKey as string | undefined;
      if (bKey) {
        const lockRef = db.collection('face_bucket_locks').doc(bKey);
        await db.runTransaction(async (tx) => {
          const lSnap = await tx.get(lockRef);
          if (!lSnap.exists) return;
          const uids = Array.isArray(lSnap.data()?.uids)
            ? (lSnap.data()!.uids as string[]).filter((u) => u !== uid)
            : [];
          tx.set(lockRef, { uids, updatedAt: new Date().toISOString() }, { merge: true });
        });
      }
      await faceRef.delete();
      deletedCollections.push('face_registry');
      deletedDocCount += 1;
    }

    if (email && email.includes('@')) {
      const { canonical, legacyPadded } = canonicalEmailRegistryKeys(email);
      for (const emailKey of new Set([canonical, legacyPadded])) {
        const emailRef = db.collection('email_registry').doc(emailKey);
        const emailSnap = await emailRef.get();
        if (emailSnap.exists && emailSnap.data()?.uid === uid) {
          await emailRef.delete();
          if (!deletedCollections.includes('email_registry')) {
            deletedCollections.push('email_registry');
          }
          deletedDocCount += 1;
        }
      }
    }
    // Bersihkan juga seluruh entri email_registry lain milik uid (jika pernah ganti email)
    await deleteAllQueryDocs('email_registry', 'uid', uid);
    await deleteAllQueryDocs('assessmentSessions', 'userId', uid);
    await deleteAllQueryDocs('dailyQuestAssignments', 'userId', uid);
    await deleteAllQueryDocs('reviewH1Cache', 'userId', uid);
    await deleteAllQueryDocs('interviewSessions', 'userId', uid);
    await deleteAllQueryDocs('questionReports', 'uid', uid);
    await deleteAllQueryDocs('userQuestionHistory', 'userId', uid);
    await deleteAllQueryDocs('biometricEnrollmentSessions', 'uid', uid);

    const authMod = await import('firebase-admin/auth');
    try {
      await authMod.getAuth().deleteUser(uid);
      deletedCollections.push('firebase_auth');
    } catch (err) {
      const code = (err as { code?: string })?.code;
      if (code !== 'auth/user-not-found') throw err;
    }
    return { deleted: true, deletedCollections, deletedDocCount };
  }

  /**
   * SEC-004: Membaca snapshot kelayakan resmi pengguna dari Firestore berbasis
   * progres independen per bidang karier (`trackProgress[track]`), dengan migrasi
   * idempoten yang aman dari `bestScores` legacy HANYA untuk `selectedTrack`.
   */
  async fetchUserEligibility(
    uid: string,
    jobApplicationId?: string,
    requestedTrack?: string,
  ): Promise<UserEligibilitySnapshot | null> {
    const db = await this.getDb();
    if (!db) return null;
    const userSnap = await db.collection('users').doc(uid).get();
    const userData = userSnap.exists ? userSnap.data() ?? {} : {};
    const selectedTrack = (userData.selectedTrack as string) ?? null;
    const activeTrack = requestedTrack || selectedTrack || 'frontend';

    const rawTrackProgress = (userData.trackProgress ?? {}) as Record<
      string,
      {
        bestScores?: Record<string, number>;
        unlockedLevel?: number;
        completedChapterCount?: number;
        progressPercent?: number;
      }
    >;

    const trackEntry = rawTrackProgress[activeTrack];
    let bestScores: Record<string, number> = {};
    if (trackEntry && trackEntry.bestScores && typeof trackEntry.bestScores === 'object') {
      bestScores = trackEntry.bestScores;
    } else if (selectedTrack === activeTrack && userData.bestScores && typeof userData.bestScores === 'object') {
      // Migrasi aman hanya jika data legacy cocok dengan selectedTrack pengguna
      bestScores = userData.bestScores as Record<string, number>;
    }

    const completedChapterCount = Object.values(bestScores).filter(
      (s) => typeof s === 'number' && s >= 85,
    ).length;
    const unlockedLevel = Math.max(
      1,
      Math.min(
        10,
        Number(
          trackEntry?.unlockedLevel ??
            (selectedTrack === activeTrack ? userData.unlockedLevel : undefined) ??
            completedChapterCount + 1,
        ),
      ),
    );

    const normalizedTrackProgress: NonNullable<UserEligibilitySnapshot['trackProgress']> = {};
    for (const [tKey, val] of Object.entries(rawTrackProgress)) {
      const scores = (val?.bestScores ?? {}) as Record<string, number>;
      const comp = Object.values(scores).filter(
        (s) => typeof s === 'number' && s >= 85,
      ).length;
      normalizedTrackProgress[tKey] = {
        bestScores: scores,
        unlockedLevel: Math.max(1, Math.min(10, Number(val?.unlockedLevel ?? comp + 1))),
        completedChapterCount: comp,
        progressPercent: Math.round((comp / 10) * 100),
      };
    }

    let appData: Record<string, unknown> | null = null;
    if (jobApplicationId) {
      const appSnap = await db
        .collection('users')
        .doc(uid)
        .collection('applications')
        .doc(jobApplicationId)
        .get();
      if (appSnap.exists) {
        appData = (appSnap.data() ?? {}) as Record<string, unknown>;
      }
    }

    return {
      completedChapterCount,
      unlockedLevel,
      selectedTrack,
      applicationExists: appData !== null,
      applicationTrack: (appData?.track as string) ?? null,
      interviewDate: (appData?.interviewDate as string) ?? null,
      competencyPassed: appData?.competencyPassed === true,
      latestCompetencyScore:
        typeof appData?.latestCompetencyScore === 'number'
          ? appData.latestCompetencyScore
          : null,
      interviewCompleted: appData?.interviewCompleted === true,
      competencyCompletedAtUtc:
        (appData?.competencyCompletedAtUtc as string) ?? null,
      interviewCompletedAtUtc:
        (appData?.interviewCompletedAtUtc as string) ?? null,
      firstDailyQuestAvailableAtUtc:
        (appData?.firstDailyQuestAvailableAtUtc as string) ?? null,
      dailyQuestCompletedDatesUtc: Array.isArray(appData?.dailyQuestCompletedDatesUtc)
        ? (appData!.dailyQuestCompletedDatesUtc as string[])
        : [],
      emailVerifiedByVeruji: userData.emailVerifiedByVeruji === true,
      trackProgress: normalizedTrackProgress,
    };
  }

  /**
   * Penulisan resmi hasil Tes Belajar / Tes Kompeten oleh backend (Admin SDK)
   * termasuk progres independen per bidang (`trackProgress[track]`) dan riwayat resmi
   * pada `users/{uid}/attempts/{sessionId}` agar klien tidak perlu izin tulis langsung.
   */
  async writeOfficialAssessmentOutcome(params: {
    uid: string;
    session: PersistedAssessmentSession;
    actualScore: number;
    passed: boolean;
    disqualified: boolean;
    proctoringVerified?: boolean;
    completedAtUtc: string;
    attemptRecord?: Record<string, unknown>;
  }): Promise<{ persisted: boolean }> {
    const db = await this.getDb();
    if (!db || !params.uid || params.uid === 'anonymous') {
      return { persisted: false };
    }
    const {
      uid,
      session,
      actualScore,
      passed,
      disqualified,
      proctoringVerified = true,
      completedAtUtc,
      attemptRecord,
    } = params;

    const attemptRef = db.collection('users').doc(uid).collection('attempts').doc(session.sessionId);
    const attemptData = stripUndefinedForFirestore({
      ...attemptRecord, id: session.sessionId, sessionId: session.sessionId,
      trackId: session.track, completedAt: completedAtUtc, updatedAt: completedAtUtc,
      officialOutcomeApplied: true,
    });
    if (session.mode === 'competency') {
      if (!session.jobApplicationId) {
        await attemptRef.set(attemptData, { merge: true });
        return { persisted: true };
      }
      const appRef = db
        .collection('users')
        .doc(uid)
        .collection('applications')
        .doc(session.jobApplicationId);
      const applied = await db.runTransaction(async (tx) => {
        const snap = await tx.get(appRef);
        const previous = await tx.get(attemptRef);
        if (previous.data()?.officialOutcomeApplied === true) return true;
        if (!snap.exists) return false;
        const data = snap.data() ?? {};
        tx.set(attemptRef, attemptData, { merge: true });
        const prevBest =
          typeof data.latestCompetencyScore === 'number'
            ? data.latestCompetencyScore
            : null;
        const nextBest =
          prevBest === null ? actualScore : Math.max(prevBest, actualScore);
        // P0-03 / SEC-007: Kelayakan resmi wawancara hanya dibuka bila skor >= 90,
        // tidak didiskualifikasi, DAN integritas pengawasan kamera valid (`proctoringVerified`).
        const passedOfficial =
          !disqualified && proctoringVerified && passed && actualScore >= 90;
        const nextPassed = data.competencyPassed === true || passedOfficial;
        tx.set(
          appRef,
          stripUndefinedForFirestore({
            competencyPassed: nextPassed,
            latestCompetencyScore: nextBest,
            competencyCompletedAtUtc: passedOfficial
              ? (data.competencyCompletedAtUtc ?? completedAtUtc)
              : data.competencyCompletedAtUtc,
            updatedAt: completedAtUtc,
          }),
          { merge: true },
        );
        return true;
      });
      return { persisted: applied };
    }

    // Tes Belajar: perbarui trackProgress[track] (dan sinkronkan mirror global hanya untuk selectedTrack)
    const userRef = db.collection('users').doc(uid);
    const trackKey = session.track || 'frontend';
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(userRef);
      const previous = await tx.get(attemptRef);
      if (previous.data()?.officialOutcomeApplied === true) return;
      tx.set(attemptRef, attemptData, { merge: true });
      const data = snap.exists ? (snap.data() ?? {}) : {};
      const existingTrackProgress = (data.trackProgress ?? {}) as Record<
        string,
        {
          bestScores?: Record<string, number>;
          unlockedLevel?: number;
          completedChapterCount?: number;
          progressPercent?: number;
        }
      >;
      const prevTrack = existingTrackProgress[trackKey] ?? {};
      const trackBestScores: Record<string, number> = {
        ...(prevTrack.bestScores ??
          (data.selectedTrack === trackKey
            ? ((data.bestScores as Record<string, number>) ?? {})
            : {})),
      };
      const lvlKey = String(session.level);
      const prevScore = Number(trackBestScores[lvlKey] ?? 0);
      const roundedScore = Math.round(actualScore);
      if (roundedScore > prevScore) {
        trackBestScores[lvlKey] = roundedScore;
      }
      const completedCount = Object.values(trackBestScores).filter(
        (s) => typeof s === 'number' && s >= 85,
      ).length;
      const prevUnlocked = Number(
        prevTrack.unlockedLevel ??
          (data.selectedTrack === trackKey ? data.unlockedLevel : undefined) ??
          1,
      );
      const nextUnlocked =
        !disqualified && passed && session.level >= prevUnlocked && prevUnlocked < 10
          ? Math.min(10, session.level + 1)
          : prevUnlocked;

      const updatedTrackProgress = {
        ...existingTrackProgress,
        [trackKey]: {
          bestScores: trackBestScores,
          unlockedLevel: nextUnlocked,
          completedChapterCount: completedCount,
          progressPercent: Math.round((completedCount / 10) * 100),
        },
      };

      const updatePayload: Record<string, unknown> = {
        trackProgress: updatedTrackProgress,
        updatedAt: completedAtUtc,
      };
      if (!data.selectedTrack || data.selectedTrack === trackKey) {
        updatePayload.bestScores = trackBestScores;
        updatePayload.unlockedLevel = nextUnlocked;
      }
      tx.set(userRef, stripUndefinedForFirestore(updatePayload), { merge: true });
    });
    return { persisted: true };
  }

  /**
   * Penulisan resmi evaluasi wawancara oleh backend (Admin SDK).
   * Hanya menandai `interviewCompleted = true` & menghitung `firstDailyQuestAvailableAtUtc`
   * apabila `evaluationStatus === 'EVALUATED'`.
   */
  async writeOfficialInterviewOutcome(params: {
    uid: string;
    jobApplicationId: string;
    evaluation: Record<string, unknown>;
    evaluationStatus: 'EVALUATED' | 'PENDING_EVALUATION';
    completedAtUtc: string;
  }): Promise<{ persisted: boolean; firstDailyQuestAvailableAtUtc?: string }> {
    const db = await this.getDb();
    if (!db || !params.uid || params.uid === 'anonymous' || !params.jobApplicationId) {
      return { persisted: false };
    }
    const { uid, jobApplicationId, evaluation, evaluationStatus, completedAtUtc } = params;
    const ivRef = db
      .collection('users')
      .doc(uid)
      .collection('interviews')
      .doc(jobApplicationId);
    const appRef = db
      .collection('users')
      .doc(uid)
      .collection('applications')
      .doc(jobApplicationId);
    let persisted = false;
    let computedFirstAvail: string | undefined;
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(appRef);
      const previous = await tx.get(ivRef);
      if (!snap.exists) return;
      const data = snap.data() ?? {};
      const previousData = previous.data() ?? {};
      const existingFirst = data.firstDailyQuestAvailableAtUtc as string | undefined;
      // A retry or older pending worker must not overwrite a newer completed interview.
      const previousAt = Date.parse(String(previousData.completedAtUtc ?? ''));
      const incomingAt = Date.parse(completedAtUtc);
      if (previousData.evaluationStatus === 'EVALUATED' &&
          (evaluationStatus !== 'EVALUATED' || previousAt > incomingAt)) {
        computedFirstAvail = existingFirst;
        persisted = true;
        return;
      }
      tx.set(ivRef, stripUndefinedForFirestore({
        ...evaluation,
        jobApplicationId,
        evaluationStatus,
        completedAtUtc,
        updatedAt: completedAtUtc,
      }), { merge: true });
      persisted = true;
      if (evaluationStatus !== 'EVALUATED') return;
      if (existingFirst) {
        computedFirstAvail = existingFirst;
      } else if (data.competencyPassed === true) {
        const compTime =
          typeof data.competencyCompletedAtUtc === 'string'
            ? Date.parse(data.competencyCompletedAtUtc)
            : 0;
        const ivTime = Date.parse(completedAtUtc);
        const latestMs = Math.max(compTime || 0, ivTime || Date.now());
        const latestDate = new Date(latestMs);
        const nextUtcMidnight = new Date(
          Date.UTC(
            latestDate.getUTCFullYear(),
            latestDate.getUTCMonth(),
            latestDate.getUTCDate() + 1,
            0,
            0,
            0,
            0,
          ),
        );
        computedFirstAvail = nextUtcMidnight.toISOString();
      }
      tx.set(
        appRef,
        stripUndefinedForFirestore({
          interviewCompleted: true,
          interviewCompletedAtUtc: data.interviewCompletedAtUtc ?? completedAtUtc,
          firstDailyQuestAvailableAtUtc: computedFirstAvail,
          updatedAt: completedAtUtc,
        }),
        { merge: true },
      );
    });
    return { persisted, firstDailyQuestAvailableAtUtc: computedFirstAvail };
  }
}

export const durableStore = new VerujiDurableStore();
