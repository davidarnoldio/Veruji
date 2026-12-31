import {
  applicationDefault,
  cert,
  getApps,
  initializeApp,
} from 'firebase-admin/app';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';
import type { AssessmentMode, Difficulty, StoredQuestion } from './scoring.js';

export type SessionLifecycleStatus =
  | 'CREATED'
  | 'PREPARING'
  | 'READY'
  | 'IN_PROGRESS'
  | 'SUBMITTED'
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
  currentQuestionIndex: number;
  currentGroup: Difficulty;
  groups: Record<Difficulty, GroupTimingState>;
  drafts: Record<string, AnswerDraftRecord>;
  warningCount: number;
  incidents: ProctoringIncidentRecord[];
  gradedResult?: Record<string, unknown>;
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

let firestoreDb: Firestore | null = null;
let initAttempted = false;

export function getAdminFirestore(): Firestore | null {
  if (initAttempted) return firestoreDb;
  initAttempted = true;
  try {
    if (getApps().length > 0) {
      firestoreDb = getFirestore();
      return firestoreDb;
    }
    const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
    if (rawJson) {
      const parsed = JSON.parse(rawJson);
      initializeApp({
        credential: cert(parsed),
      });
      firestoreDb = getFirestore();
      return firestoreDb;
    }
    if (process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim()) {
      initializeApp({
        credential: applicationDefault(),
      });
      firestoreDb = getFirestore();
      return firestoreDb;
    }
  } catch (err) {
    console.warn('[VerujiStore] Firebase Admin init skipped:', (err as Error).message);
  }
  return null;
}

/**
 * Lapisan penyimpanan durable untuk backend VERUJI.
 * - Menggunakan Cloud Firestore via Firebase Admin SDK bila kredensial tersedia
 *   (tahan serverless cold-start & pergantian instance Vercel).
 * - Fallback transparan ke penyimpanan in-memory untuk pengujian lokal/unit test.
 */
export class VerujiDurableStore {
  private readonly memSessions = new Map<string, PersistedAssessmentSession>();
  private readonly memDailyQuests = new Map<string, DailyQuestAssignmentRecord>();
  private readonly memReviewH1 = new Map<string, ReviewH1CacheRecord>();
  private readonly memReports = new Map<string, { questionId: string; reason: string; reportedAtMs: number }>();

  get isFirestoreBacked(): boolean {
    return getAdminFirestore() !== null;
  }

  async saveSession(session: PersistedAssessmentSession): Promise<void> {
    this.memSessions.set(session.sessionId, session);
    const db = getAdminFirestore();
    if (!db) return;
    await db
      .collection('assessmentSessions')
      .doc(session.sessionId)
      .set(session, { merge: true });
  }

  async getSession(sessionId: string): Promise<PersistedAssessmentSession | null> {
    const db = getAdminFirestore();
    if (db) {
      const snap = await db.collection('assessmentSessions').doc(sessionId).get();
      if (snap.exists) {
        const data = snap.data() as PersistedAssessmentSession;
        this.memSessions.set(sessionId, data);
        return data;
      }
    }
    return this.memSessions.get(sessionId) ?? null;
  }

  async saveDraft(
    sessionId: string,
    draft: AnswerDraftRecord,
  ): Promise<boolean> {
    const session = await this.getSession(sessionId);
    if (!session) return false;
    const existing = session.drafts[draft.questionId];
    // Jangan timpa jawaban yang lebih baru dengan revisi lama.
    if (existing && existing.revision > draft.revision) {
      return true;
    }
    session.drafts[draft.questionId] = draft;
    await this.saveSession(session);
    return true;
  }

  async recordIncident(
    sessionId: string,
    incident: ProctoringIncidentRecord,
  ): Promise<{ warningCount: number; disqualified: boolean } | null> {
    const session = await this.getSession(sessionId);
    if (!session) return null;
    if (!session.incidents.some((i) => i.incidentId === incident.incidentId)) {
      session.incidents.push(incident);
      session.warningCount = session.incidents.length;
      if (session.warningCount >= 3) {
        session.status = 'DISQUALIFIED';
      }
      await this.saveSession(session);
    }
    return {
      warningCount: session.warningCount,
      disqualified: session.warningCount >= 3,
    };
  }

  async getDailyQuestAssignment(
    key: string,
  ): Promise<DailyQuestAssignmentRecord | null> {
    const db = getAdminFirestore();
    if (db) {
      const snap = await db.collection('dailyQuestAssignments').doc(key).get();
      if (snap.exists) {
        const data = snap.data() as DailyQuestAssignmentRecord;
        this.memDailyQuests.set(key, data);
        return data;
      }
    }
    return this.memDailyQuests.get(key) ?? null;
  }

  async saveDailyQuestAssignment(
    assignment: DailyQuestAssignmentRecord,
  ): Promise<void> {
    this.memDailyQuests.set(assignment.id, assignment);
    const db = getAdminFirestore();
    if (!db) return;
    await db
      .collection('dailyQuestAssignments')
      .doc(assignment.id)
      .set(assignment, { merge: true });
  }

  async getReviewH1(key: string): Promise<ReviewH1CacheRecord | null> {
    const db = getAdminFirestore();
    if (db) {
      const snap = await db.collection('reviewH1Cache').doc(key).get();
      if (snap.exists) {
        const data = snap.data() as ReviewH1CacheRecord;
        this.memReviewH1.set(key, data);
        return data;
      }
    }
    return this.memReviewH1.get(key) ?? null;
  }

  async saveReviewH1(record: ReviewH1CacheRecord): Promise<void> {
    this.memReviewH1.set(record.id, record);
    const db = getAdminFirestore();
    if (!db) return;
    await db
      .collection('reviewH1Cache')
      .doc(record.id)
      .set(record, { merge: true });
  }

  async saveQuestionReport(questionId: string, reason: string): Promise<void> {
    const record = {
      questionId,
      reason,
      reportedAtMs: Date.now(),
    };
    this.memReports.set(questionId, record);
    const db = getAdminFirestore();
    if (!db) return;
    await db.collection('questionReports').doc(questionId).set(record, { merge: true });
  }
}

export const durableStore = new VerujiDurableStore();
