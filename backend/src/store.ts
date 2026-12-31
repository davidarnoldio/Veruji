import type { Firestore } from 'firebase-admin/firestore';
import {
  COMPETENCY_CONFIG,
  type AssessmentMode,
  type Difficulty,
  type StoredQuestion,
} from './scoring.js';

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

export interface GroupTimingState {
  startedAtMs?: number;
  deadlineAtMs?: number;
  submittedAtMs?: number;
  officialElapsedMs?: number;
  locked: boolean;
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
  currentQuestionIndex: number;
  currentGroup: Difficulty;
  groups: Record<Difficulty, GroupTimingState>;
  drafts: Record<string, AnswerDraftRecord>;
  warningCount: number;
  incidents: ProctoringIncidentRecord[];
  gradedResult?: Record<string, unknown>;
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
  evaluation?: DailyQuestEvaluationRecord;
}

export interface ReviewH1CacheRecord {
  id: string;
  userId: string;
  jobApplicationId: string;
  companyName: string;
  position: string;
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
    // Hanya bersihkan plain object agar Timestamp / DocumentReference / Date tidak rusak.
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

let firestoreDb: Firestore | null = null;
let initAttempted = false;
let initErrorSummary: string | null = null;

async function ensureAdminFirestore(): Promise<Firestore | null> {
  if (initAttempted) return firestoreDb;
  initAttempted = true;
  const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  const adcPath = process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  if (!rawJson && !adcPath) {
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
    if (rawJson) {
      const parsed = JSON.parse(rawJson);
      appMod.initializeApp({
        credential: appMod.cert(parsed),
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
 * menggunakan dynamic import `firebase-admin/auth` agar tidak memicu ERR_REQUIRE_ESM di Vercel.
 */
export async function verifyFirebaseBearerToken(
  authHeader: string | undefined,
): Promise<string | null> {
  if (!authHeader || !authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;
  const db = await ensureAdminFirestore();
  if (!db) return null;
  try {
    const authMod = await import('firebase-admin/auth');
    const decoded = await authMod.getAuth().verifyIdToken(token);
    return decoded.uid;
  } catch {
    return null;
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

  private async getDb(): Promise<Firestore | null> {
    if (this.forceMemoryOnly) return null;
    return ensureAdminFirestore();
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
      // Jujur: memory storage BUKAN persistent storage permanen!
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
   * Penyimpanan draft jawaban secara atomik (Firestore Transaction + targeted field update):
   * - Revision lebih kecil -> abaikan (stale_revision_ignored)
   * - Revision sama & isi sama -> idempotent_retry (sukses)
   * - Revision sama & isi berbeda -> revision_conflict (tolak, jangan timpa diam-diam!)
   * - Kelompok terkunci -> tolak (group_locked)
   */
  async saveDraft(
    sessionId: string,
    draft: AnswerDraftRecord,
    currentQuestionIndex?: number,
  ): Promise<{ saved: boolean; persisted: boolean; conflict?: boolean; reason?: string }> {
    const cleanDraft = stripUndefinedForFirestore(draft);
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      const outcome = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { saved: false, reason: 'session_not_found' };
        const session = snap.data() as PersistedAssessmentSession;
        const q = session.questions.find((item) => item.id === cleanDraft.questionId);
        if (!q) return { saved: false, reason: 'question_not_found' };
        if (session.groups[q.difficulty]?.locked) {
          return { saved: false, reason: 'group_locked' };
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
        if (typeof currentQuestionIndex === 'number' && currentQuestionIndex >= 0) {
          updates.currentQuestionIndex = currentQuestionIndex;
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
    if (session.groups[q.difficulty]?.locked) {
      return { saved: false, persisted: false, reason: 'group_locked' };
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
    if (typeof currentQuestionIndex === 'number' && currentQuestionIndex >= 0) {
      session.currentQuestionIndex = currentQuestionIndex;
    }
    return { saved: true, persisted: false };
  }

  /**
   * Atomic claim untuk pekerjaan grading agar 2 request paralel tidak memanggil Gemini ganda.
   * Mengembalikan status claim: 'claimed' | 'already_graded' | 'already_processing' | 'not_found'.
   */
  async claimGrading(
    sessionId: string,
    nowMs: number = Date.now(),
    leaseMs: number = 90_000,
  ): Promise<{
    outcome: 'claimed' | 'already_graded' | 'already_processing' | 'not_found';
    session?: PersistedAssessmentSession;
  }> {
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return { outcome: 'not_found' as const };
        const session = snap.data() as PersistedAssessmentSession;
        if (session.gradedResult || session.status === 'GRADED' || session.status === 'DISQUALIFIED') {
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
        });
        session.status = 'GRADING';
        session.gradingClaimedAtMs = nowMs;
        return { outcome: 'claimed' as const, session };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return { outcome: 'not_found' };
    if (session.gradedResult || session.status === 'GRADED' || session.status === 'DISQUALIFIED') {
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
    return { outcome: 'claimed', session };
  }

  /**
   * Memulai kelompok kesulitan secara idempoten dengan timestamp resmi server.
   */
  async startGroup(
    sessionId: string,
    diff: Difficulty,
    nowMs: number = Date.now(),
  ): Promise<GroupTimingState | null> {
    const durationMs = COMPETENCY_CONFIG.groups[diff].durationSeconds * 1000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return null;
        const session = snap.data() as PersistedAssessmentSession;
        if (session.status === 'DISQUALIFIED' || session.status === 'GRADED') {
          return session.groups[diff];
        }
        const current = session.groups[diff];
        if (!current.startedAtMs) {
          const updated: GroupTimingState = {
            startedAtMs: nowMs,
            deadlineAtMs: nowMs + durationMs,
            locked: false,
          };
          tx.update(ref, {
            [`groups.${diff}`]: updated,
            currentGroup: diff,
            status: 'IN_PROGRESS',
            startedAtMs: session.startedAtMs ?? nowMs,
          });
          return updated;
        }
        return current;
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    if (session.status === 'DISQUALIFIED' || session.status === 'GRADED') {
      return session.groups[diff];
    }
    const current = session.groups[diff];
    if (!current.startedAtMs) {
      current.startedAtMs = nowMs;
      current.deadlineAtMs = nowMs + durationMs;
      session.currentGroup = diff;
      session.status = 'IN_PROGRESS';
      session.startedAtMs = session.startedAtMs ?? nowMs;
    }
    return current;
  }

  /**
   * Menutup kelompok kesulitan secara atomik & menghitung durasi resmi server.
   */
  async submitGroup(
    sessionId: string,
    diff: Difficulty,
    answers: Array<{ questionId: string; answer: string; revision?: number }>,
    nowMs: number = Date.now(),
  ): Promise<GroupTimingState | null> {
    const maxMs = COMPETENCY_CONFIG.groups[diff].durationSeconds * 1000;
    const db = await this.getDb();
    if (db) {
      const ref = db.collection('assessmentSessions').doc(sessionId);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return null;
        const session = snap.data() as PersistedAssessmentSession;
        const current = session.groups[diff];
        if (current.locked) return current;

        const startedMs = current.startedAtMs ?? session.startedAtMs ?? nowMs;
        const officialElapsedMs = Math.max(0, Math.min(maxMs, nowMs - startedMs));
        const updatedGroup: GroupTimingState = stripUndefinedForFirestore({
          ...current,
          startedAtMs: startedMs,
          deadlineAtMs: current.deadlineAtMs ?? startedMs + maxMs,
          submittedAtMs: nowMs,
          officialElapsedMs,
          locked: true,
        });
        const updates: Record<string, unknown> = {
          [`groups.${diff}`]: updatedGroup,
        };
        for (const item of answers) {
          if (item?.questionId) {
            updates[`drafts.${item.questionId}`] = {
              questionId: String(item.questionId),
              answer: String(item.answer ?? ''),
              revision: Number(item.revision ?? 99999),
              updatedAtMs: nowMs,
            };
          }
        }
        tx.update(ref, updates);
        return updatedGroup;
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    const current = session.groups[diff];
    if (!current.locked) {
      const startedMs = current.startedAtMs ?? session.startedAtMs ?? nowMs;
      current.startedAtMs = startedMs;
      current.deadlineAtMs = current.deadlineAtMs ?? startedMs + maxMs;
      current.submittedAtMs = nowMs;
      current.officialElapsedMs = Math.max(0, Math.min(maxMs, nowMs - startedMs));
      current.locked = true;
      for (const item of answers) {
        if (item?.questionId) {
          session.drafts[String(item.questionId)] = {
            questionId: String(item.questionId),
            answer: String(item.answer ?? ''),
            revision: Number(item.revision ?? 99999),
            updatedAtMs: nowMs,
          };
        }
      }
    }
    return current;
  }

  /**
   * Pencatatan insiden proctoring secara atomik & terdeduplikasi berdasarkan incidentId.
   */
  async recordIncident(
    sessionId: string,
    incident: ProctoringIncidentRecord,
  ): Promise<{ warningCount: number; disqualified: boolean } | null> {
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
        if (!incidents.some((i) => i.incidentId === cleanIncident.incidentId)) {
          incidents.push(cleanIncident);
          const warningCount = incidents.length;
          const updates: Record<string, unknown> = {
            incidents,
            warningCount,
          };
          if (warningCount >= 3) {
            updates.status = 'DISQUALIFIED';
          }
          tx.update(ref, updates);
          return { warningCount, disqualified: warningCount >= 3 };
        }
        return {
          warningCount: incidents.length,
          disqualified: incidents.length >= 3,
        };
      });
    }

    const session = this.memSessions.get(sessionId);
    if (!session) return null;
    if (!session.incidents.some((i) => i.incidentId === cleanIncident.incidentId)) {
      session.incidents.push(cleanIncident);
      session.warningCount = session.incidents.length;
      if (session.warningCount >= 3) {
        session.status = 'DISQUALIFIED';
      }
    }
    return {
      warningCount: session.warningCount,
      disqualified: session.warningCount >= 3,
    };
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
  ): Promise<void> {
    const clean = stripUndefinedForFirestore(assignment);
    this.memDailyQuests.set(clean.id, clean);
    const db = await this.getDb();
    if (!db) return;
    await db
      .collection('dailyQuestAssignments')
      .doc(clean.id)
      .set(clean, { merge: true });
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

  async saveReviewH1(record: ReviewH1CacheRecord): Promise<void> {
    const clean = stripUndefinedForFirestore(record);
    this.memReviewH1.set(clean.id, clean);
    const db = await this.getDb();
    if (!db) return;
    await db.collection('reviewH1Cache').doc(clean.id).set(clean, { merge: true });
  }

  async saveQuestionReport(questionId: string, reason: string): Promise<void> {
    const record = stripUndefinedForFirestore({
      questionId,
      reason,
      reportedAtMs: Date.now(),
    });
    this.memReports.set(questionId, record);
    const db = await this.getDb();
    if (!db) return;
    await db
      .collection('questionReports')
      .doc(questionId)
      .set(record, { merge: true });
  }
}

export const durableStore = new VerujiDurableStore();
