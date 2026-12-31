import 'dotenv/config';
import cors from 'cors';
import express from 'express';
import crypto from 'node:crypto';
import nodemailer from 'nodemailer';
import { GoogleGenAI } from '@google/genai';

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

type Difficulty = 'easy' | 'medium' | 'hard';
type QuestionType = 'essay' | 'syntaxCompletion';

interface StoredQuestion {
  id: string;
  topic: string;
  type: QuestionType;
  difficulty: Difficulty;
  prompt: string;
  hint: string;
  codeBefore?: string;
  codeAfter?: string;
  rubric: string; // Disimpan di server saja, tidak dikirim ke klien
}

interface AssessmentSession {
  sessionId: string;
  track: string;
  level: number;
  mode: string;
  questions: StoredQuestion[];
  createdAt: number;
  status: 'ready' | 'in_progress' | 'submitted' | 'pending_grading' | 'graded' | 'disqualified';
  gradedResult?: Record<string, unknown>;
}

const COMPETENCY_CONFIG = {
  mode: 'competency',
  requiredCompletedChapters: 6,
  questionCount: 8,
  totalDurationSeconds: 5400,
  passingScoreMilli: 90000,
  maximumScoreMilli: 100000,
  maximumBonusMilli: 5000,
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

function isCompetencyMode(mode: string): boolean {
  return mode === 'competency' || mode === 'tes_kompeten_akhir';
}

function computeCompetencyScore(input: {
  easyCorrectCount: number;
  easyElapsedMs: number;
  mediumCorrectCount: number;
  mediumElapsedMs: number;
  hardCorrectCount: number;
  hardElapsedMs: number;
  disqualified?: boolean;
}) {
  const disqualified = Boolean(input.disqualified);
  const calcGroup = (
    diff: Difficulty,
    correctRaw: number,
    elapsedRawMs: number,
  ) => {
    const cfg = COMPETENCY_CONFIG.groups[diff];
    const correctCount = disqualified
      ? 0
      : Math.max(0, Math.min(cfg.questionCount, Math.trunc(correctRaw)));
    const elapsedMilliseconds = Math.max(0, Math.trunc(elapsedRawMs));
    // Wajib operator < (eksklusif), bukan <=
    const bonusEligible = !disqualified && elapsedMilliseconds < cfg.bonusThresholdMs;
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
  const medium = calcGroup('medium', input.mediumCorrectCount, input.mediumElapsedMs);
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

// Penyimpanan sesi aktif, bank soal lintas pengguna (hemat biaya AI), & batas percobaan.
const sessions = new Map<string, AssessmentSession>();
const reportedQuestions = new Set<string>();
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

      if (verifiedQuestions.length === 0) {
        res.status(502).json({
          error: 'AI tidak mengembalikan daftar soal unik yang valid.',
        });
        return;
      }

      rawQuestions = verifiedQuestions;
      if (!hasCustomContext) {
        saveToQuestionBank(bucketKey, rawQuestions);
      }
    }

    const sessionId = crypto.randomUUID();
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

    sessions.set(sessionId, {
      sessionId,
      track: String(track),
      level: Number(level),
      mode: String(mode),
      questions: storedQuestions,
      createdAt: Date.now(),
      status: 'in_progress',
    });

    // Kirim soal ke Flutter TANPA rubrik/kunci jawaban.
    res.json({
      sessionId,
      source,
      serverStartedAtUtc: new Date().toISOString(),
      questions: storedQuestions.map(
        ({ rubric: _rubric, ...clientQuestion }) => clientQuestion,
      ),
    });
  } catch (err) {
    console.error('[generate]', err);
    res.status(500).json({ error: 'Gagal membuat soal adaptif dari Gemini API.' });
  }
});

app.post('/api/assessment/grade', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const {
      sessionId,
      answers = [],
      groupElapsedMs = {},
      disqualified = false,
    } = req.body ?? {};
    const session = sessions.get(String(sessionId));
    if (!session) {
      res.status(404).json({ error: 'Sesi tes tidak ditemukan atau sudah kedaluwarsa.' });
      return;
    }

    // Idempotensi: pengiriman ulang tidak menggandakan atau mengubah hasil resmi.
    if (session.gradedResult) {
      res.json(session.gradedResult);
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

    const isFinalExam = isCompetencyMode(session.mode);

    if (disqualified && isFinalExam) {
      const breakdown = computeCompetencyScore({
        easyCorrectCount: 0,
        easyElapsedMs: Number(groupElapsedMs.easy ?? 0),
        mediumCorrectCount: 0,
        mediumElapsedMs: Number(groupElapsedMs.medium ?? 0),
        hardCorrectCount: 0,
        hardElapsedMs: Number(groupElapsedMs.hard ?? 0),
        disqualified: true,
      });
      const resultPayload = {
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
      session.status = 'disqualified';
      session.gradedResult = resultPayload;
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
      session.status = 'pending_grading';
      res.status(503).json({
        pendingGrading: true,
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

      const breakdown = computeCompetencyScore({
        easyCorrectCount: easyCorrect,
        easyElapsedMs:
          typeof groupElapsedMs.easy === 'number'
            ? groupElapsedMs.easy
            : easyFallbackMs,
        mediumCorrectCount: mediumCorrect,
        mediumElapsedMs:
          typeof groupElapsedMs.medium === 'number'
            ? groupElapsedMs.medium
            : mediumFallbackMs,
        hardCorrectCount: hardCorrect,
        hardElapsedMs:
          typeof groupElapsedMs.hard === 'number'
            ? groupElapsedMs.hard
            : hardFallbackMs,
        disqualified: false,
      });

      const resultPayload = {
        level: session.level,
        score: Math.round(breakdown.actualFinalScore),
        actualScore: breakdown.actualFinalScore,
        formattedScore: breakdown.formattedFinalScore,
        passed: breakdown.passed,
        disqualified: false,
        isFinalCompetencyExam: true,
        hardGroupPassed: breakdown.hard.correctCount === COMPETENCY_CONFIG.groups.hard.questionCount,
        scoreBreakdown: breakdown,
        completedAtUtc: new Date().toISOString(),
        nextRecommendedDifficulty: breakdown.passed ? 'hard' : 'medium',
        evaluations: evals,
      };
      session.status = 'graded';
      session.gradedResult = resultPayload;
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
    session.status = 'graded';
    session.gradedResult = learningPayload;
    res.json(learningPayload);
  } catch (err) {
    console.error('[grade]', err);
    res.status(503).json({
      pendingGrading: true,
      error: 'Layanan penilaian AI sedang tidak tersedia. Jawaban Anda tetap aman.',
    });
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

app.post('/api/questions/report', (req, res) => {
  const { questionId } = req.body ?? {};
  if (questionId) {
    reportedQuestions.add(String(questionId));
  }
  res.json({ ok: true, totalReported: reportedQuestions.size });
});

if (!process.env.VERCEL) {
  app.listen(PORT, () => {
    console.log(`[Veruji Backend] Berjalan di http://localhost:${PORT}`);
  });
}

export default app;
