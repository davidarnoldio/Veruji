import 'dotenv/config';
import cors from 'cors';
import express from 'express';
import crypto from 'node:crypto';
import nodemailer from 'nodemailer';
import { GoogleGenAI } from '@google/genai';
import {
  COMPETENCY_CONFIG,
  computeCompetencyScore,
  isCompetencyMode,
  normalizeAssessmentMode,
  validateCompetencyQuestions,
  type Difficulty,
  type StoredQuestion,
} from './scoring.js';
import {
  durableStore,
  verifyFirebaseBearerToken,
  type PersistedAssessmentSession,
} from './store.js';

const app = express();
app.use(cors());
app.use(express.json({ limit: '10mb' }));

function sanitizeEnv(value: string | undefined): string {
  return (value ?? '')
    .replace(/[\u200B-\u200D\uFEFF\r\n]/g, '')
    .trim();
}

const PORT = Number(process.env.PORT ?? 8080);
const rawModel = sanitizeEnv(process.env.GEMINI_MODEL);
const MODEL =
  !rawModel || rawModel === 'gemini-2.5-flash'
    ? 'gemini-3.5-flash-lite'
    : rawModel;
const apiKey = sanitizeEnv(process.env.GEMINI_API_KEY).replace(
  /[^\x21-\x7E]/g,
  '',
);

if (!apiKey) {
  console.warn(
    '[Veruji Backend] GEMINI_API_KEY belum diatur. Atur di backend/.env sebelum memanggil endpoint AI.',
  );
}

const ai = new GoogleGenAI({ apiKey });

// Penyimpanan bank soal lintas pengguna (hemat biaya AI) & batas percobaan.
const questionBank = new Map<string, Array<Omit<StoredQuestion, 'id'>>>();
const attemptLimits = new Map<string, { windowStart: number; count: number }>();

const QUESTION_BANK_MAX_PER_BUCKET = 40;
const ATTEMPT_WINDOW_MS = 60 * 60 * 1000; // 1 jam
const MAX_ATTEMPTS_PER_WINDOW = 10;

const ID_STOP_WORDS = new Set([
  'yang', 'dan', 'di', 'ke', 'dari', 'untuk', 'pada', 'dengan', 'adalah',
  'ini', 'itu', 'atau', 'sebagai', 'dalam', 'akan', 'oleh', 'agar', 'saat',
  'ketika', 'apa', 'bagaimana', 'jelaskan', 'lengkapi', 'kode', 'berikut',
  'sebuah', 'satu', 'cara', 'fungsi', 'mengapa', 'anda', 'kamu',
]);

function extractContentTokens(text: string): string[] {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9\s_]/g, ' ')
    .split(/\s+/)
    .filter((w) => w.length >= 2 && !ID_STOP_WORDS.has(w));
}

function buildBigrams(tokens: string[]): Set<string> {
  const bigrams = new Set<string>();
  for (let i = 0; i < tokens.length - 1; i++) {
    bigrams.add(`${tokens[i]}_${tokens[i + 1]}`);
  }
  return bigrams;
}

function jaccardSimilarity(a: Set<string>, b: Set<string>): number {
  if (a.size === 0 || b.size === 0) return 0;
  let inter = 0;
  for (const item of a) {
    if (b.has(item)) inter += 1;
  }
  const union = a.size + b.size - inter;
  return union === 0 ? 0 : inter / union;
}

/**
 * Verifikasi ketat apakah soal kandidat duplikat atau terlalu mirip/parafrase
 * dari daftar soal yang sudah pernah muncul (lintas bab & lintas percobaan).
 */
function isQuestionDuplicateOrTooSimilar(
  candidate: { prompt: string; codeBefore?: string; codeAfter?: string },
  forbiddenTexts: string[],
): boolean {
  const candPrompt = candidate.prompt.trim().toLowerCase();
  if (!candPrompt) return true;

  const candTokens = extractContentTokens(candPrompt);
  const candSet = new Set(candTokens);
  const candBigrams = buildBigrams(candTokens);
  const candCode = `${candidate.codeBefore ?? ''} ${candidate.codeAfter ?? ''}`
    .trim()
    .toLowerCase();
  const candCodeSet = new Set(extractContentTokens(candCode));

  for (const raw of forbiddenTexts) {
    const other = raw.trim().toLowerCase();
    if (!other) continue;
    if (candPrompt === other) return true;

    const otherTokens = extractContentTokens(other);
    const otherSet = new Set(otherTokens);

    // 1. Kemiripan kata kunci >= 48% -> dianggap parafrase / duplikat
    if (jaccardSimilarity(candSet, otherSet) >= 0.48) {
      return true;
    }

    // 2. Kemiripan frasa 2-kata (bigram) >= 35% -> dianggap duplikat
    const otherBigrams = buildBigrams(otherTokens);
    if (
      candBigrams.size >= 3 &&
      otherBigrams.size >= 3 &&
      jaccardSimilarity(candBigrams, otherBigrams) >= 0.35
    ) {
      return true;
    }

    // 3. Kemiripan potongan kode (untuk soal lengkapi sintaks)
    if (candCodeSet.size >= 4 && jaccardSimilarity(candCodeSet, otherSet) >= 0.65) {
      return true;
    }
  }
  return false;
}

function pickUnseenFromBank(
  bucketKey: string,
  count: number,
  seenPrompts: string[],
): Array<Omit<StoredQuestion, 'id'>> | null {
  const pool = questionBank.get(bucketKey);
  if (!pool || pool.length < count) return null;

  // Saring ketat dengan detektor kemiripan (bukan sekadar exact match)
  const unseen = pool.filter(
    (q) => !isQuestionDuplicateOrTooSimilar(q, seenPrompts),
  );
  if (unseen.length < count) return null;

  const shuffled = [...unseen];
  for (let i = shuffled.length - 1; i > 0; i--) {
    const j = crypto.randomInt(0, i + 1);
    [shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]];
  }

  // Pastikan antar soal di dalam paket yang sama juga tidak saling mirip
  const chosen: Array<Omit<StoredQuestion, 'id'>> = [];
  const chosenPrompts: string[] = [...seenPrompts];
  for (const q of shuffled) {
    if (!isQuestionDuplicateOrTooSimilar(q, chosenPrompts)) {
      chosen.push(q);
      chosenPrompts.push(q.prompt);
      if (chosen.length === count) break;
    }
  }
  return chosen.length === count ? chosen : null;
}

function saveToQuestionBank(
  bucketKey: string,
  questions: Array<Omit<StoredQuestion, 'id'>>,
): void {
  const existing = questionBank.get(bucketKey) ?? [];
  const existingPrompts = existing.map((q) => q.prompt);
  for (const q of questions) {
    if (!isQuestionDuplicateOrTooSimilar(q, existingPrompts)) {
      existing.push(q);
      existingPrompts.push(q.prompt);
    }
  }
  if (existing.length > QUESTION_BANK_MAX_PER_BUCKET) {
    existing.splice(0, existing.length - QUESTION_BANK_MAX_PER_BUCKET);
  }
  questionBank.set(bucketKey, existing);
}

function questionCountFor(level: number, mode: string): number {
  if (isCompetencyMode(mode)) return COMPETENCY_CONFIG.questionCount;
  if (mode === 'daily_quest') return 4;
  if (level <= 3) return 3;
  if (level <= 9) return 4;
  return 5;
}

function difficultyPlanFor(
  level: number,
  adaptiveDifficulty: Difficulty,
  count: number,
  mode = 'tes_belajar',
): Difficulty[] {
  // Spesifikasi resmi Tes Kompeten: 8 soal dengan distribusi wajib 2-4-2
  if (isCompetencyMode(mode)) {
    return ['easy', 'easy', 'medium', 'medium', 'medium', 'medium', 'hard', 'hard'];
  }
  // Standarisasi Proposal Veruji: Level 1 selalu 3 soal (mudah, sedang, sulit).
  if (level === 1 && count === 3) {
    return ['easy', 'medium', 'hard'];
  }
  return Array.from({ length: count }, (_, idx) => {
    if (adaptiveDifficulty === 'easy') {
      return idx < count - 1 ? 'easy' : 'medium';
    }
    if (adaptiveDifficulty === 'medium') {
      return idx === count - 1 ? 'hard' : 'medium';
    }
    return idx === 0 ? 'medium' : 'hard';
  });
}

const generateResponseSchema = {
  type: 'object',
  properties: {
    questions: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          topic: { type: 'string' },
          type: { type: 'string', enum: ['essay', 'syntaxCompletion'] },
          difficulty: { type: 'string', enum: ['easy', 'medium', 'hard'] },
          prompt: { type: 'string' },
          hint: { type: 'string' },
          codeBefore: { type: 'string' },
          codeAfter: { type: 'string' },
          rubric: { type: 'string' },
        },
        required: ['topic', 'type', 'difficulty', 'prompt', 'hint', 'rubric'],
      },
    },
  },
  required: ['questions'],
};

const gradeResponseSchema = {
  type: 'object',
  properties: {
    evaluations: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          questionId: { type: 'string' },
          score: { type: 'integer' },
          isCorrect: { type: 'boolean' },
          feedback: { type: 'string' },
        },
        required: ['questionId', 'score', 'isCorrect', 'feedback'],
      },
    },
  },
  required: ['evaluations'],
};

const interviewResponseSchema = {
  type: 'object',
  properties: {
    contentScore: { type: 'integer' },
    fluencyScore: { type: 'integer' },
    confidenceScore: { type: 'integer' },
    cameraFocusScore: { type: 'integer' },
    feedback: { type: 'string' },
  },
  required: [
    'contentScore',
    'fluencyScore',
    'confidenceScore',
    'cameraFocusScore',
    'feedback',
  ],
};

const cvAnalyzeResponseSchema = {
  type: 'object',
  properties: {
    primaryTrack: {
      type: 'string',
      enum: ['frontend', 'backend', 'mobile', 'uiux'],
    },
    alternativeTrack: {
      type: 'string',
      enum: ['frontend', 'backend', 'mobile', 'uiux'],
    },
    primaryMatchPercent: { type: 'integer' },
    alternativeMatchPercent: { type: 'integer' },
    educationSummary: { type: 'string' },
    experienceSummary: { type: 'string' },
    detectedFieldSummary: { type: 'string' },
    summary: { type: 'string' },
    detectedSkills: {
      type: 'array',
      items: { type: 'string' },
    },
    strengths: {
      type: 'array',
      items: { type: 'string' },
    },
    improvementAreas: {
      type: 'array',
      items: { type: 'string' },
    },
  },
  required: [
    'primaryTrack',
    'alternativeTrack',
    'primaryMatchPercent',
    'alternativeMatchPercent',
    'educationSummary',
    'experienceSummary',
    'detectedFieldSummary',
    'summary',
    'detectedSkills',
    'strengths',
    'improvementAreas',
  ],
};

interface OtpStoreRecord {
  challengeId: string;
  channel: 'google_email';
  target: string;
  codeHash: string;
  salt: string;
  expiresAt: number;
  remainingAttempts: number;
}

const otpChallenges = new Map<string, OtpStoreRecord>();
const otpRateLimits = new Map<string, { lastSentAt: number; count: number }>();

const OTP_TTL_MS = 5 * 60 * 1000; // 5 menit
const OTP_RESEND_COOLDOWN_MS = 60 * 1000; // 60 detik
const OTP_MAX_ATTEMPTS = 5;
const OTP_MAX_RESENDS = 3;
const OTP_SIGNING_SECRET =
  sanitizeEnv(process.env.OTP_SIGNING_SECRET) ||
  apiKey ||
  'veruji-otp-signing-secret-v1';

function hashOtp(code: string, salt: string): string {
  return crypto.createHash('sha256').update(`${salt}:${code}`).digest('hex');
}

function signChallengePayload(payload: object): string {
  const b64 = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const sig = crypto
    .createHmac('sha256', OTP_SIGNING_SECRET)
    .update(b64)
    .digest('base64url');
  return `${b64}.${sig}`;
}

function verifyChallengeToken(token: string): {
  channel: 'google_email';
  target: string;
  codeHash: string;
  salt: string;
  expiresAt: number;
} | null {
  const parts = token.split('.');
  if (parts.length !== 2) return null;
  const [b64, sig] = parts;
  const expected = crypto
    .createHmac('sha256', OTP_SIGNING_SECRET)
    .update(b64)
    .digest('base64url');
  if (sig !== expected) return null;
  try {
    return JSON.parse(Buffer.from(b64, 'base64url').toString('utf8'));
  } catch {
    return null;
  }
}

const SESSION_AES_KEY = crypto
  .createHash('sha256')
  .update(`veruji-session-aes:${OTP_SIGNING_SECRET}`)
  .digest();

/**
 * Mengenkripsi snapshot sesi (termasuk rubrik server-only) memakai AES-256-GCM
 * agar tidak terbaca oleh klien, namun dapat dipulihkan secara deterministik
 * lintas instance Vercel Serverless apabila Firestore Admin belum dikonfigurasi.
 */
function encryptSessionToken(session: PersistedAssessmentSession): string {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', SESSION_AES_KEY, iv);
  const plaintext = JSON.stringify({
    sessionId: session.sessionId,
    userId: session.userId,
    track: session.track,
    level: session.level,
    mode: session.mode,
    configVersion: session.configVersion,
    jobApplicationId: session.jobApplicationId,
    requirementsSnapshot: session.requirementsSnapshot,
    questions: session.questions,
    createdAtMs: session.createdAtMs,
    expiresAtMs: session.expiresAtMs,
  });
  const encrypted = Buffer.concat([
    cipher.update(plaintext, 'utf8'),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return `${iv.toString('base64url')}.${tag.toString('base64url')}.${encrypted.toString('base64url')}`;
}

function decryptSessionToken(token: string): PersistedAssessmentSession | null {
  try {
    const parts = token.split('.');
    if (parts.length !== 3) return null;
    const [ivB64, tagB64, dataB64] = parts;
    const iv = Buffer.from(ivB64, 'base64url');
    const tag = Buffer.from(tagB64, 'base64url');
    const encrypted = Buffer.from(dataB64, 'base64url');
    const decipher = crypto.createDecipheriv('aes-256-gcm', SESSION_AES_KEY, iv);
    decipher.setAuthTag(tag);
    const decrypted = Buffer.concat([
      decipher.update(encrypted),
      decipher.final(),
    ]).toString('utf8');
    const parsed = JSON.parse(decrypted) as Partial<PersistedAssessmentSession>;
    if (!parsed.sessionId || !Array.isArray(parsed.questions)) return null;
    if (parsed.expiresAtMs && Date.now() > parsed.expiresAtMs) return null;
    return {
      sessionId: parsed.sessionId,
      userId: parsed.userId ?? 'anonymous',
      track: parsed.track ?? 'frontend',
      level: parsed.level ?? 1,
      mode: parsed.mode ?? 'learning',
      configVersion: parsed.configVersion ?? COMPETENCY_CONFIG.version,
      jobApplicationId: parsed.jobApplicationId,
      requirementsSnapshot: parsed.requirementsSnapshot,
      questions: parsed.questions,
      status: 'IN_PROGRESS',
      createdAtMs: parsed.createdAtMs ?? Date.now(),
      expiresAtMs: parsed.expiresAtMs ?? Date.now() + 3 * 3600_000,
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
  } catch {
    return null;
  }
}

async function deliverOtpViaGmail(
  toEmail: string,
  code: string,
  purpose: string,
): Promise<void> {
  const user = sanitizeEnv(process.env.GMAIL_USER);
  const pass = sanitizeEnv(process.env.GMAIL_APP_PASSWORD);
  if (!user || !pass) {
    throw new Error(
      'Pengiriman OTP Gmail belum dikonfigurasi (isi GMAIL_USER dan GMAIL_APP_PASSWORD di backend/.env).',
    );
  }

  const isForgotPassword = purpose === 'forgot_password';
  const heading = isForgotPassword
    ? 'VERUJI — Atur Ulang Kata Sandi'
    : 'VERUJI — Kode Verifikasi';
  const intro = isForgotPassword
    ? 'Gunakan kode OTP berikut untuk memverifikasi pengaturan ulang kata sandi akun VERUJI Anda:'
    : 'Gunakan kode OTP berikut untuk melanjutkan pendaftaran akun VERUJI Anda:';

  const transporter = nodemailer.createTransport({
    service: 'gmail',
    auth: { user, pass },
  });

  await transporter.sendMail({
    from: `"VERUJI" <${user}>`,
    to: toEmail,
    subject: isForgotPassword
      ? `${code} adalah kode atur ulang kata sandi VERUJI Anda`
      : `${code} adalah kode verifikasi VERUJI Anda`,
    text:
      `${heading}\n\n` +
      `Kode OTP VERUJI Anda adalah: ${code}\n\n` +
      `Kode berlaku selama 5 menit (maksimal 5 percobaan).\n` +
      `Jangan bagikan kode ini kepada siapa pun.`,
    html: `
      <div style="font-family:sans-serif;max-width:460px;margin:0 auto;padding:24px;background:#FAFAF7;border:1px solid #E8EAE1;border-radius:12px;color:#20251E">
        <h2 style="margin:0 0 8px 0">${heading}</h2>
        <p style="margin:0 0 16px 0;color:#73786E">${intro}</p>
        <div style="font-size:28px;font-weight:700;letter-spacing:6px;padding:14px 18px;background:#DCE8B5;border-radius:10px;text-align:center;color:#20251E">${code}</div>
        <p style="margin:16px 0 0 0;font-size:12px;color:#73786E">Kode berlaku 5 menit (maks. 5 percobaan). Jangan bagikan kode ini kepada siapa pun.</p>
      </div>
    `,
  });
}

app.post('/api/auth/otp/request', async (req, res) => {
  const { target = '', purpose = 'register' } = req.body ?? {};
  const normalizedChannel = 'google_email' as const;
  const normalizedTarget = String(target).trim().toLowerCase();
  if (!normalizedTarget || !normalizedTarget.includes('@')) {
    res.status(400).json({ error: 'Alamat email Gmail yang valid wajib diisi.' });
    return;
  }

  const rateKey = `${normalizedChannel}:${normalizedTarget}`;
  const now = Date.now();
  const rate = otpRateLimits.get(rateKey);
  if (rate) {
    const elapsed = now - rate.lastSentAt;
    if (elapsed < OTP_RESEND_COOLDOWN_MS) {
      const waitSec = Math.ceil((OTP_RESEND_COOLDOWN_MS - elapsed) / 1000);
      res.status(429).json({
        error: `Tunggu ${waitSec} detik sebelum mengirim ulang kode OTP.`,
      });
      return;
    }
    if (rate.count >= OTP_MAX_RESENDS && elapsed < 15 * 60 * 1000) {
      res.status(429).json({
        error: `Batas pengiriman ulang OTP (${OTP_MAX_RESENDS}x) tercapai. Coba lagi nanti.`,
      });
      return;
    }
  }

  const code = String(crypto.randomInt(100000, 1000000));
  const salt = crypto.randomBytes(12).toString('hex');
  const expiresAt = now + OTP_TTL_MS;
  const codeHash = hashOtp(code, salt);
  const challengeId = signChallengePayload({
    channel: normalizedChannel,
    target: normalizedTarget,
    codeHash,
    salt,
    expiresAt,
  });

  try {
    await deliverOtpViaGmail(normalizedTarget, code, String(purpose));
  } catch (err) {
    const message =
      err instanceof Error ? err.message : 'Gagal mengirim kode OTP ke Gmail.';
    res.status(503).json({ error: message });
    return;
  }

  otpChallenges.set(challengeId, {
    challengeId,
    channel: normalizedChannel,
    target: normalizedTarget,
    codeHash,
    salt,
    expiresAt,
    remainingAttempts: OTP_MAX_ATTEMPTS,
  });

  otpRateLimits.set(rateKey, {
    lastSentAt: now,
    count: rate && now - rate.lastSentAt < 15 * 60 * 1000 ? rate.count + 1 : 1,
  });

  // Kode OTP TIDAK pernah dikembalikan ke aplikasi — pengguna wajib mengecek Gmail.
  res.json({
    challengeId,
    channel: normalizedChannel,
    purpose,
    expiresInSeconds: 300,
    resendCooldownSeconds: 60,
    maxAttempts: OTP_MAX_ATTEMPTS,
  });
});

app.post('/api/auth/otp/verify', (req, res) => {
  const { challengeId = '', code = '' } = req.body ?? {};
  const token = String(challengeId);
  let record = otpChallenges.get(token);

  // Dukungan stateless serverless (Vercel): pulihkan tantangan terverifikasi HMAC jika instance baru.
  if (!record) {
    const decoded = verifyChallengeToken(token);
    if (decoded) {
      record = {
        challengeId: token,
        channel: decoded.channel,
        target: decoded.target,
        codeHash: decoded.codeHash,
        salt: decoded.salt,
        expiresAt: decoded.expiresAt,
        remainingAttempts: OTP_MAX_ATTEMPTS,
      };
      otpChallenges.set(token, record);
    }
  }

  if (!record) {
    res.status(404).json({
      verified: false,
      expired: true,
      remainingAttempts: 0,
      error: 'Sesi OTP tidak ditemukan atau sudah kedaluwarsa.',
    });
    return;
  }

  if (Date.now() > record.expiresAt) {
    otpChallenges.delete(record.challengeId);
    res.status(410).json({
      verified: false,
      expired: true,
      remainingAttempts: 0,
      error: 'Kode OTP sudah kedaluwarsa (melebihi 5 menit). Minta kode baru.',
    });
    return;
  }

  if (record.remainingAttempts <= 0) {
    otpChallenges.delete(record.challengeId);
    res.status(429).json({
      verified: false,
      lockedOut: true,
      remainingAttempts: 0,
      error: 'Batas 5 percobaan telah habis. Silakan minta kode OTP baru.',
    });
    return;
  }

  const candidateHash = hashOtp(String(code).trim(), record.salt);
  if (candidateHash === record.codeHash) {
    otpChallenges.delete(record.challengeId);
    res.json({
      verified: true,
      remainingAttempts: record.remainingAttempts,
    });
    return;
  }

  record.remainingAttempts -= 1;
  const lockedOut = record.remainingAttempts <= 0;
  if (lockedOut) {
    otpChallenges.delete(record.challengeId);
  }
  res.status(400).json({
    verified: false,
    lockedOut,
    remainingAttempts: record.remainingAttempts,
    error: lockedOut
      ? 'Kode salah 5 kali. Kode OTP dibatalkan — silakan minta kode baru.'
      : `Kode OTP salah. Sisa percobaan: ${record.remainingAttempts} dari ${OTP_MAX_ATTEMPTS}.`,
  });
});

app.get('/', (_req, res) => {
  res.json({
    ok: true,
    service: 'VERUJI AI & Auth API',
    status: 'running',
    webApp: 'https://veruji-gdgoc-app.web.app',
    health: '/health',
  });
});

app.get('/health', (_req, res) => {
  res.json({
    ok: true,
    service: 'veruji-backend',
    geminiConfigured: Boolean(apiKey),
    model: MODEL,
    storage: durableStore.statusSummary,
  });
});

app.get('/api/time/utc', (_req, res) => {
  const now = new Date();
  const utcDateKey = now.toISOString().slice(0, 10);
  const nextReset = new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1, 0, 0, 0, 0),
  );
  res.json({
    utcIso: now.toISOString(),
    utcDateKey,
    unixMs: now.getTime(),
    nextUtcResetIso: nextReset.toISOString(),
  });
});

app.post('/api/jobs/analyze', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const {
      companyName = '',
      position = '',
      track = 'frontend',
      requirementsText = '',
    } = req.body ?? {};

    const cleanedText = String(requirementsText).trim();
    if (!cleanedText) {
      res.status(400).json({ error: 'Deskripsi/kriteria lowongan wajib diisi.' });
      return;
    }

    const jobAnalyzeSchema = {
      type: 'object',
      properties: {
        position: { type: 'string' },
        track: { type: 'string', enum: ['frontend', 'backend', 'mobile', 'uiux'] },
        summary: { type: 'string' },
        technicalCompetencies: { type: 'array', items: { type: 'string' } },
        theoreticalCompetencies: { type: 'array', items: { type: 'string' } },
        practicalSkills: { type: 'array', items: { type: 'string' } },
        languages: { type: 'array', items: { type: 'string' } },
        frameworks: { type: 'array', items: { type: 'string' } },
        responsibilities: { type: 'array', items: { type: 'string' } },
        coreTestTopics: { type: 'array', items: { type: 'string' } },
      },
      required: [
        'position',
        'track',
        'summary',
        'technicalCompetencies',
        'theoreticalCompetencies',
        'practicalSkills',
        'languages',
        'frameworks',
        'responsibilities',
        'coreTestTopics',
      ],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah analis karier TI VERUJI. Analisis informasi lowongan pekerjaan berikut secara terstruktur dalam bahasa Indonesia.',
        `Perusahaan: ${companyName || 'Tidak disebutkan'}`,
        `Posisi: ${position || 'Tidak disebutkan'}`,
        `Bidang awal: ${track}`,
        `Deskripsi & persyaratan lowongan:\n${cleanedText}`,
        'Ekstrak kompetensi teknis, kompetensi teori, kemampuan praktis, bahasa pemrograman, framework, tanggung jawab, dan kompetensi utama yang wajib diuji pada Tes Kompeten.',
      ].join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: jobAnalyzeSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[jobs/analyze]', err);
    res.status(503).json({
      error: 'Layanan analisis lowongan AI sedang tidak tersedia. Silakan coba lagi.',
    });
  }
});

app.post('/api/jobs/scan-screenshot', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const { fileName = 'lowongan.jpg', mimeType = 'image/jpeg', base64Data = '' } =
      req.body ?? {};

    if (!base64Data) {
      res.status(400).json({ error: 'Foto lowongan tidak boleh kosong.' });
      return;
    }

    const jobScanSchema = {
      type: 'object',
      properties: {
        companyName: { type: 'string' },
        position: { type: 'string' },
        track: { type: 'string', enum: ['frontend', 'backend', 'mobile', 'uiux'] },
        requirementsSummary: { type: 'string' },
        keyRequirements: {
          type: 'array',
          items: { type: 'string' },
        },
      },
      required: [
        'companyName',
        'position',
        'track',
        'requirementsSummary',
        'keyRequirements',
      ],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        {
          inlineData: {
            mimeType: String(mimeType),
            data: String(base64Data),
          },
        },
        [
          'Kamu adalah asisten karier TI Veruji. Pindai foto/screenshot lowongan kerja ini secara detail.',
          `Nama berkas: ${fileName}.`,
          'Ekstrak dalam bahasa Indonesia:',
          '1. companyName: nama perusahaan yang membuka lowongan.',
          '2. position: nama posisi/jabatan yang dilamar.',
          '3. track: bidang paling relevan (frontend, backend, mobile, atau uiux).',
          '4. requirementsSummary: ringkasan padat 2 kalimat seluruh syarat teknis & pengalaman yang diminta perusahaan.',
          '5. keyRequirements: 4 sampai 6 poin syarat spesifik yang tercantum di lowongan (mis. teknologi, framework, pengalaman, tools).',
        ].join('\n'),
      ],
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: jobScanSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[jobs/scan-screenshot]', err);
    res.status(500).json({ error: 'Gagal memindai foto lowongan kerja.' });
  }
});

app.post('/api/cv/analyze', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const { fileName = 'CV.pdf', mimeType = 'application/pdf', base64Data = '' } =
      req.body ?? {};

    if (!base64Data) {
      res.status(400).json({ error: 'Berkas CV tidak boleh kosong.' });
      return;
    }

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        {
          inlineData: {
            mimeType: String(mimeType),
            data: String(base64Data),
          },
        },
        [
          'Kamu adalah karier asesor & senior tech recruiter Veruji. Lakukan pemindaian CV secara MENDALAM dan DETAIL terhadap dokumen ini.',
          `Nama berkas: ${fileName}.`,
          'Gunakan bahasa Indonesia yang jelas, objektif, dan profesional.',
          'Instruksi keluaran:',
          '1. primaryTrack & alternativeTrack (harus berbeda): pilih dari frontend, backend, mobile, uiux.',
          '2. primaryMatchPercent (65-98) & alternativeMatchPercent (55-85) berdasarkan bukti nyata di CV.',
          '3. educationSummary: ringkas latar pendidikan/jurusan/sertifikasi yang terbaca di CV (atau nyatakan bila belum tercantum).',
          '4. experienceSummary: ringkas pengalaman kerja, magang, organisasi, atau proyek nyata yang terbaca di CV.',
          '5. detectedFieldSummary: tuliskan ringkasan khusus 2-3 kalimat tentang BIDANG TI yang terdeteksi di dalam CV (pola teknologi, jenis proyek yang dikerjakan, dan kecocokan peran juniornya).',
          '6. summary: ringkasan eksekutif 2 kalimat tentang kesiapan karier pendaftar secara keseluruhan.',
          '7. detectedSkills: ekstrak 4 sampai 8 keterampilan teknis/alat nyata yang muncul di CV.',
          '8. strengths: 2 sampai 3 keunggulan konkret yang terlihat di CV.',
          '9. improvementAreas: 2 sampai 3 celah skill/portofolio yang perlu diperkuat sebelum melamar kerja.',
        ].join('\n'),
      ],
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: cvAnalyzeResponseSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[cv/analyze]', err);
    res.status(500).json({ error: 'Gagal menganalisis berkas CV melalui Gemini API.' });
  }
});

app.post('/api/assessment/generate', async (req, res) => {
  try {
    const {
      track = 'frontend',
      level = 1,
      mode = 'tes_kompeten',
      adaptiveDifficulty = 'medium',
      retrainTopics = [],
      seenQuestionPrompts = [],
      targetJobRequirements = '',
      moduleMaterialContext = '',
      userId = '',
    } = req.body ?? {};

    // Batasi percobaan per pengguna/IP (maks. 10x/jam) untuk menjaga biaya AI.
    const rateKey = String(userId || req.ip || 'anonymous');
    const now = Date.now();
    const entry = attemptLimits.get(rateKey);
    if (entry && now - entry.windowStart < ATTEMPT_WINDOW_MS) {
      if (entry.count >= MAX_ATTEMPTS_PER_WINDOW) {
        res.status(429).json({
          error:
            'Batas percobaan tes per jam tercapai (maks. 10 kali/jam). Istirahat sejenak lalu coba lagi.',
        });
        return;
      }
      entry.count += 1;
    } else {
      attemptLimits.set(rateKey, { windowStart: now, count: 1 });
    }

    const count = questionCountFor(Number(level), String(mode));
    const plan = difficultyPlanFor(
      Number(level),
      adaptiveDifficulty as Difficulty,
      count,
      String(mode),
    );
    const isFinalExam = isCompetencyMode(String(mode));

    const bucketKey = `${track}:L${level}:${mode}:${adaptiveDifficulty}`;
    const hasCustomContext =
      String(targetJobRequirements).trim().length > 0 ||
      (Array.isArray(retrainTopics) && retrainTopics.length > 0);
    const seenList = Array.isArray(seenQuestionPrompts)
      ? seenQuestionPrompts.map((s) => String(s))
      : [];

    // 1. Coba layani dari bank soal lintas pengguna (0 biaya AI) jika tersedia soal yang belum pernah dilihat user.
    let rawQuestions: Array<Omit<StoredQuestion, 'id'>> | null = null;
    let source: 'question_bank' | 'gemini_ai' = 'gemini_ai';
    if (!hasCustomContext) {
      rawQuestions = pickUnseenFromBank(bucketKey, count, seenList);
      if (rawQuestions) {
        source = 'question_bank';
      }
    }

    // 2. Jika bank soal belum cukup untuk pengguna ini, buat soal baru via Gemini API
    //    disertai verifikasi pasca-generasi ketat + regenerasi otomatis bila ada duplikat/parafrase.
    if (!rawQuestions) {
      if (!apiKey) {
        res.status(503).json({
          error: 'GEMINI_API_KEY belum dikonfigurasi di server.',
        });
        return;
      }

      const verifiedQuestions: Array<Omit<StoredQuestion, 'id'>> = [];
      const forbiddenList: string[] = [...seenList];

      for (let pass = 0; pass < 3 && verifiedQuestions.length < count; pass++) {
        const needed = count - verifiedQuestions.length;
        const remainingPlan = plan.slice(
          verifiedQuestions.length,
          verifiedQuestions.length + needed,
        );

        const prompt = [
          'Kamu adalah pembuat soal asesmen karier TI untuk aplikasi Veruji dalam bahasa Indonesia.',
          isFinalExam
            ? `UJIAN TES KOMPETEN AKHIR (8 soal, 90 menit: 2 Mudah 10 mnt, 4 Sedang 30 mnt, 2 Sulit 50 mnt). Bidang: ${track}.`
            : `Bidang karier: ${track}. Bab/Level AKTIF: ${level} dari 10. Mode: ${mode}.`,
          `Buat tepat ${needed} soal BARU & UNIK dengan urutan tingkat kesulitan: ${remainingPlan.join(', ')}.`,
          `ID variasi acak sesi: ${crypto.randomUUID()} (percobaan verifikasi #${pass + 1}).`,
          'ATURAN WAJIB (SANGAT KETAT):',
          '- HANYA gunakan tipe "essay" atau "syntaxCompletion" (JANGAN pernah membuat pilihan ganda).',
          '- Untuk "syntaxCompletion", isi codeBefore dan codeAfter dengan potongan kode realistis di mana pengguna cukup melengkapi bagian sintaks yang kosong.',
          '- Untuk "essay", kosongkan codeBefore dan codeAfter.',
          '- Sertakan "rubric" penilaian objektif yang jelas untuk setiap soal.',
          isFinalExam
            ? '- KHUSUS TES KOMPETEN AKHIR: Semua soal WAJIB disusun MURNI berdasarkan analisis kriteria lowongan kerja yang diinputkan pengguna (BUKAN dari modul pembelajaran). Soal tingkat "hard" (Sulit) harus menguji skenario produksi nyata yang menjadi penentu utama kelulusan kompeten.'
            : `- FOKUS KHUSUS BAB/LEVEL ${level}: Jangan membuat soal umum yang biasanya muncul di bab/level lain; fokus spesifik pada materi bab ${level} ini saja.`,
          !isFinalExam && moduleMaterialContext
            ? `- WAJIB SELARAS DENGAN MATERI BAB ${level} BERIKUT:\n${moduleMaterialContext}`
            : '',
          retrainTopics.length > 0
            ? `- Sisipkan sudut pandang/kasus BARU untuk topik latihan ulang: ${retrainTopics.join(', ')}.`
            : '',
          targetJobRequirements
            ? `- KRITERIA LOWONGAN KERJA TARGET (ACUAN UTAMA SOAL): ${targetJobRequirements}.`
            : '',
          forbiddenList.length > 0
            ? `- DILARANG KERAS mengulang, memparafrase, atau memakai skenario/pertanyaan yang mirip dengan daftar soal yang SUDAH PERNAH MUNCUL lintas bab berikut (${forbiddenList.length} soal):\n${forbiddenList.slice(-35).map((p, idx) => `${idx + 1}. ${p}`).join('\n')}`
            : '',
        ]
          .filter(Boolean)
          .join('\n');

        const response = await ai.models.generateContent({
          model: MODEL,
          contents: prompt,
          config: {
            temperature: 0.9,
            responseMimeType: 'application/json',
            responseJsonSchema: generateResponseSchema,
          },
        });

        const parsed = JSON.parse(response.text ?? '{}') as {
          questions?: Array<Omit<StoredQuestion, 'id'>>;
        };

        const batch = parsed.questions ?? [];
        for (const candidate of batch) {
          if (verifiedQuestions.length >= count) break;
          // Verifikasi pasca-generasi: tolak jika duplikat atau terlalu mirip dengan bab lain / sesi sebelumnya!
          if (!isQuestionDuplicateOrTooSimilar(candidate, forbiddenList)) {
            verifiedQuestions.push(candidate);
            forbiddenList.push(candidate.prompt);
          } else {
            // Tambahkan kandidat yang ditolak ke daftar terlarang agar pass berikutnya tidak mengulanginya.
            forbiddenList.push(candidate.prompt);
          }
        }
      }

      const normalizedMode = normalizeAssessmentMode(String(mode));
      if (
        (normalizedMode === 'competency' && verifiedQuestions.length < count) ||
        verifiedQuestions.length === 0
      ) {
        res.status(502).json({
          error:
            'Soal ujian belum berhasil disiapkan secara lengkap. Silakan coba kembali.',
        });
        return;
      }

      rawQuestions = verifiedQuestions;
      if (!hasCustomContext) {
        saveToQuestionBank(bucketKey, rawQuestions);
      }
    }

    const sessionId = crypto.randomUUID();
    const normalizedMode = normalizeAssessmentMode(String(mode));
    const storedQuestions: StoredQuestion[] = rawQuestions.map((q, index) => ({
      id: `${sessionId}_q${index + 1}`,
      topic: q.topic,
      type: q.type,
      difficulty: plan[index] ?? q.difficulty,
      prompt: q.prompt,
      hint: q.hint,
      codeBefore: q.codeBefore || undefined,
      codeAfter: q.codeAfter || undefined,
      rubric: q.rubric,
    }));

    if (normalizedMode === 'competency') {
      const validation = validateCompetencyQuestions(storedQuestions);
      if (!validation.valid) {
        res.status(502).json({
          error:
            'Soal ujian belum berhasil disiapkan secara lengkap. Silakan coba kembali.',
          detail: validation.reason,
        });
        return;
      }
    }

    const nowMs = Date.now();
    const verifiedUid = await verifyFirebaseBearerToken(req.headers.authorization);
    const persistedSession: PersistedAssessmentSession = {
      sessionId,
      userId: verifiedUid || String(userId || 'anonymous'),
      track: String(track),
      level: Number(level),
      mode: normalizedMode,
      configVersion: COMPETENCY_CONFIG.version,
      jobApplicationId: req.body?.jobApplicationId
        ? String(req.body.jobApplicationId)
        : undefined,
      requirementsSnapshot: String(targetJobRequirements || ''),
      questions: storedQuestions,
      // Status READY: waktu resmi kelompok BELUM dimulai sampai pengguna memanggil group-start!
      status: 'READY',
      createdAtMs: nowMs,
      expiresAtMs: nowMs + 3 * 60 * 60 * 1000, // 3 jam mencakup ujian + retry grading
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
    const saveRes = await durableStore.saveSession(persistedSession);
    const sessionToken = encryptSessionToken(persistedSession);

    // Kirim soal ke Flutter TANPA rubrik/kunci jawaban (sessionToken terenkripsi AES-256-GCM).
    res.json({
      sessionId,
      sessionToken,
      source,
      status: persistedSession.status,
      savedPermanently: saveRes.persisted,
      configVersion: COMPETENCY_CONFIG.version,
      serverStartedAtUtc: new Date(nowMs).toISOString(),
      groupTiming: persistedSession.groups,
      questions: storedQuestions.map(
        ({ rubric: _rubric, ...clientQuestion }) => clientQuestion,
      ),
    });
  } catch (err) {
    console.error('[generate]', err);
    res.status(500).json({ error: 'Gagal membuat soal adaptif dari Gemini API.' });
  }
});

// Pemulihan sesi aktif tanpa membocorkan rubrik penilaian internal.
app.get('/api/assessment/session/:sessionId', async (req, res) => {
  const session = await durableStore.getSession(String(req.params.sessionId));
  if (!session) {
    res.status(404).json({ error: 'Sesi tes tidak ditemukan.' });
    return;
  }
  res.json({
    sessionId: session.sessionId,
    status: session.status,
    mode: session.mode,
    level: session.level,
    currentQuestionIndex: session.currentQuestionIndex,
    currentGroup: session.currentGroup,
    groups: session.groups,
    drafts: session.drafts,
    warningCount: session.warningCount,
    serverNowMs: Date.now(),
    gradedResult: session.gradedResult ?? null,
    questions: session.questions.map(
      ({ rubric: _rubric, ...clientQuestion }) => clientQuestion,
    ),
  });
});

// Autosave draft jawaban berbasis revision (atomik via Firestore transaction + conflict detection).
app.post('/api/assessment/session/draft', async (req, res) => {
  const {
    sessionId,
    questionId,
    answer = '',
    revision = 1,
    currentQuestionIndex,
  } = req.body ?? {};
  const outcome = await durableStore.saveDraft(
    String(sessionId),
    {
      questionId: String(questionId),
      answer: String(answer),
      revision: Number(revision) || 1,
      updatedAtMs: Date.now(),
    },
    typeof currentQuestionIndex === 'number' ? currentQuestionIndex : undefined,
  );
  if (!outcome.saved) {
    const status = outcome.conflict || outcome.reason === 'group_locked' ? 409 : 404;
    res.status(status).json({
      saved: false,
      savedPermanently: false,
      conflict: Boolean(outcome.conflict),
      reason: outcome.reason ?? 'session_not_found',
      error: outcome.reason ?? 'Sesi tidak ditemukan.',
    });
    return;
  }
  res.json({
    saved: true,
    savedPermanently: outcome.persisted,
    reason: outcome.reason ?? 'saved',
    serverNowMs: Date.now(),
  });
});

// Pencatatan resmi awal kelompok kesulitan (idempoten, server-authoritative deadline).
app.post('/api/assessment/session/group-start', async (req, res) => {
  const { sessionId, difficulty } = req.body ?? {};
  const diff = String(difficulty) as Difficulty;
  if (!['easy', 'medium', 'hard'].includes(diff)) {
    res.status(400).json({ error: 'Kelompok kesulitan tidak valid.' });
    return;
  }
  const nowMs = Date.now();
  const group = await durableStore.startGroup(String(sessionId), diff, nowMs);
  if (!group) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  res.json({
    difficulty: diff,
    startedAtMs: group.startedAtMs,
    deadlineAtMs: group.deadlineAtMs,
    locked: group.locked,
    serverNowMs: nowMs,
  });
});

// Penutupan atomik kelompok kesulitan dengan durasi resmi berdasarkan timestamp server.
app.post('/api/assessment/session/group-submit', async (req, res) => {
  const { sessionId, difficulty, answers = [] } = req.body ?? {};
  const diff = String(difficulty) as Difficulty;
  if (!['easy', 'medium', 'hard'].includes(diff)) {
    res.status(400).json({ error: 'Kelompok kesulitan tidak valid.' });
    return;
  }
  const nowMs = Date.now();
  const group = await durableStore.submitGroup(
    String(sessionId),
    diff,
    Array.isArray(answers) ? answers : [],
    nowMs,
  );
  if (!group) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  res.json({
    difficulty: diff,
    locked: true,
    officialElapsedMs: group.officialElapsedMs,
    bonusEligible:
      (group.officialElapsedMs ?? Number.MAX_SAFE_INTEGER) <
      COMPETENCY_CONFIG.groups[diff].bonusThresholdMs,
    serverNowMs: nowMs,
  });
});

// Pencatatan insiden proctoring terdeduplikasi berdasarkan incidentId.
app.post('/api/assessment/session/incident', async (req, res) => {
  const { sessionId, incidentId, reason = '', durationMs = 0 } = req.body ?? {};
  const result = await durableStore.recordIncident(String(sessionId), {
    incidentId: String(incidentId || crypto.randomUUID()),
    reason: String(reason),
    occurredAtMs: Date.now(),
    durationMs: Number(durationMs) || 0,
  });
  if (!result) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  res.json(result);
});

app.post('/api/assessment/grade', async (req, res) => {
  try {
    const {
      sessionId,
      sessionToken = '',
      answers = [],
      groupElapsedMs = {},
      disqualified = false,
    } = req.body ?? {};
    let session = await durableStore.getSession(String(sessionId));
    if (!session && typeof sessionToken === 'string' && sessionToken.trim()) {
      const recovered = decryptSessionToken(sessionToken.trim());
      if (recovered && recovered.sessionId === String(sessionId)) {
        session = recovered;
        await durableStore.saveSession(session);
      }
    }
    if (!session) {
      res.status(404).json({ error: 'Sesi tes tidak ditemukan atau sudah kedaluwarsa.' });
      return;
    }

    // Atomic claim: mencegah 2 request grading paralel memanggil Gemini ganda atau menggandakan hasil.
    const claim = await durableStore.claimGrading(session.sessionId);
    if (claim.outcome === 'already_graded' && claim.session?.gradedResult) {
      res.json(claim.session.gradedResult);
      return;
    }
    if (claim.outcome === 'already_processing') {
      res.status(202).json({
        processing: true,
        message: 'Penilaian sedang diproses. Mohon tunggu beberapa detik.',
      });
      return;
    }
    if (claim.session) {
      session = claim.session;
    }

    // Simpan jawaban terbaru ke sesi HANYA untuk kelompok yang belum dikunci (tidak menimpa kelompok terkunci).
    const nowMs = Date.now();
    for (const item of answers) {
      if (item?.questionId) {
        const q = session.questions.find((x) => x.id === String(item.questionId));
        if (q && session.groups[q.difficulty]?.locked && session.drafts[q.id]) {
          continue;
        }
        session.drafts[String(item.questionId)] = {
          questionId: String(item.questionId),
          answer: String(item.answer ?? ''),
          revision: Number(item.revision ?? 99999),
          updatedAtMs: nowMs,
        };
      }
    }
    const saveSubmit = await durableStore.saveSession(session);

    if (!apiKey) {
      session.status = 'PENDING_GRADING';
      const pendingSave = await durableStore.saveSession(session);
      res.status(503).json({
        pendingGrading: true,
        savedPermanently: pendingSave.persisted || saveSubmit.persisted,
        error: 'GEMINI_API_KEY belum dikonfigurasi di server.',
      });
      return;
    }

    const answerMap = new Map<
      string,
      { answer: string; elapsedSeconds: number; timedOut: boolean }
    >();
    for (const item of answers) {
      answerMap.set(String(item.questionId), {
        answer: String(item.answer ?? ''),
        elapsedSeconds: Number(item.elapsedSeconds ?? 0),
        timedOut: Boolean(item.timedOut),
      });
    }
    for (const [qId, draft] of Object.entries(session.drafts)) {
      if (!answerMap.has(qId)) {
        answerMap.set(qId, {
          answer: draft.answer,
          elapsedSeconds: 0,
          timedOut: false,
        });
      }
    }

    const isFinalExam = isCompetencyMode(session.mode);
    const isSessionDisqualified =
      Boolean(disqualified) || session.warningCount >= 3;

    if (isSessionDisqualified && isFinalExam) {
      const breakdown = computeCompetencyScore({
        easyCorrectCount: 0,
        easyElapsedMs:
          session.groups.easy.officialElapsedMs ??
          Number(groupElapsedMs.easy ?? 0),
        mediumCorrectCount: 0,
        mediumElapsedMs:
          session.groups.medium.officialElapsedMs ??
          Number(groupElapsedMs.medium ?? 0),
        hardCorrectCount: 0,
        hardElapsedMs:
          session.groups.hard.officialElapsedMs ??
          Number(groupElapsedMs.hard ?? 0),
        disqualified: true,
      });
      const resultPayload = {
        sessionId: session.sessionId,
        level: session.level,
        score: 0,
        actualScore: 0,
        formattedScore: '0.00',
        passed: false,
        disqualified: true,
        isFinalCompetencyExam: true,
        scoreBreakdown: breakdown,
        completedAtUtc: new Date().toISOString(),
        nextRecommendedDifficulty: 'medium',
        evaluations: [],
      };
      session.status = 'DISQUALIFIED';
      session.finalizedAtMs = Date.now();
      session.gradedResult = resultPayload;
      await durableStore.saveSession(session);
      res.json(resultPayload);
      return;
    }

    const gradingInput = session.questions.map((q) => {
      const userAns = answerMap.get(q.id);
      return {
        questionId: q.id,
        topic: q.topic,
        type: q.type,
        difficulty: q.difficulty,
        prompt: q.prompt,
        rubric: q.rubric,
        userAnswer: userAns?.answer ?? '',
        timedOut: userAns?.timedOut ?? false,
      };
    });

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Nilai setiap jawaban kandidat secara objektif (0-100) berdasarkan rubrik server berikut.',
        'Jika userAnswer kosong, WAJIB beri skor 0 dan isCorrect false.',
        'Jawaban dianggap isCorrect true HANYA jika memenuhi kriteria kebenaran rubrik (skor >= 80).',
        'Kembalikan TEPAT satu evaluasi untuk setiap questionId yang diberikan tanpa duplikat.',
        'Berikan feedback singkat 1 kalimat dalam bahasa Indonesia.',
        JSON.stringify(gradingInput),
      ].join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: gradeResponseSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      evaluations?: Array<{
        questionId: string;
        score: number;
        isCorrect: boolean;
        feedback: string;
      }>;
    };

    const rawEvals = parsed.evaluations ?? [];
    const expectedIds = new Set(session.questions.map((q) => q.id));
    const evalMap = new Map<
      string,
      { questionId: string; score: number; isCorrect: boolean; feedback: string }
    >();
    for (const e of rawEvals) {
      if (!expectedIds.has(e.questionId) || evalMap.has(e.questionId)) continue;
      const ans = answerMap.get(e.questionId);
      const isEmpty = !ans || ans.answer.trim().length === 0;
      evalMap.set(e.questionId, {
        questionId: e.questionId,
        score: isEmpty ? 0 : Math.max(0, Math.min(100, Math.round(e.score))),
        isCorrect: isEmpty ? false : Boolean(e.isCorrect),
        feedback: String(e.feedback ?? ''),
      });
    }

    if (evalMap.size !== session.questions.length) {
      session.status = 'PENDING_GRADING';
      const pendingSave = await durableStore.saveSession(session);
      res.status(503).json({
        pendingGrading: true,
        savedPermanently: pendingSave.persisted,
        error:
          'Hasil evaluasi AI belum lengkap. Jawaban Anda tersimpan dan dapat dinilai ulang.',
      });
      return;
    }

    const evals = session.questions.map((q) => evalMap.get(q.id)!);

    if (isFinalExam) {
      let easyCorrect = 0;
      let mediumCorrect = 0;
      let hardCorrect = 0;
      let easyFallbackMs = 0;
      let mediumFallbackMs = 0;
      let hardFallbackMs = 0;

      for (const q of session.questions) {
        const ev = evalMap.get(q.id);
        const ans = answerMap.get(q.id);
        const elapsedMs = Math.max(0, (ans?.elapsedSeconds ?? 0) * 1000);
        if (q.difficulty === 'easy') {
          easyFallbackMs += elapsedMs;
          if (ev?.isCorrect) easyCorrect += 1;
        } else if (q.difficulty === 'medium') {
          mediumFallbackMs += elapsedMs;
          if (ev?.isCorrect) mediumCorrect += 1;
        } else {
          hardFallbackMs += elapsedMs;
          if (ev?.isCorrect) hardCorrect += 1;
        }
      }

      // SERVER-AUTHORITATIVE BONUS: Gunakan HANYA officialElapsedMs milik server.
      // Jika durasi resmi server tidak tersedia (kelompok belum ditutup resmi), gunakan
      // batas maksimum kelompok (tidak memberikan bonus gratis dari jam client!).
      const breakdown = computeCompetencyScore({
        easyCorrectCount: easyCorrect,
        easyElapsedMs:
          session.groups.easy.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.easy.durationSeconds * 1000,
        mediumCorrectCount: mediumCorrect,
        mediumElapsedMs:
          session.groups.medium.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.medium.durationSeconds * 1000,
        hardCorrectCount: hardCorrect,
        hardElapsedMs:
          session.groups.hard.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.hard.durationSeconds * 1000,
        disqualified: false,
      });

      const resultPayload = {
        sessionId: session.sessionId,
        level: session.level,
        score: Math.round(breakdown.actualFinalScore),
        actualScore: breakdown.actualFinalScore,
        formattedScore: breakdown.formattedFinalScore,
        passed: breakdown.passed,
        disqualified: false,
        isFinalCompetencyExam: true,
        hardGroupPassed:
          breakdown.hard.correctCount ===
          COMPETENCY_CONFIG.groups.hard.questionCount,
        scoreBreakdown: breakdown,
        completedAtUtc: new Date().toISOString(),
        nextRecommendedDifficulty: breakdown.passed ? 'hard' : 'medium',
        evaluations: evals,
      };
      session.status = 'GRADED';
      session.finalizedAtMs = Date.now();
      session.gradedResult = resultPayload;
      await durableStore.saveSession(session);
      res.json(resultPayload);
      return;
    }

    // Tes Belajar (Bab 1-10): passing grade 85.
    const totalScore =
      evals.length === 0
        ? 0
        : Math.round(
            evals.reduce((sum, e) => sum + e.score, 0) / evals.length,
          );
    const passed = totalScore >= 85;

    const slowOrTimeoutCount = session.questions.filter((q) => {
      const limit = q.difficulty === 'easy' ? 60 : q.difficulty === 'medium' ? 90 : 120;
      const ans = answerMap.get(q.id);
      return !ans || ans.timedOut || ans.elapsedSeconds > limit * 0.75;
    }).length;

    const nextRecommendedDifficulty: Difficulty =
      totalScore >= 90 && slowOrTimeoutCount === 0
        ? 'hard'
        : totalScore >= 70
          ? 'medium'
          : 'easy';

    const learningPayload = {
      sessionId: session.sessionId,
      level: session.level,
      score: totalScore,
      actualScore: totalScore,
      formattedScore: String(totalScore),
      passed,
      isFinalCompetencyExam: false,
      hardGroupPassed: null,
      completedAtUtc: new Date().toISOString(),
      nextRecommendedDifficulty,
      evaluations: evals,
    };
    session.status = 'GRADED';
    session.finalizedAtMs = Date.now();
    session.gradedResult = learningPayload;
    await durableStore.saveSession(session);
    res.json(learningPayload);
  } catch (err) {
    console.error('[grade]', err);
    res.status(503).json({
      pendingGrading: true,
      savedPermanently: true,
      error: 'Layanan penilaian AI sedang tidak tersedia. Jawaban Anda tetap aman.',
    });
  }
});

// Personalisasi Daily Quest berbasis AI (idempoten per user + jobApplicationId + utcDateKey).
app.post('/api/daily-quest/generate', async (req, res) => {
  try {
    const {
      userId = 'anonymous',
      jobApplicationId = '',
      track = 'frontend',
      companyName = '',
      position = '',
      targetJobRequirements = '',
      weakTopics = [],
      missedUtcDays = 0,
      questionCount = 4,
    } = req.body ?? {};

    if (!String(jobApplicationId).trim()) {
      res.status(400).json({ error: 'jobApplicationId wajib diisi untuk Daily Quest.' });
      return;
    }

    const now = new Date();
    const utcDateKey = now.toISOString().slice(0, 10);
    const assignmentId = `${String(userId)}_${String(jobApplicationId)}_${utcDateKey}`;

    const existing = await durableStore.getDailyQuestAssignment(assignmentId);
    if (existing) {
      res.json({ ...existing, cached: true, serverUtcIso: now.toISOString() });
      return;
    }

    if (!apiKey) {
      res.status(503).json({ error: 'Layanan AI Daily Quest belum tersedia.' });
      return;
    }

    const clampedCount = Math.max(4, Math.min(8, Number(questionCount) || 4));
    const dqSchema = {
      type: 'object',
      properties: {
        questions: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              topic: { type: 'string' },
              difficulty: { type: 'string', enum: ['easy', 'medium', 'hard'] },
              prompt: { type: 'string' },
              hint: { type: 'string' },
            },
            required: ['topic', 'difficulty', 'prompt', 'hint'],
          },
        },
      },
      required: ['questions'],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah mentor persiapan karier TI VERUJI. Susun soal latihan Daily Quest harian dalam bahasa Indonesia.',
        `Posisi: ${position || track}. Perusahaan: ${companyName || '-'}. Bidang: ${track}.`,
        `Jumlah soal wajib: tepat ${clampedCount} soal (termasuk penguatan ${Number(missedUtcDays) || 0} hari terlewat).`,
        targetJobRequirements
          ? `Kriteria lowongan: ${targetJobRequirements}`
          : '',
        Array.isArray(weakTopics) && weakTopics.length > 0
          ? `Prioritaskan kelemahan dari Tes Kompeten pengguna: ${weakTopics.join(', ')}.`
          : 'Pengguna belum memiliki kelemahan tercatat — berikan latihan penguatan studi kasus nyata sesuai kompetensi utama lowongan tanpa mengarang kelemahan.',
      ]
        .filter(Boolean)
        .join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: dqSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      questions?: Array<{
        topic: string;
        difficulty: Difficulty;
        prompt: string;
        hint: string;
      }>;
    };
    const items = (parsed.questions ?? []).slice(0, clampedCount).map((q, idx) => ({
      id: `${assignmentId}_q${idx + 1}`,
      topic: q.topic,
      difficulty: q.difficulty,
      prompt: q.prompt,
      hint: q.hint,
    }));

    if (items.length === 0) {
      res.status(502).json({ error: 'AI gagal menghasilkan soal Daily Quest.' });
      return;
    }

    const record = {
      id: assignmentId,
      userId: String(userId),
      jobApplicationId: String(jobApplicationId),
      track: String(track),
      utcDateKey,
      missedUtcDays: Number(missedUtcDays) || 0,
      questions: items,
      createdAtUtc: now.toISOString(),
    };
    await durableStore.saveDailyQuestAssignment(record);
    res.json({ ...record, cached: false, serverUtcIso: now.toISOString() });
  } catch (err) {
    console.error('[daily-quest/generate]', err);
    res.status(503).json({ error: 'Gagal menyusun Daily Quest personal.' });
  }
});

// Evaluasi jawaban Daily Quest oleh AI + pemisahan assignment UTC date vs actual completedAtUtc.
app.post('/api/daily-quest/evaluate', async (req, res) => {
  try {
    const {
      assignmentId = '',
      answers = [],
      durationSeconds = 0,
    } = req.body ?? {};

    const nowUtcIso = new Date().toISOString();
    const assignment = assignmentId
      ? await durableStore.getDailyQuestAssignment(String(assignmentId))
      : null;

    if (!apiKey) {
      res.status(503).json({
        evaluationStatus: 'PENDING_EVALUATION',
        completedAtUtc: nowUtcIso,
        error: 'Layanan evaluasi AI sedang tidak tersedia.',
      });
      return;
    }

    const evalSchema = {
      type: 'object',
      properties: {
        correctCount: { type: 'integer' },
        wrongCount: { type: 'integer' },
        weakTopics: { type: 'array', items: { type: 'string' } },
        improvedTopics: { type: 'array', items: { type: 'string' } },
        feedback: { type: 'string' },
      },
      required: [
        'correctCount',
        'wrongCount',
        'weakTopics',
        'improvedTopics',
        'feedback',
      ],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah mentor karier TI VERUJI. Evaluasi substansi jawaban Daily Quest pengguna secara objektif dalam bahasa Indonesia.',
        'JANGAN menganggap jawaban benar hanya karena kolom terisi. Jawaban kosong atau tidak relevan adalah salah.',
        `Daftar soal & jawaban pengguna:\n${JSON.stringify(answers)}`,
        'Identifikasi correctCount, wrongCount, weakTopics (topik yang masih perlu latihan), improvedTopics (topik yang sudah dikuasai), dan feedback singkat 2 kalimat.',
      ].join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: evalSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      correctCount?: number;
      wrongCount?: number;
      weakTopics?: string[];
      improvedTopics?: string[];
      feedback?: string;
    };

    const evaluation = {
      correctCount: Math.max(0, Number(parsed.correctCount ?? 0)),
      wrongCount: Math.max(0, Number(parsed.wrongCount ?? 0)),
      weakTopics: Array.isArray(parsed.weakTopics) ? parsed.weakTopics : [],
      improvedTopics: Array.isArray(parsed.improvedTopics)
        ? parsed.improvedTopics
        : [],
      feedback: String(parsed.feedback ?? 'Evaluasi Daily Quest selesai.'),
      completedAtUtc: nowUtcIso,
      durationSeconds: Math.max(0, Number(durationSeconds) || 0),
      evaluationStatus: 'EVALUATED' as const,
    };

    if (assignment) {
      assignment.completedAtUtc = nowUtcIso;
      assignment.durationSeconds = evaluation.durationSeconds;
      assignment.evaluation = evaluation;
      await durableStore.saveDailyQuestAssignment(assignment);
    }

    res.json({
      ...evaluation,
      assignmentUtcDateKey: assignment?.utcDateKey ?? nowUtcIso.slice(0, 10),
    });
  } catch (err) {
    console.error('[daily-quest/evaluate]', err);
    res.status(503).json({
      evaluationStatus: 'PENDING_EVALUATION',
      completedAtUtc: new Date().toISOString(),
      error: 'Jawaban tersimpan, namun evaluasi AI sedang tertunda.',
    });
  }
});

// Personalisasi Review H-1 berbasis lowongan spesifik (tidak mencampur perusahaan lain).
app.post('/api/review-h1/generate', async (req, res) => {
  try {
    const {
      userId = 'anonymous',
      jobApplicationId = '',
      companyName = '',
      position = '',
      targetJobRequirements = '',
      wrongItems = [],
      interviewTranscript = '',
    } = req.body ?? {};

    if (!String(jobApplicationId).trim()) {
      res.status(400).json({ error: 'jobApplicationId wajib diisi untuk Review H-1.' });
      return;
    }

    const cacheId = `${String(userId)}_${String(jobApplicationId)}`;
    const existing = await durableStore.getReviewH1(cacheId);
    if (existing && (!Array.isArray(wrongItems) || wrongItems.length === 0)) {
      res.json({ ...existing, cached: true });
      return;
    }

    if (!apiKey) {
      res.status(503).json({ error: 'Layanan AI Review H-1 belum tersedia.' });
      return;
    }

    const reviewSchema = {
      type: 'object',
      properties: {
        items: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              topic: { type: 'string' },
              previousQuestion: { type: 'string' },
              userAnswer: { type: 'string' },
              mistakeSummary: { type: 'string' },
              correctConcept: { type: 'string' },
              improvedAnswer: { type: 'string' },
              improvementReason: { type: 'string' },
            },
            required: [
              'topic',
              'previousQuestion',
              'userAnswer',
              'mistakeSummary',
              'correctConcept',
              'improvedAnswer',
              'improvementReason',
            ],
          },
        },
        finalTips: { type: 'array', items: { type: 'string' } },
      },
      required: ['items', 'finalTips'],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah mentor persiapan wawancara H-1 VERUJI dalam bahasa Indonesia.',
        `Lowongan target: ${position || '-'} di ${companyName || '-'}.`,
        `Persyaratan lowongan: ${targetJobRequirements || '-'}.`,
        `Kesalahan/jawaban sebelumnya KHUSUS lowongan ini: ${JSON.stringify(wrongItems)}.`,
        interviewTranscript
          ? `Transkrip wawancara pengguna sebelumnya: ${interviewTranscript}`
          : '',
        'ATURAN WAJIB:',
        '- Perbaiki jawaban dengan MEMPERTAHANKAN gaya bahasa alami pengguna.',
        '- JANGAN mengarang pengalaman kerja, proyek, atau sertifikasi palsu.',
        '- Jika belum ada kesalahan tercatat, berikan 2-3 materi penguatan inti sesuai persyaratan lowongan.',
      ]
        .filter(Boolean)
        .join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: reviewSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      items?: Array<{
        topic: string;
        previousQuestion: string;
        userAnswer: string;
        mistakeSummary: string;
        correctConcept: string;
        improvedAnswer: string;
        improvementReason: string;
      }>;
      finalTips?: string[];
    };

    const record = {
      id: cacheId,
      userId: String(userId),
      jobApplicationId: String(jobApplicationId),
      companyName: String(companyName),
      position: String(position),
      items: parsed.items ?? [],
      finalTips: parsed.finalTips ?? [],
      generatedAtUtc: new Date().toISOString(),
    };
    await durableStore.saveReviewH1(record);
    res.json({ ...record, cached: false });
  } catch (err) {
    console.error('[review-h1/generate]', err);
    res.status(503).json({ error: 'Gagal menyusun materi Review H-1.' });
  }
});

app.post('/api/interview/followup', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }
    const {
      track = 'frontend',
      companyName = '',
      position = '',
      targetJobRequirements = '',
      previousAnswers = [],
    } = req.body ?? {};

    const schema = {
      type: 'object',
      properties: {
        question: { type: 'string' },
        focusArea: { type: 'string' },
      },
      required: ['question', 'focusArea'],
    };

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah pewawancara teknis TI VERUJI. Buat TEPAT 1 pertanyaan lanjutan adaptif (Pertanyaan 5) dalam bahasa Indonesia.',
        `Bidang: ${track}. Perusahaan: ${companyName || '-'}. Posisi: ${position || '-'}.`,
        targetJobRequirements
          ? `Persyaratan lowongan: ${targetJobRequirements}`
          : '',
        `Jawaban kandidat pada pertanyaan 1-4:\n${JSON.stringify(previousAnswers)}`,
        'WAJIB menggali secara spesifik jawaban kandidat sebelumnya (jangan membuat pertanyaan generik).',
      ]
        .filter(Boolean)
        .join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: schema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[interview/followup]', err);
    res.status(503).json({ error: 'Gagal membuat pertanyaan lanjutan adaptif.' });
  }
});

app.post('/api/interview/evaluate', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const {
      track,
      question,
      transcript,
      cameraFocusPercent = null,
      totalDurationSeconds = 0,
    } = req.body ?? {};

    const detailedInterviewSchema = {
      type: 'object',
      properties: {
        contentScore: { type: 'integer' },
        fluencyScore: { type: 'integer' },
        confidenceScore: { type: 'integer' },
        cameraFocusScore: { type: 'integer' },
        feedback: { type: 'string' },
        strengths: { type: 'array', items: { type: 'string' } },
        weaknesses: { type: 'array', items: { type: 'string' } },
        betterAnswerExample: { type: 'string' },
        practiceRecommendation: { type: 'string' },
      },
      required: [
        'contentScore',
        'fluencyScore',
        'confidenceScore',
        'cameraFocusScore',
        'feedback',
        'strengths',
        'weaknesses',
        'betterAnswerExample',
        'practiceRecommendation',
      ],
    };

    const hasCamera = typeof cameraFocusPercent === 'number';
    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah pewawancara teknis TI VERUJI. Evaluasi transkrip wawancara lisan kandidat secara objektif dalam bahasa Indonesia.',
        `Bidang: ${track}. Total durasi bicara: ${totalDurationSeconds} detik.`,
        `Pertanyaan: ${question}`,
        `Transkrip aktual kandidat: ${transcript}`,
        hasCamera
          ? `Data aktual fokus kamera dari perangkat CBT: ${cameraFocusPercent}/100.`
          : 'Data fokus kamera belum tersedia (set cameraFocusScore = 0).',
        'Aturan penting:',
        '- Nilai contentScore, fluencyScore, dan confidenceScore (cara penyampaian yang dapat diamati) murni dari transkrip dan durasi aktual.',
        '- JANGAN menyimpulkan kondisi psikologis dan JANGAN mengarang pengalaman baru pada betterAnswerExample.',
        '- Berikan strengths (2-3 poin), weaknesses (2-3 poin), betterAnswerExample (perbaikan dengan mempertahankan gaya bahasa & pengalaman kandidat), dan practiceRecommendation.',
      ].join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: detailedInterviewSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json({
      ...parsed,
      cameraFocusMeasured: hasCamera,
      completedAtUtc: new Date().toISOString(),
    });
  } catch (err) {
    console.error('[interview]', err);
    res.status(503).json({ error: 'Gagal menilai wawancara verbal.' });
  }
});

app.post('/api/questions/report', async (req, res) => {
  const { questionId, reason = '' } = req.body ?? {};
  if (questionId) {
    await durableStore.saveQuestionReport(String(questionId), String(reason));
  }
  res.json({ ok: true });
});

if (!process.env.VERCEL) {
  app.listen(PORT, () => {
    console.log(`[Veruji Backend] Berjalan di http://localhost:${PORT}`);
  });
}

export default app;
