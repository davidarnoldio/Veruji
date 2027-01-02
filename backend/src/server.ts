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
  parseCanonicalAssessmentMode,
  validateCompetencyQuestions,
  type Difficulty,
  type StoredQuestion,
} from './scoring.js';
import {
  AI_PROMPT_INJECTION_SYSTEM_GUARD,
  computeOtpHmac,
  evaluateReviewH1Window,
  getOtpSigningSecret,
  getSessionEncryptionKey,
  isOriginAllowed,
  normalizeAndValidateSingleEmail,
  normalizeCanonicalTrack,
  sanitizeEnv,
  securityHeadersMiddleware,
  validateBase64Upload,
  validateBiometricSignature,
  validateGeminiGradingOutput,
  verifyAppCheckIfEnforced,
  wrapUntrustedInput,
  type IdentityState,
} from './security.js';
import {
  durableStore,
  verifyFirebaseBearerToken,
  type PersistedAssessmentSession,
} from './store.js';

const app = express();
app.use(securityHeadersMiddleware);
app.use(
  cors({
    origin: (origin, callback) => {
      if (isOriginAllowed(origin)) {
        callback(null, true);
        return;
      }
      callback(new Error('Origin tidak diizinkan oleh kebijakan CORS VERUJI.'));
    },
    methods: ['GET', 'POST', 'OPTIONS'],
    allowedHeaders: [
      'Content-Type',
      'Authorization',
      'X-Firebase-AppCheck',
      'X-Request-Id',
    ],
  }),
);
// Batas payload default 1 MB; endpoint upload CV/screenshot menggunakan limit khusus 7 MB.
const uploadJsonParser = express.json({ limit: '7mb' });
app.use((req, res, next) => {
  if (
    req.path === '/api/cv/analyze' ||
    req.path === '/api/jobs/scan-screenshot'
  ) {
    uploadJsonParser(req, res, next);
    return;
  }
  express.json({ limit: '1mb' })(req, res, next);
});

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

// Konstanta bank soal & batas percobaan (disimpan durable melalui VerujiDurableStore).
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

async function pickUnseenFromBank(
  bucketKey: string,
  count: number,
  seenPrompts: string[],
): Promise<Array<Omit<StoredQuestion, 'id'>> | null> {
  const pool = await durableStore.getQuestionBankBucket(bucketKey);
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

async function saveToQuestionBank(
  bucketKey: string,
  questions: Array<Omit<StoredQuestion, 'id'>>,
): Promise<void> {
  const existing = [...(await durableStore.getQuestionBankBucket(bucketKey))];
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
  await durableStore.saveQuestionBankBucket(bucketKey, existing);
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

const OTP_TTL_MS = 5 * 60 * 1000; // 5 menit
const OTP_RESEND_COOLDOWN_MS = 60 * 1000; // 60 detik
const OTP_MAX_ATTEMPTS = 5;
const OTP_MAX_RESENDS = 3;

/**
 * SEC-002 & SEC-012: Memverifikasi identitas resmi pengguna dari header `Authorization: Bearer <Firebase ID Token>`.
 * - Di production (`isProductionEnvironment`), TIDAK mengizinkan fallback autentikasi maupun memory storage.
 * - Mendukung `checkRevoked: true` untuk operasi sensitif (grading, biometrik, hapus akun).
 * - Memeriksa App Check hook (`ENFORCE_APP_CHECK=true` saat enforcement aktif).
 */
async function resolveAuthenticatedActor(
  req: express.Request,
  fallbackUserId?: string,
  options?: { checkRevoked?: boolean; requireVerifiedEmail?: boolean },
): Promise<
  | {
      ok: true;
      uid: string;
      email?: string;
      emailVerified: boolean;
      identityState: IdentityState;
      authTimeSec: number;
      verified: boolean;
    }
  | { ok: false; status: number; error: string; identityState?: IdentityState }
> {
  await durableStore.ensureReady();
  if (durableStore.isDurableWriteBlockedInProduction) {
    return {
      ok: false,
      status: 503,
      error:
        'Layanan penyimpanan & autentikasi permanen server belum tersedia di lingkungan produksi.',
    };
  }
  const appCheck = await verifyAppCheckIfEnforced(
    req,
    durableStore.isFirestoreBacked,
  );
  if (!appCheck.ok) {
    return appCheck;
  }
  const tokenResult = await verifyFirebaseBearerToken(req.headers.authorization, {
    checkRevoked: options?.checkRevoked,
  });
  if (tokenResult.ok) {
    let isEmailVerified = tokenResult.emailVerified;
    const mustBeVerified = options?.requireVerifiedEmail !== false;
    if (mustBeVerified && !isEmailVerified && durableStore.isFirestoreBacked) {
      // Cek status verifikasi resmi sisi server (untuk akun OTP/legacy yang sudah terverifikasi).
      const elig = await durableStore.fetchUserEligibility(tokenResult.uid);
      if (elig?.emailVerifiedByVeruji === true) {
        isEmailVerified = true;
      }
    }
    if (mustBeVerified && !isEmailVerified) {
      return {
        ok: false,
        status: 403,
        identityState: 'unverified',
        error:
          'Email akun Anda belum terverifikasi. Selesaikan verifikasi OTP terlebih dahulu.',
      };
    }
    return {
      ok: true,
      uid: tokenResult.uid,
      email: tokenResult.email,
      emailVerified: isEmailVerified,
      identityState: isEmailVerified ? 'verified' : 'unverified',
      authTimeSec: tokenResult.authTimeSec,
      verified: true,
    };
  }
  if (tokenResult.reason === 'revoked') {
    return {
      ok: false,
      status: 401,
      identityState: 'revoked',
      error: 'Sesi autentikasi telah dicabut. Silakan masuk kembali.',
    };
  }
  if (tokenResult.reason === 'disabled') {
    return {
      ok: false,
      status: 403,
      identityState: 'disabled',
      error: 'Akun Anda dinonaktifkan. Hubungi dukungan VERUJI.',
    };
  }
  if (durableStore.isFirestoreBacked || durableStore.isProductionEnvironment) {
    return {
      ok: false,
      status: 401,
      identityState: 'unauthenticated',
      error: 'Sesi autentikasi tidak valid atau kedaluwarsa. Silakan masuk kembali.',
    };
  }
  const fallback = String(fallbackUserId || '').trim();
  return {
    ok: true,
    uid: fallback || 'anonymous',
    emailVerified: false,
    identityState: 'unauthenticated',
    authTimeSec: Math.floor(Date.now() / 1000),
    verified: false,
  };
}

function isOwnerOfSession(
  session: PersistedAssessmentSession,
  actor: { uid: string; verified: boolean },
): boolean {
  if (!session.userId || session.userId === 'anonymous') return true;
  return session.userId === actor.uid;
}

function hashOtp(code: string, salt: string): string {
  return computeOtpHmac(code, salt, getOtpSigningSecret());
}

/**
 * Mengenkripsi snapshot sesi (termasuk rubrik server-only) memakai AES-256-GCM
 * dengan `SESSION_ENCRYPTION_KEY` independen (tidak pernah memakai GEMINI_API_KEY).
 */
function encryptSessionToken(session: PersistedAssessmentSession): string {
  const key = getSessionEncryptionKey();
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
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
    const key = getSessionEncryptionKey();
    const parts = token.split('.');
    if (parts.length !== 3) return null;
    const [ivB64, tagB64, dataB64] = parts;
    const iv = Buffer.from(ivB64, 'base64url');
    const tag = Buffer.from(tagB64, 'base64url');
    const encrypted = Buffer.from(dataB64, 'base64url');
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, iv);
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
  await durableStore.ensureReady();
  if (durableStore.isDurableWriteBlockedInProduction) {
    res.status(503).json({
      error: 'Layanan penyimpanan OTP permanen belum tersedia di lingkungan produksi.',
    });
    return;
  }

  const { target = '', purpose = 'register' } = req.body ?? {};
  const normalizedChannel = 'google_email' as const;
  const normalizedTarget = normalizeAndValidateSingleEmail(target);
  if (!normalizedTarget) {
    res.status(400).json({ error: 'Alamat email Gmail tunggal yang valid wajib diisi.' });
    return;
  }
  const normalizedPurpose: 'register' | 'forgot_password' =
    purpose === 'forgot_password' ? 'forgot_password' : 'register';

  const now = Date.now();
  // Rate limit per target DAN per IP secara persisten di Firestore.
  const targetRateKey = `${normalizedChannel}:${normalizedPurpose}:${normalizedTarget}`;
  const rateCheck = await durableStore.checkAndIncrementOtpRateLimit(
    targetRateKey,
    now,
    OTP_RESEND_COOLDOWN_MS,
    OTP_MAX_RESENDS,
  );
  if (!rateCheck.allowed) {
    res.status(429).json({
      error: rateCheck.limitReached
        ? `Batas pengiriman ulang OTP (${OTP_MAX_RESENDS}x) tercapai. Coba lagi nanti.`
        : `Tunggu ${rateCheck.waitSeconds ?? 60} detik sebelum mengirim ulang kode OTP.`,
    });
    return;
  }
  const ipKey = `ip:${String(req.ip || 'unknown')}`;
  const ipRate = await durableStore.checkAndIncrementAttemptRateLimit(
    ipKey,
    now,
    15 * 60 * 1000,
    15,
  );
  if (!ipRate.allowed) {
    res.status(429).json({
      error: 'Terlalu banyak permintaan OTP dari jaringan ini. Coba lagi nanti.',
    });
    return;
  }

  const code = String(crypto.randomInt(100000, 1000000));
  const salt = crypto.randomBytes(16).toString('hex');
  const expiresAt = now + OTP_TTL_MS;
  const codeHash = hashOtp(code, salt);
  // SEC-001: Opaque 256-bit random challenge ID (TIDAK pernah mengandung hash/salt/OTP!).
  const challengeId = crypto.randomBytes(32).toString('base64url');

  // Batalkan seluruh challenge lama yang belum terpakai untuk (target, purpose) ini.
  await durableStore.invalidatePriorOtpChallenges(normalizedTarget, normalizedPurpose);

  try {
    await deliverOtpViaGmail(normalizedTarget, code, normalizedPurpose);
  } catch (err) {
    const message =
      err instanceof Error ? err.message : 'Gagal mengirim kode OTP ke Gmail.';
    res.status(503).json({ error: message });
    return;
  }

  await durableStore.saveOtpChallenge({
    challengeId,
    channel: normalizedChannel,
    purpose: normalizedPurpose,
    target: normalizedTarget,
    codeHash,
    salt,
    expiresAt,
    remainingAttempts: OTP_MAX_ATTEMPTS,
    consumed: false,
    createdAtMs: now,
  });

  res.json({
    challengeId,
    channel: normalizedChannel,
    purpose: normalizedPurpose,
    expiresInSeconds: 300,
    resendCooldownSeconds: 60,
    maxAttempts: OTP_MAX_ATTEMPTS,
  });
});

app.post('/api/auth/otp/verify', async (req, res) => {
  await durableStore.ensureReady();
  if (durableStore.isDurableWriteBlockedInProduction) {
    res.status(503).json({
      verified: false,
      error: 'Layanan verifikasi OTP permanen belum tersedia di lingkungan produksi.',
    });
    return;
  }
  const { challengeId = '', code = '', target, purpose } = req.body ?? {};
  const token = String(challengeId).trim();
  const normalizedTarget = target ? normalizeAndValidateSingleEmail(target) : undefined;
  const normalizedPurpose: 'register' | 'forgot_password' | undefined =
    purpose === 'forgot_password'
      ? 'forgot_password'
      : purpose === 'register'
        ? 'register'
        : undefined;

  const outcome = await durableStore.verifyAndConsumeOtpChallenge(
    token,
    String(code),
    hashOtp,
    {
      target: normalizedTarget ?? undefined,
      purpose: normalizedPurpose,
    },
  );

  if (
    outcome.status === 'not_found' ||
    outcome.status === 'already_used' ||
    outcome.status === 'mismatch'
  ) {
    res.status(404).json({
      verified: false,
      expired: outcome.status !== 'mismatch',
      remainingAttempts: 0,
      error:
        outcome.status === 'already_used'
          ? 'Kode OTP ini sudah pernah digunakan. Minta kode baru.'
          : outcome.status === 'mismatch'
            ? 'Sesi OTP tidak cocok dengan email atau tujuan verifikasi.'
            : 'Sesi OTP tidak ditemukan atau sudah kedaluwarsa.',
    });
    return;
  }

  if (outcome.status === 'expired') {
    res.status(410).json({
      verified: false,
      expired: true,
      remainingAttempts: 0,
      error: 'Kode OTP sudah kedaluwarsa (melebihi 5 menit). Minta kode baru.',
    });
    return;
  }

  if (outcome.status === 'locked') {
    res.status(429).json({
      verified: false,
      lockedOut: true,
      remainingAttempts: 0,
      error: 'Kode salah 5 kali. Kode OTP dibatalkan — silakan minta kode baru.',
    });
    return;
  }

  if (outcome.status === 'verified') {
    // Terbitkan bukti verifikasi sekali pakai (10 menit) terikat email + purpose.
    const proofId = crypto.randomBytes(32).toString('base64url');
    if (outcome.target && outcome.purpose) {
      await durableStore.saveVerificationProof({
        proofId,
        email: outcome.target,
        purpose: outcome.purpose,
        expiresAtMs: Date.now() + 10 * 60 * 1000,
        consumed: false,
      });
    }
    res.json({
      verified: true,
      verificationProof: proofId,
      remainingAttempts: outcome.remainingAttempts,
    });
    return;
  }

  res.status(400).json({
    verified: false,
    lockedOut: false,
    remainingAttempts: outcome.remainingAttempts,
    error: `Kode OTP salah. Sisa percobaan: ${outcome.remainingAttempts} dari ${OTP_MAX_ATTEMPTS}.`,
  });
});

// SEC-002 & P1-01: Menyelesaikan verifikasi email secara resmi di server via Firebase Admin SDK
// secara idempoten (aman terhadap retry jika bukti sudah terkonsumsi untuk akun yang sama).
app.post('/api/auth/complete-email-verification', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, undefined, {
    checkRevoked: true,
    requireVerifiedEmail: false,
  });
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { verificationProof = '' } = req.body ?? {};
  const email = actor.email;
  if (!email) {
    res.status(400).json({ error: 'Email akun tidak ditemukan.' });
    return;
  }
  const identity = await durableStore.fetchUserEligibility(actor.uid);
  if (identity?.emailVerifiedByVeruji === true) {
    await durableStore.upsertEmailRegistryAdmin(actor.uid, email);
    res.json({ verified: true, idempotent: true });
    return;
  }
  if (!String(verificationProof).trim()) {
    res.status(400).json({ error: 'Bukti verifikasi OTP wajib disertakan.' });
    return;
  }
  const valid = await durableStore.claimRegistrationProof(
    String(verificationProof).trim(),
    email,
    actor.uid,
  );
  if (!valid) {
    res.status(403).json({
      error: 'Bukti verifikasi OTP tidak valid, sudah digunakan, atau kedaluwarsa.',
    });
    return;
  }
  const marked = await durableStore.markEmailVerifiedAdmin(actor.uid);
  if (marked) {
    await durableStore.upsertEmailRegistryAdmin(actor.uid, email);
  }
  res.json({ verified: marked });
});

// P0-02 / SEC-004: Pemilihan & pergantian bidang karier resmi di server (0% atau 100%).
app.post('/api/tracks/select', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId, {
    checkRevoked: true,
  });
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { track = '', lockTrack = true } = req.body ?? {};
  const result = await durableStore.selectCareerTrack(
    actor.uid,
    String(track),
    Boolean(lockTrack),
  );
  if (!result.ok) {
    const status = result.reason === 'invalid_track' ? 400 : 409;
    res.status(status).json({ error: result.error, reason: result.reason });
    return;
  }
  res.json(result);
});

// P0-01 / SEC-006: Menerbitkan sesi pendaftaran biometrik jangka pendek (5 menit, sekali pakai, rate-limited).
app.post('/api/biometrics/enrollment-session', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId, {
    checkRevoked: true,
  });
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const rate = await durableStore.checkAndIncrementAttemptRateLimit(
    `bio_sess:${actor.uid}`,
    Date.now(),
    ATTEMPT_WINDOW_MS,
    15,
  );
  if (!rate.allowed) {
    res.status(429).json({
      error: 'Terlalu banyak permintaan sesi pendaftaran wajah. Coba lagi nanti.',
    });
    return;
  }
  const sess = await durableStore.createBiometricEnrollmentSession(actor.uid);
  res.json(sess);
});

// P0-01 / SEC-006: Pendaftaran biometrik wajah resmi di server (Admin SDK):
// WAJIB menyertakan `enrollmentSessionId` + serialisasi lock 27 bucket atomik.
app.post('/api/biometrics/enroll', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId, {
    checkRevoked: true,
  });
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const rate = await durableStore.checkAndIncrementAttemptRateLimit(
    `bio_enroll:${actor.uid}`,
    Date.now(),
    ATTEMPT_WINDOW_MS,
    15,
  );
  if (!rate.allowed) {
    res.status(429).json({
      error: 'Terlalu banyak percobaan pendaftaran wajah. Coba lagi nanti.',
    });
    return;
  }
  const enrollmentSessionId =
    typeof req.body?.enrollmentSessionId === 'string'
      ? req.body.enrollmentSessionId.trim()
      : '';
  if (!enrollmentSessionId) {
    res.status(400).json({
      enrolled: false,
      duplicate: false,
      error: 'enrollmentSessionId wajib disertakan untuk pendaftaran biometrik resmi.',
    });
    return;
  }
  const validated = validateBiometricSignature(req.body?.signature);
  if (!validated.ok) {
    res.status(400).json({ error: validated.error });
    return;
  }
  const result = await durableStore.enrollFaceBiometric(
    actor.uid,
    validated.signature,
    { enrollmentSessionId },
  );
  if (result.reason) {
    res.status(409).json({
      enrolled: false,
      duplicate: false,
      reason: result.reason,
      error: 'Sesi pendaftaran biometrik tidak valid, milik akun lain, atau sudah kedaluwarsa. Muat ulang kamera.',
    });
    return;
  }
  if (result.duplicate) {
    res.status(409).json({
      enrolled: false,
      duplicate: true,
      error: 'Wajah ini sudah terdaftar pada akun VERUJI lain.',
    });
    return;
  }
  res.json(result);
});

// Pemeriksaan duplikasi wajah lintas akun di server (Admin SDK) dengan validasi rentang biometrik.
app.post('/api/face/check-duplicate', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const validated = validateBiometricSignature(req.body?.signature);
  if (!validated.ok) {
    res.status(400).json({ error: validated.error });
    return;
  }
  const result = await durableStore.checkFaceDuplicateServerSide(
    actor.uid,
    validated.signature,
  );
  res.json(result);
});

// SEC-014: Penghapusan akun & seluruh data milik pengguna secara tuntas di server (butuh recent auth <= 5 menit).
app.post('/api/account/delete', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, undefined, {
    checkRevoked: true,
    requireVerifiedEmail: false,
  });
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (actor.verified && nowSec - actor.authTimeSec > 5 * 60) {
    res.status(401).json({
      requiresRecentLogin: true,
      error: 'Verifikasi ulang kata sandi diperlukan sebelum menghapus akun permanen.',
    });
    return;
  }
  try {
    const result = await durableStore.deleteAllUserDataAdmin(actor.uid, actor.email);
    res.json(result);
  } catch (err) {
    console.error('[account/delete]', (err as Error).message);
    res.status(500).json({
      error: 'Gagal menghapus seluruh data akun secara permanen. Silakan coba lagi.',
    });
  }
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

app.get('/health', async (_req, res) => {
  await durableStore.ensureReady();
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
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }
    const aiRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai:jobs:${actor.uid}`,
      Date.now(),
      ATTEMPT_WINDOW_MS,
      20,
    );
    if (!aiRate.allowed) {
      res.status(429).json({ error: 'Batas analisis lowongan per jam tercapai. Coba lagi nanti.' });
      return;
    }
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
    if (!cleanedText || cleanedText.length > 8000) {
      res.status(400).json({
        error: 'Deskripsi/kriteria lowongan wajib diisi (maks. 8.000 karakter).',
      });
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
        `Perusahaan: ${String(companyName || 'Tidak disebutkan').slice(0, 150)}`,
        `Posisi: ${String(position || 'Tidak disebutkan').slice(0, 150)}`,
        `Bidang awal: ${String(track).slice(0, 32)}`,
        wrapUntrustedInput('job_requirements', cleanedText, 6000),
        'Ekstrak kompetensi teknis, kompetensi teori, kemampuan praktis, bahasa pemrograman, framework, tanggung jawab, dan kompetensi utama yang wajib diuji pada Tes Kompeten.',
      ].join('\n'),
      config: {
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 2048,
        responseMimeType: 'application/json',
        responseJsonSchema: jobAnalyzeSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[jobs/analyze]', (err as Error).message);
    res.status(503).json({
      error: 'Layanan analisis lowongan AI sedang tidak tersedia. Silakan coba lagi.',
    });
  }
});

app.post('/api/jobs/scan-screenshot', async (req, res) => {
  try {
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }
    const aiRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai:scan:${actor.uid}`,
      Date.now(),
      ATTEMPT_WINDOW_MS,
      15,
    );
    if (!aiRate.allowed) {
      res.status(429).json({ error: 'Batas pemindaian foto lowongan per jam tercapai.' });
      return;
    }

    const { fileName = 'lowongan.jpg', mimeType = 'image/jpeg', base64Data = '' } =
      req.body ?? {};

    const uploadCheck = validateBase64Upload({
      mimeType,
      base64Data,
      maxBytes: 5 * 1024 * 1024,
    });
    if (!uploadCheck.ok) {
      res.status(400).json({ error: uploadCheck.error });
      return;
    }

    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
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
            mimeType: uploadCheck.mimeType,
            data: String(base64Data).replace(/\s+/g, ''),
          },
        },
        [
          'Kamu adalah asisten karier TI Veruji. Pindai foto/screenshot lowongan kerja ini secara detail.',
          `Nama berkas: ${String(fileName).slice(0, 120)}.`,
          'Ekstrak dalam bahasa Indonesia:',
          '1. companyName: nama perusahaan yang membuka lowongan.',
          '2. position: nama posisi/jabatan yang dilamar.',
          '3. track: bidang paling relevan (frontend, backend, mobile, atau uiux).',
          '4. requirementsSummary: ringkasan padat 2 kalimat seluruh syarat teknis & pengalaman yang diminta perusahaan.',
          '5. keyRequirements: 4 sampai 6 poin syarat spesifik yang tercantum di lowongan (mis. teknologi, framework, pengalaman, tools).',
        ].join('\n'),
      ],
      config: {
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 1536,
        responseMimeType: 'application/json',
        responseJsonSchema: jobScanSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[jobs/scan-screenshot]', (err as Error).message);
    res.status(500).json({ error: 'Gagal memindai foto lowongan kerja.' });
  }
});

app.post('/api/cv/analyze', async (req, res) => {
  try {
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }
    const aiRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai:cv:${actor.uid}`,
      Date.now(),
      ATTEMPT_WINDOW_MS,
      10,
    );
    if (!aiRate.allowed) {
      res.status(429).json({ error: 'Batas analisis CV per jam tercapai. Coba lagi nanti.' });
      return;
    }

    const { fileName = 'CV.pdf', mimeType = 'application/pdf', base64Data = '' } =
      req.body ?? {};

    const uploadCheck = validateBase64Upload({
      mimeType,
      base64Data,
      maxBytes: 5 * 1024 * 1024,
    });
    if (!uploadCheck.ok) {
      res.status(400).json({ error: uploadCheck.error });
      return;
    }

    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        {
          inlineData: {
            mimeType: uploadCheck.mimeType,
            data: String(base64Data).replace(/\s+/g, ''),
          },
        },
        [
          'Kamu adalah karier asesor & senior tech recruiter Veruji. Lakukan pemindaian CV secara MENDALAM dan DETAIL terhadap dokumen ini.',
          `Nama berkas: ${String(fileName).slice(0, 120)}.`,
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
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 2048,
        responseMimeType: 'application/json',
        responseJsonSchema: cvAnalyzeResponseSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[cv/analyze]', (err as Error).message);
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
      jobApplicationId = '',
      userId = '',
    } = req.body ?? {};

    const actor = await resolveAuthenticatedActor(req, userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }

    // V2 Regression Fix: Normalisasi kanonik mode asesmen (`tes_bab`, `tes_belajar`, `learning`,
    // `competency`, `tes_kompeten`, `tes_kompeten_akhir`) dan tolak mode tidak dikenal / non-resmi.
    const canonicalMode = parseCanonicalAssessmentMode(mode);
    if (canonicalMode !== 'learning' && canonicalMode !== 'competency') {
      res.status(400).json({ error: 'Mode asesmen tidak dikenal atau tidak diizinkan.' });
      return;
    }

    const isFinalExam = canonicalMode === 'competency';
    const parsedLevel = Number(level);
    if (!Number.isInteger(parsedLevel) || parsedLevel < 1 || parsedLevel > 10) {
      res.status(400).json({ error: 'Nomor bab/level harus antara 1 sampai 10.' });
      return;
    }

    // Aturan produksi: jika Firestore tidak tersedia, JANGAN memulai Tes Kompeten resmi baru.
    if (isFinalExam && durableStore.isDurableWriteBlockedInProduction) {
      res.status(503).json({
        savedPermanently: false,
        error:
          'Layanan penyimpanan permanen sedang tidak tersedia. Tes Kompeten resmi belum dapat dimulai.',
      });
      return;
    }

    const canonicalTrack = normalizeCanonicalTrack(track);
    if (!canonicalTrack) {
      res.status(400).json({ error: 'Bidang karier tidak valid.' });
      return;
    }

    // SEC-004 & P0-02: Validasi eligibility resmi berbasis bidang karier aktif server (`selectedTrack` + `trackProgress[track]`).
    if (actor.verified) {
      const eligibility = await durableStore.fetchUserEligibility(
        actor.uid,
        jobApplicationId ? String(jobApplicationId) : undefined,
        canonicalTrack,
      );
      if (eligibility) {
        if (
          eligibility.selectedTrack &&
          eligibility.selectedTrack !== canonicalTrack
        ) {
          res.status(403).json({
            error:
              'Bidang asesmen tidak cocok dengan bidang karier aktif Anda di server.',
          });
          return;
        }
        if (!isFinalExam && parsedLevel > eligibility.unlockedLevel) {
          res.status(403).json({
            error: `Bab ${parsedLevel} belum terbuka. Selesaikan bab sebelumnya terlebih dahulu.`,
          });
          return;
        }
        if (isFinalExam) {
          if (eligibility.completedChapterCount < 6) {
            res.status(403).json({
              error:
                'Selesaikan minimal 6 bab pada Pusat Pembelajaran sebelum membuka Tes Kompeten.',
            });
            return;
          }
          if (jobApplicationId && !eligibility.applicationExists) {
            res.status(403).json({
              error: 'Lowongan kerja tidak ditemukan atau bukan milik akun Anda.',
            });
            return;
          }
          if (
            eligibility.applicationTrack &&
            eligibility.applicationTrack !== String(track)
          ) {
            res.status(403).json({
              error: 'Bidang karier tidak cocok dengan lowongan yang dipilih.',
            });
            return;
          }
        }
      }
      if (isFinalExam) {
        const existingActive = await durableStore.findActiveSessionsForUser(
          actor.uid,
          {
            jobApplicationId: jobApplicationId ? String(jobApplicationId) : undefined,
            mode: 'competency',
          },
        );
        if (existingActive.length > 0) {
          res.status(409).json({
            error: 'Masih ada sesi Tes Kompeten aktif yang belum selesai.',
            activeSessionId: existingActive[0].sessionId,
            status: existingActive[0].status,
          });
          return;
        }
      }
    }

    // Batasi percobaan teknis per pengguna (durable lintas instance, tidak menghalangi pengulangan sah).
    const rateKey = `${actor.uid}:${isFinalExam ? 'competency' : 'learning'}`;
    const now = Date.now();
    const rateRes = await durableStore.checkAndIncrementAttemptRateLimit(
      rateKey,
      now,
      ATTEMPT_WINDOW_MS,
      MAX_ATTEMPTS_PER_WINDOW,
    );
    if (!rateRes.allowed) {
      res.status(429).json({
        error:
          'Batas percobaan tes per jam tercapai (maks. 10 kali/jam). Istirahat sejenak lalu coba lagi.',
      });
      return;
    }

    const count = questionCountFor(Number(level), String(mode));
    const plan = difficultyPlanFor(
      Number(level),
      adaptiveDifficulty as Difficulty,
      count,
      String(mode),
    );

    const bucketKey = `${track}:L${level}:${mode}:${adaptiveDifficulty}`;
    const userHistoryScope = `${actor.uid}:${track}:${isFinalExam ? 'competency' : 'learning'}:${jobApplicationId || 'global'}`;
    const persistedSeen = await durableStore.getUserSeenPrompts(userHistoryScope);
    const hasCustomContext =
      String(targetJobRequirements).trim().length > 0 ||
      String(moduleMaterialContext || '').trim().length > 0 ||
      (Array.isArray(retrainTopics) && retrainTopics.length > 0);
    const seenList = Array.from(
      new Set([
        ...persistedSeen,
        ...(Array.isArray(seenQuestionPrompts)
          ? seenQuestionPrompts.map((s) => String(s))
          : []),
      ]),
    );

    // 1. Coba layani dari bank soal lintas pengguna (0 biaya AI) jika tersedia soal yang belum pernah dilihat user.
    let rawQuestions: Array<Omit<StoredQuestion, 'id'>> | null = null;
    let source: 'question_bank' | 'gemini_ai' = 'gemini_ai';
    if (!hasCustomContext) {
      rawQuestions = await pickUnseenFromBank(bucketKey, count, seenList);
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
            ? `- WAJIB SELARAS DENGAN MATERI BAB ${level} BERIKUT:\n${wrapUntrustedInput('module_material', String(moduleMaterialContext), 4000)}`
            : '',
          retrainTopics.length > 0
            ? `- Sisipkan sudut pandang/kasus BARU untuk topik latihan ulang: ${wrapUntrustedInput('retrain_topics', retrainTopics.join(', '), 800)}.`
            : '',
          targetJobRequirements
            ? `- KRITERIA LOWONGAN KERJA TARGET (ACUAN UTAMA SOAL): ${wrapUntrustedInput('job_requirements', String(targetJobRequirements), 3000)}.`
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
            systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
            maxOutputTokens: 4096,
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
      // P1-03 / SEC-003: Hanya simpan ke shared questionBank jika TIDAK mengandung konteks
      // personalisasi/pengguna (moduleMaterialContext, retrainTopics, targetJobRequirements).
      const hasAnyCallerContext =
        hasCustomContext ||
        Boolean(String(moduleMaterialContext || '').trim()) ||
        (Array.isArray(retrainTopics) && retrainTopics.length > 0) ||
        Boolean(String(targetJobRequirements || '').trim());
      if (!hasAnyCallerContext) {
        await saveToQuestionBank(bucketKey, rawQuestions);
      }
    }

    const sessionId = crypto.randomUUID();
    const normalizedMode = normalizeAssessmentMode(String(mode));
    if (isFinalExam && actor.verified) {
      const slot = await durableStore.reserveCompetencySessionSlot(
        actor.uid,
        String(jobApplicationId || ''),
        sessionId,
      );
      if (!slot.reserved) {
        res.status(409).json({
          error: 'Masih ada sesi Tes Kompeten aktif yang belum selesai.',
          activeSessionId: slot.activeSessionId,
        });
        return;
      }
    }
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
    const persistedSession: PersistedAssessmentSession = {
      sessionId,
      userId: actor.uid,
      track: String(track),
      level: Number(level),
      mode: normalizedMode,
      configVersion: COMPETENCY_CONFIG.version,
      jobApplicationId: jobApplicationId ? String(jobApplicationId) : undefined,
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
    await durableStore.appendUserSeenPrompts(
      userHistoryScope,
      storedQuestions.map((q) => q.prompt),
    );
    const sessionToken = encryptSessionToken(persistedSession);

    // SEC-005: Untuk Tes Kompeten, soal kelompok masa depan tetap dirahasiakan di server
    // sampai `group-start` resmi kelompok tersebut dimulai (progressive disclosure).
    const clientQuestions = storedQuestions.map(({ rubric: _rubric, ...clientQuestion }) => {
      if (normalizedMode === 'competency') {
        return {
          ...clientQuestion,
          prompt: '',
          hint: '',
          codeBefore: undefined,
          codeAfter: undefined,
          disclosed: false,
        };
      }
      return clientQuestion;
    });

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
      questions: clientQuestions,
    });
  } catch (err) {
    console.error('[generate]', err);
    res.status(500).json({ error: 'Gagal membuat soal adaptif dari Gemini API.' });
  }
});

// Penemuan sesi aktif milik pengguna lintas perangkat/restart tanpa bergantung pada sessionId lokal.
app.get('/api/assessment/sessions/active', async (req, res) => {
  const actor = await resolveAuthenticatedActor(
    req,
    typeof req.query.userId === 'string' ? req.query.userId : undefined,
  );
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const track = typeof req.query.track === 'string' ? req.query.track : undefined;
  const jobApplicationId =
    typeof req.query.jobApplicationId === 'string'
      ? req.query.jobApplicationId
      : undefined;
  const mode =
    typeof req.query.mode === 'string'
      ? normalizeAssessmentMode(req.query.mode)
      : undefined;

  const sessions = await durableStore.findActiveSessionsForUser(actor.uid, {
    track,
    jobApplicationId,
    mode,
  });
  const nowMs = Date.now();
  const sanitized = [];
  for (const s of sessions) {
    const finalized =
      (await durableStore.finalizeExpiredGroups(s.sessionId, nowMs)) ?? s;
    sanitized.push({
      sessionId: finalized.sessionId,
      status: finalized.status,
      mode: finalized.mode,
      track: finalized.track,
      level: finalized.level,
      jobApplicationId: finalized.jobApplicationId ?? null,
      currentQuestionIndex: finalized.currentQuestionIndex,
      currentGroup: finalized.currentGroup,
      groups: finalized.groups,
      warningCount: finalized.warningCount,
      createdAtMs: finalized.createdAtMs,
    });
  }
  res.json({
    sessions: sanitized,
    serverNowMs: nowMs,
  });
});

// Pemulihan sesi aktif tanpa membocorkan rubrik penilaian internal (validasi kepemilikan + finalisasi expired).
app.get('/api/assessment/session/:sessionId', async (req, res) => {
  const actor = await resolveAuthenticatedActor(
    req,
    typeof req.query.userId === 'string' ? req.query.userId : undefined,
  );
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const rawSession = await durableStore.getSession(String(req.params.sessionId));
  if (!rawSession) {
    res.status(404).json({ error: 'Sesi tes tidak ditemukan.' });
    return;
  }
  if (!isOwnerOfSession(rawSession, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
    return;
  }
  const nowMs = Date.now();
  const session =
    (await durableStore.finalizeExpiredGroups(rawSession.sessionId, nowMs)) ??
    rawSession;

  // Pastikan currentQuestionIndex tidak menunjuk ke kelompok yang sudah dikunci.
  let safeQuestionIndex = session.currentQuestionIndex;
  if (
    safeQuestionIndex < 0 ||
    safeQuestionIndex >= session.questions.length ||
    session.groups[session.questions[safeQuestionIndex].difficulty]?.locked
  ) {
    const firstUnlocked = session.questions.findIndex(
      (q) => !session.groups[q.difficulty]?.locked,
    );
    safeQuestionIndex =
      firstUnlocked >= 0 ? firstUnlocked : Math.max(0, session.questions.length - 1);
  }

  // SEC-005: Hanya ungkap soal untuk kelompok yang SUDAH dimulai (atau mode learning).
  const disclosedQuestions = session.questions.map(({ rubric: _rubric, ...q }) => {
    if (session.mode === 'competency' && !session.groups[q.difficulty]?.startedAtMs) {
      return {
        ...q,
        prompt: '',
        hint: '',
        codeBefore: undefined,
        codeAfter: undefined,
        disclosed: false,
      };
    }
    return q;
  });

  let officialResult = session.gradedResult ?? null;
  if (officialResult) {
    const outcome = await reconcileAssessmentOutcome(session, officialResult);
    if (durableStore.isProductionEnvironment && !outcome.persisted) {
      res.status(503).json({ error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
      return;
    }
    officialResult = { ...officialResult, savedPermanently: outcome.persisted };
  }

  res.json({
    sessionId: session.sessionId,
    status: session.status,
    mode: session.mode,
    level: session.level,
    jobApplicationId: session.jobApplicationId ?? null,
    currentQuestionIndex: safeQuestionIndex,
    currentGroup: session.currentGroup,
    groups: session.groups,
    drafts: session.drafts,
    warningCount: session.warningCount,
    incidents: session.incidents,
    proctoringStatus: session.proctoringStatus ?? 'MONITORED',
    serverNowMs: nowMs,
    gradedResult: officialResult,
    questions: disclosedQuestions,
  });
});

// Autosave draft jawaban berbasis revision (atomik via Firestore transaction + conflict detection + ownership).
app.post('/api/assessment/session/draft', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const {
    sessionId,
    questionId,
    answer = '',
    revision = 1,
    currentQuestionIndex,
  } = req.body ?? {};
  const existing = await durableStore.getSession(String(sessionId));
  if (existing && !isOwnerOfSession(existing, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
    return;
  }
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
    const status =
      outcome.conflict ||
      outcome.reason === 'group_locked' ||
      outcome.reason === 'deadline_passed'
        ? 409
        : 404;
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

// Pencatatan resmi awal kelompok kesulitan (idempoten, server-authoritative deadline + remainingMs).
app.post('/api/assessment/session/group-start', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { sessionId, difficulty } = req.body ?? {};
  const diff = String(difficulty) as Difficulty;
  if (!['easy', 'medium', 'hard'].includes(diff)) {
    res.status(400).json({ error: 'Kelompok kesulitan tidak valid.' });
    return;
  }
  const existing = await durableStore.getSession(String(sessionId));
  if (!existing) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  if (!isOwnerOfSession(existing, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
    return;
  }
  const nowMs = Date.now();
  const startOutcome = await durableStore.startGroup(String(sessionId), diff, nowMs);
  if (!startOutcome.ok) {
    res.status(startOutcome.reason === 'group_out_of_order' ? 409 : 404).json({
      error:
        startOutcome.reason === 'group_out_of_order'
          ? 'Kelompok sebelumnya harus dikumpulkan terlebih dahulu sebelum memulai kelompok ini.'
          : 'Sesi tidak ditemukan.',
      reason: startOutcome.reason,
    });
    return;
  }
  const group = startOutcome.group;
  const deadlineMs = group.deadlineAtMs ?? nowMs;
  const remainingMs = Math.max(0, deadlineMs - nowMs);
  res.json({
    difficulty: diff,
    startedAtMs: group.startedAtMs,
    deadlineAtMs: deadlineMs,
    deadlineMs,
    serverNowMs: nowMs,
    remainingMs,
    groupStatus: group.locked ? 'LOCKED' : 'IN_PROGRESS',
    locked: group.locked,
    questions: startOutcome.questions.map(({ rubric: _r, ...clientQ }) => clientQ),
  });
});

// P0-03 / SEC-007: Heartbeat pengawasan kamera berkala dengan validasi skema, lifecycle, & grace period konsisten 90 detik.
app.post('/api/assessment/session/heartbeat', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { sessionId, sequenceNumber, cameraReady, faceCount = 0 } = req.body ?? {};
  const seqNum = Number(sequenceNumber);
  const fCount = Number(faceCount);
  if (
    !Number.isInteger(seqNum) ||
    seqNum < 1 ||
    typeof cameraReady !== 'boolean' ||
    !Number.isInteger(fCount) ||
    fCount < 0 ||
    fCount > 20
  ) {
    res.status(400).json({
      error: 'Payload heartbeat proctoring tidak valid.',
    });
    return;
  }
  const existing = await durableStore.getSession(String(sessionId));
  if (!existing) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  if (!isOwnerOfSession(existing, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
    return;
  }
  const hb = await durableStore.recordProctoringHeartbeat(String(sessionId), {
    sequenceNumber: seqNum,
    cameraReady,
    faceCount: fCount,
  });
  if (!hb) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  if (hb.reason === 'session_terminal') {
    res.status(409).json({
      ...hb,
      error: 'Sesi asesmen sudah selesai atau ditutup.',
    });
    return;
  }
  res.json(hb);
});

// Penutupan atomik kelompok kesulitan dengan immutable snapshot & durasi resmi berdasarkan timestamp server.
app.post('/api/assessment/session/group-submit', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { sessionId, difficulty, answers = [] } = req.body ?? {};
  const diff = String(difficulty) as Difficulty;
  if (!['easy', 'medium', 'hard'].includes(diff)) {
    res.status(400).json({ error: 'Kelompok kesulitan tidak valid.' });
    return;
  }
  const existing = await durableStore.getSession(String(sessionId));
  if (!existing) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  if (!isOwnerOfSession(existing, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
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
    timedOut: Boolean(group.timedOut),
    officialElapsedMs: group.officialElapsedMs,
    bonusEligible:
      (group.officialElapsedMs ?? Number.MAX_SAFE_INTEGER) <
      COMPETENCY_CONFIG.groups[diff].bonusThresholdMs,
    serverNowMs: nowMs,
  });
});

// Pencatatan insiden proctoring terdeduplikasi berdasarkan incidentId.
app.post('/api/assessment/session/incident', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { sessionId, incidentId, reason = '', durationMs = 0 } = req.body ?? {};
  const existing = await durableStore.getSession(String(sessionId));
  if (!existing) {
    res.status(404).json({ error: 'Sesi tidak ditemukan.' });
    return;
  }
  if (!isOwnerOfSession(existing, actor)) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
    return;
  }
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

// Reconcile the immutable grading result with official progress, including retries.
async function reconcileAssessmentOutcome(session: PersistedAssessmentSession, result: Record<string, unknown>) {
  const actualScore = Number(result.actualScore ?? result.score);
  const completedAtUtc = String(result.completedAtUtc ?? '');
  if (!Number.isFinite(actualScore) || actualScore < 0 || actualScore > 100 ||
      !Number.isFinite(Date.parse(completedAtUtc))) {
    return { persisted: false };
  }
  const finalExam = isCompetencyMode(session.mode);
  const breakdown = (result.scoreBreakdown ?? {}) as Record<string, unknown>;
  const disqualified = result.disqualified === true;
  const passed = finalExam ? result.academicPassed === true : result.passed === true;
  const proctoringVerified = !finalExam || result.proctoringVerified === true;
  const outcome = await durableStore.writeOfficialAssessmentOutcome({
    uid: session.userId, session, actualScore, passed, disqualified, proctoringVerified,
    completedAtUtc,
    attemptRecord: {
      modeLabel: finalExam ? 'Tes Kompeten' : `Tes Bab ${session.level}`,
      level: session.level, score: Math.round(actualScore), actualScore,
      ...(finalExam ? {
        baseScore: Number(breakdown.totalBaseScoreMilli ?? 0) / 1000,
        eligibleBonus: Number(breakdown.totalEligibleBonusMilli ?? 0) / 1000,
        appliedBonus: Number(breakdown.appliedBonusMilli ?? 0) / 1000,
        academicPassed: passed, proctoringVerified,
        proctoringStatus: result.proctoringStatus ?? (disqualified ? 'DISQUALIFIED' : 'UNVERIFIABLE'),
        jobApplicationId: session.jobApplicationId ?? null,
        requirementsSnapshot: session.requirementsSnapshot ?? null,
      } : {}),
      passed: passed && proctoringVerified && !disqualified,
      disqualified, pendingGrading: false, configVersion: session.configVersion,
    },
  });
  if (finalExam && (outcome.persisted || !durableStore.isFirestoreBacked)) {
    await durableStore.releaseCompetencySessionSlot(session.userId, session.jobApplicationId ?? '', session.sessionId);
  }
  return outcome;
}

app.post('/api/assessment/grade', async (req, res) => {
  let activeSessionId: string | null = null;
  let activeClaimId: string | null = null;
  try {
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }

    const {
      sessionId,
      sessionToken = '',
      answers = [],
      groupElapsedMs = {},
      disqualified = false,
    } = req.body ?? {};
    let session = await durableStore.getSession(String(sessionId));
    // SEC-005: Di production/Firestore, Firestore adalah satu-satunya sumber otoritatif sesi;
    // sessionToken klien TIDAK boleh menghidupkan kembali sesi yang sudah kedaluwarsa/dihapus.
    if (
      !session &&
      !durableStore.isProductionEnvironment &&
      !durableStore.isFirestoreBacked &&
      typeof sessionToken === 'string' &&
      sessionToken.trim()
    ) {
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
    if (!isOwnerOfSession(session, actor)) {
      res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi tes ini.' });
      return;
    }

    if (session.gradedResult) {
      const outcome = await reconcileAssessmentOutcome(session, session.gradedResult);
      if (durableStore.isProductionEnvironment && !outcome.persisted) {
        res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
        return;
      }
      res.json({ ...session.gradedResult, savedPermanently: outcome.persisted });
      return;
    }

    // Finalisasi otomatis kelompok yang deadline resminya telah lewat sebelum grading.
    session =
      (await durableStore.finalizeExpiredGroups(session.sessionId, Date.now())) ??
      session;

    const isFinalExamPreCheck = isCompetencyMode(session.mode);
    const isPreDisqualified = Boolean(disqualified) || session.warningCount >= 3;
    // Pastikan SELURUH kelompok (Mudah, Sedang, Sulit) sudah terkunci sebelum grading Tes Kompeten dimulai!
    if (isFinalExamPreCheck && !isPreDisqualified) {
      const allLocked =
        session.groups.easy?.locked === true &&
        session.groups.medium?.locked === true &&
        session.groups.hard?.locked === true;
      if (!allLocked) {
        res.status(409).json({
          error:
            'Seluruh kelompok (Mudah, Sedang, dan Sulit) harus dikumpulkan dan dikunci sebelum penilaian dimulai.',
          groups: {
            easy: session.groups.easy?.locked === true,
            medium: session.groups.medium?.locked === true,
            hard: session.groups.hard?.locked === true,
          },
        });
        return;
      }
    }

    // Atomic claim: mencegah 2 request grading paralel memanggil Gemini ganda atau menggandakan hasil.
    const claim = await durableStore.claimGrading(session.sessionId);
    if (claim.outcome === 'already_graded' && claim.session?.gradedResult) {
      const outcome = await reconcileAssessmentOutcome(claim.session, claim.session.gradedResult);
      if (durableStore.isProductionEnvironment && !outcome.persisted) {
        res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
        return;
      }
      res.json({ ...claim.session.gradedResult, savedPermanently: outcome.persisted });
      return;
    }
    if (claim.outcome === 'already_processing') {
      res.status(202).json({
        processing: true,
        status: 'GRADING',
        message: 'Penilaian sedang berlangsung. Mohon tunggu beberapa detik.',
      });
      return;
    }
    if (claim.session) {
      session = claim.session;
    }
    activeSessionId = session.sessionId;
    activeClaimId = claim.claimId ?? '';

    const isFinalExam = isCompetencyMode(session.mode);
    const nowMs = Date.now();

    // INTEGRITAS JAWABAN RESMI (P0):
    // 1. Untuk kelompok yang SUDAH TERKUNCI, sumber kebenaran TUNGGAL adalah `lockedSnapshot`
    //    (atau draft resmi server) — request terakhir TIDAK BOLEH menimpa jawaban terkunci!
    // 2. Untuk kelompok belum terkunci (mis. Tes Belajar), terima jawaban masuk yang valid.
    const validIds = new Set(session.questions.map((q) => q.id));
    const incomingById = new Map<
      string,
      { answer: string; elapsedSeconds: number; timedOut: boolean }
    >();
    if (Array.isArray(answers)) {
      for (const item of answers) {
        const qId = String(item?.questionId ?? '');
        if (qId && validIds.has(qId)) {
          incomingById.set(qId, {
            answer: String(item.answer ?? ''),
            elapsedSeconds: Number(item.elapsedSeconds ?? 0),
            timedOut: Boolean(item.timedOut),
          });
        }
      }
    }

    const answerMap = new Map<
      string,
      { answer: string; elapsedSeconds: number; timedOut: boolean }
    >();
    for (const q of session.questions) {
      const group = session.groups[q.difficulty];
      if (group?.locked) {
        const snap = group.lockedSnapshot?.[q.id];
        const draft = session.drafts?.[q.id];
        answerMap.set(q.id, {
          answer: snap ? snap.answer : (draft?.answer ?? ''),
          elapsedSeconds: Math.round((group.officialElapsedMs ?? 0) / 1000),
          timedOut: Boolean(snap?.timedOut ?? group.timedOut),
        });
      } else {
        const incoming = incomingById.get(q.id);
        const draft = session.drafts?.[q.id];
        const chosenAnswer = incoming ? incoming.answer : (draft?.answer ?? '');
        if (incoming) {
          session.drafts[q.id] = {
            questionId: q.id,
            answer: chosenAnswer,
            revision: Math.max((draft?.revision ?? 0) + 1, 1),
            updatedAtMs: nowMs,
          };
        }
        answerMap.set(q.id, {
          answer: chosenAnswer,
          elapsedSeconds: incoming?.elapsedSeconds ?? 0,
          timedOut: incoming?.timedOut ?? false,
        });
      }
    }
    const saveSubmit = await durableStore.saveSession(session);

    if (!apiKey) {
      const pendingSave = await durableStore.completeGrading(
        session.sessionId,
        activeClaimId,
        'PENDING_GRADING',
      );
      res.status(503).json({
        pendingGrading: true,
        savedPermanently: pendingSave.persisted || saveSubmit.persisted,
        error: 'GEMINI_API_KEY belum dikonfigurasi di server.',
      });
      return;
    }

    const isSessionDisqualified =
      Boolean(disqualified) || session.warningCount >= 3;

    if (isSessionDisqualified && isFinalExam) {
      const breakdown = computeCompetencyScore({
        easyCorrectCount: 0,
        easyElapsedMs:
          session.groups.easy.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.easy.durationSeconds * 1000,
        mediumCorrectCount: 0,
        mediumElapsedMs:
          session.groups.medium.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.medium.durationSeconds * 1000,
        hardCorrectCount: 0,
        hardElapsedMs:
          session.groups.hard.officialElapsedMs ??
          COMPETENCY_CONFIG.groups.hard.durationSeconds * 1000,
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
        savedPermanently: durableStore.isFirestoreBacked,
        scoreBreakdown: breakdown,
        completedAtUtc: new Date().toISOString(),
        nextRecommendedDifficulty: 'medium',
        evaluations: [],
      };
      const commit = await durableStore.completeGrading(session.sessionId, activeClaimId, 'DISQUALIFIED', resultPayload);
      if (!commit.committed) {
        res.status(409).json({ error: 'Klaim penilaian sudah kedaluwarsa.' });
        return;
      }
      const outcome = await reconcileAssessmentOutcome(session, resultPayload);
      if (durableStore.isProductionEnvironment && !outcome.persisted) {
        res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
        return;
      }
      res.json({ ...resultPayload, savedPermanently: outcome.persisted });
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
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 2048,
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

    const blankIds = new Set<string>(
      session.questions
        .filter((q) => {
          const ans = answerMap.get(q.id);
          return !ans || ans.answer.trim().length === 0;
        })
        .map((q) => q.id),
    );
    const validatedOutput = validateGeminiGradingOutput({
      rawItems: parsed.evaluations,
      expectedQuestionIds: session.questions.map((q) => q.id),
      blankQuestionIds: blankIds,
    });

    if (!validatedOutput.ok) {
      const pendingSave = await durableStore.completeGrading(
        session.sessionId,
        activeClaimId,
        'PENDING_GRADING',
      );
      res.status(503).json({
        pendingGrading: true,
        savedPermanently: pendingSave.persisted,
        error:
          'Hasil evaluasi AI belum memenuhi validasi skema. Jawaban Anda tersimpan dan dapat dinilai ulang.',
      });
      return;
    }

    const evalMap = new Map(validatedOutput.items.map((e) => [e.questionId, e]));
    const evals = session.questions.map((q) => evalMap.get(q.id)!);
    const officialProctoringStatus = isFinalExam
      ? durableStore.evaluateSessionProctoringStatus(session, nowMs)
      : 'MONITORED';

    if (isFinalExam) {
      let easyCorrect = 0;
      let mediumCorrect = 0;
      let hardCorrect = 0;

      for (const q of session.questions) {
        const ev = evalMap.get(q.id);
        if (q.difficulty === 'easy') {
          if (ev?.isCorrect) easyCorrect += 1;
        } else if (q.difficulty === 'medium') {
          if (ev?.isCorrect) mediumCorrect += 1;
        } else {
          if (ev?.isCorrect) hardCorrect += 1;
        }
      }

      // SERVER-AUTHORITATIVE BONUS: Gunakan HANYA officialElapsedMs milik server dari kelompok terkunci.
      // Jika durasi resmi server tidak tersedia, gunakan batas maksimum kelompok (0 bonus!).
      const breakdown = computeCompetencyScore({
        easyCorrectCount: easyCorrect,
        easyElapsedMs:
          session.groups.easy.locked &&
          typeof session.groups.easy.officialElapsedMs === 'number'
            ? session.groups.easy.officialElapsedMs
            : COMPETENCY_CONFIG.groups.easy.durationSeconds * 1000,
        mediumCorrectCount: mediumCorrect,
        mediumElapsedMs:
          session.groups.medium.locked &&
          typeof session.groups.medium.officialElapsedMs === 'number'
            ? session.groups.medium.officialElapsedMs
            : COMPETENCY_CONFIG.groups.medium.durationSeconds * 1000,
        hardCorrectCount: hardCorrect,
        hardElapsedMs:
          session.groups.hard.locked &&
          typeof session.groups.hard.officialElapsedMs === 'number'
            ? session.groups.hard.officialElapsedMs
            : COMPETENCY_CONFIG.groups.hard.durationSeconds * 1000,
        disqualified: false,
      });

      // P0-03 / SEC-007: Pisahkan skor akademik dari integritas proctoring resmi.
      // HANYA sesi dengan status `MONITORED` (tanpa celah pengawasan tak terselesaikan & tidak UNVERIFIABLE)
      // yang memperoleh `proctoringVerified = true` dan membuka kelayakan wawancara resmi!
      const proctoringVerified = officialProctoringStatus === 'MONITORED';
      const officialEligibilityGranted = breakdown.passed && proctoringVerified;

      const resultPayload = {
        sessionId: session.sessionId,
        level: session.level,
        score: Math.round(breakdown.actualFinalScore),
        actualScore: breakdown.actualFinalScore,
        formattedScore: breakdown.formattedFinalScore,
        academicPassed: breakdown.passed,
        passed: officialEligibilityGranted,
        proctoringVerified,
        officialEligibilityGranted,
        disqualified: false,
        isFinalCompetencyExam: true,
        proctoringStatus: officialProctoringStatus,
        heartbeatCount: session.heartbeatCount ?? 0,
        monitoringGapDetected: session.monitoringGapDetected === true,
        savedPermanently: durableStore.isFirestoreBacked,
        hardGroupPassed:
          breakdown.hard.correctCount ===
          COMPETENCY_CONFIG.groups.hard.questionCount,
        scoreBreakdown: breakdown,
        completedAtUtc: new Date().toISOString(),
        nextRecommendedDifficulty: officialEligibilityGranted ? 'hard' : 'medium',
        evaluations: evals,
      };
      const commit = await durableStore.completeGrading(
        session.sessionId,
        activeClaimId,
        'GRADED',
        resultPayload,
      );
      if (!commit.committed) {
        const latest = await durableStore.getSession(session.sessionId);
        if (latest?.gradedResult) {
          const outcome = await reconcileAssessmentOutcome(latest, latest.gradedResult);
          if (durableStore.isProductionEnvironment && !outcome.persisted) {
            res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
            return;
          }
          res.json({ ...latest.gradedResult, savedPermanently: outcome.persisted });
          return;
        }
        res.status(409).json({
          error: 'Klaim penilaian sudah kedaluwarsa atau digantikan oleh proses penilaian resmi lain.',
        });
        return;
      }
      const outcome = await reconcileAssessmentOutcome(session, resultPayload);
      if (durableStore.isProductionEnvironment && !outcome.persisted) {
        res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
        return;
      }
      res.json({ ...resultPayload, savedPermanently: outcome.persisted });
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
      savedPermanently: durableStore.isFirestoreBacked,
      hardGroupPassed: null,
      completedAtUtc: new Date().toISOString(),
      nextRecommendedDifficulty,
      evaluations: evals,
    };
    const commit = await durableStore.completeGrading(
      session.sessionId,
      activeClaimId,
      'GRADED',
      learningPayload,
    );
    if (!commit.committed) {
      const latest = await durableStore.getSession(session.sessionId);
      if (latest?.gradedResult) {
        const outcome = await reconcileAssessmentOutcome(latest, latest.gradedResult);
        if (durableStore.isProductionEnvironment && !outcome.persisted) {
          res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
          return;
        }
        res.json({ ...latest.gradedResult, savedPermanently: outcome.persisted });
        return;
      }
      res.status(409).json({ error: 'Klaim penilaian sudah kedaluwarsa.' });
      return;
    }
    const outcome = await reconcileAssessmentOutcome(session, learningPayload);
    if (durableStore.isProductionEnvironment && !outcome.persisted) {
      res.status(503).json({ pendingGrading: true, savedPermanently: false, error: 'Hasil penilaian belum disimpan. Silakan coba lagi.' });
      return;
    }
    res.json({ ...learningPayload, savedPermanently: outcome.persisted });
  } catch (err) {
    console.error('[grade]', err);
    let savedPermanently = false;
    if (activeSessionId && activeClaimId) {
      const pendingSave = await durableStore.completeGrading(
        activeSessionId,
        activeClaimId,
        'PENDING_GRADING',
      );
      savedPermanently = pendingSave.persisted;
    }
    res.status(503).json({
      pendingGrading: true,
      savedPermanently,
      error: 'Layanan penilaian AI sedang tidak tersedia. Jawaban Anda dapat dicoba dinilai kembali.',
    });
  }
});

// Personalisasi Daily Quest berbasis AI (idempoten & atomic claim per user + jobApplicationId + utcDateKey).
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
      improvedTopics = [],
      missedUtcDays = 0,
      questionCount = 4,
    } = req.body ?? {};

    const actor = await resolveAuthenticatedActor(req, userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }

    if (!String(jobApplicationId).trim()) {
      res.status(400).json({ error: 'jobApplicationId wajib diisi untuk Daily Quest.' });
      return;
    }

    const now = new Date();
    const utcDateKey = now.toISOString().slice(0, 10);

    // Validasi eligibility resmi Daily Quest di backend ketika Firestore Admin aktif.
    if (actor.verified) {
      const eligibility = await durableStore.fetchUserEligibility(
        actor.uid,
        String(jobApplicationId),
      );
      if (eligibility) {
        if (!eligibility.applicationExists) {
          res.status(403).json({ error: 'Lowongan tidak ditemukan atau bukan milik Anda.' });
          return;
        }
        if (!eligibility.competencyPassed || !eligibility.interviewCompleted) {
          res.status(403).json({
            error:
              'Selesaikan Tes Kompeten (nilai >= 90) dan Tes Wawancara terlebih dahulu sebelum membuka Daily Quest.',
          });
          return;
        }
        if (
          eligibility.firstDailyQuestAvailableAtUtc &&
          now.getTime() < Date.parse(eligibility.firstDailyQuestAvailableAtUtc)
        ) {
          res.status(403).json({
            error:
              'Daily Quest terbuka pada pergantian tanggal UTC berikutnya (00.00 UTC).',
          });
          return;
        }
      }
    }

    const assignmentId = `${actor.uid}_${String(jobApplicationId)}_${utcDateKey}`;

    const claim = await durableStore.claimOrGetDailyQuestAssignment(
      assignmentId,
      {
        id: assignmentId,
        userId: actor.uid,
        jobApplicationId: String(jobApplicationId),
        track: String(track),
        utcDateKey,
        missedUtcDays: Number(missedUtcDays) || 0,
        createdAtUtc: now.toISOString(),
      },
    );
    if (claim.outcome === 'existing' && claim.assignment) {
      res.json({ ...claim.assignment, cached: true, serverUtcIso: now.toISOString() });
      return;
    }
    if (claim.outcome === 'generating') {
      res.status(202).json({
        generating: true,
        id: assignmentId,
        utcDateKey,
        message: 'Soal Daily Quest sedang disiapkan. Coba lagi sebentar lagi.',
      });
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
          ? `Prioritaskan kelemahan aktif pengguna: ${weakTopics.join(', ')}.`
          : 'Pengguna belum memiliki kelemahan tercatat — berikan latihan penguatan studi kasus nyata sesuai kompetensi utama lowongan tanpa mengarang kelemahan.',
        Array.isArray(improvedTopics) && improvedTopics.length > 0
          ? `Topik yang sudah dikuasai (kurangi pengulangan): ${improvedTopics.join(', ')}.`
          : '',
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
      userId: actor.uid,
      jobApplicationId: String(jobApplicationId),
      track: String(track),
      utcDateKey,
      missedUtcDays: Number(missedUtcDays) || 0,
      generationStatus: 'READY' as const,
      questions: items,
      createdAtUtc: now.toISOString(),
    };
    const saveRes = await durableStore.saveDailyQuestAssignment(record);
    res.json({
      ...record,
      cached: false,
      savedPermanently: saveRes.persisted,
      serverUtcIso: now.toISOString(),
    });
  } catch (err) {
    console.error('[daily-quest/generate]', err);
    res.status(503).json({ error: 'Gagal menyusun Daily Quest personal.' });
  }
});

// Evaluasi jawaban Daily Quest oleh AI (idempoten & atomik per assignmentId + selalu terikat ke utcDateKey asal).
app.post('/api/daily-quest/evaluate', async (req, res) => {
  let dqClaimId = '';
  let dqAssignmentId = '';
  try {
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }
    const {
      assignmentId = '',
      answers = [],
      durationSeconds = 0,
    } = req.body ?? {};

    const nowUtcIso = new Date().toISOString();
    dqAssignmentId = String(assignmentId || '').trim();
    if (!dqAssignmentId) {
      res.status(404).json({
        evaluationStatus: 'PENDING_EVALUATION',
        savedPermanently: false,
        error: 'Assignment Daily Quest resmi tidak ditemukan.',
      });
      return;
    }

    // SEC-016: Atomic evaluation reservation mencegah dua request paralel menghasilkan evaluasi bentrok.
    const claim = await durableStore.claimDailyQuestEvaluation(
      dqAssignmentId,
      actor.uid,
    );
    if (claim.outcome === 'not_found') {
      res.status(404).json({
        evaluationStatus: 'PENDING_EVALUATION',
        savedPermanently: false,
        error: 'Assignment Daily Quest resmi tidak ditemukan.',
      });
      return;
    }
    if (claim.outcome === 'forbidden') {
      res.status(403).json({ error: 'Anda tidak memiliki akses ke Daily Quest ini.' });
      return;
    }
    if (claim.outcome === 'already_processing') {
      res.status(202).json({
        processing: true,
        evaluationStatus: 'PENDING_EVALUATION',
        message: 'Evaluasi Daily Quest sedang diproses. Mohon tunggu sebentar.',
      });
      return;
    }
    const assignment = claim.assignment!;
    if (claim.outcome === 'already_evaluated' && assignment.evaluation) {
      res.json({
        ...assignment.evaluation,
        assignmentUtcDateKey: assignment.utcDateKey,
        savedPermanently: durableStore.isFirestoreBacked,
        idempotent: true,
      });
      return;
    }
    dqClaimId = claim.claimId ?? '';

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

    // SEC-016: Ambil soal asli HANYA dari assignment server & validasi tepat semua questionId.
    const submittedList = Array.isArray(answers) ? answers : [];
    const submittedById = new Map<string, string>();
    for (const item of submittedList) {
      const qId = String(item?.questionId ?? '').trim();
      if (!qId) continue;
      if (submittedById.has(qId)) {
        res.status(400).json({ error: `questionId duplikat terdeteksi: ${qId}` });
        return;
      }
      submittedById.set(qId, String(item?.answer ?? '').slice(0, 4000));
    }
    const validIds = new Set(assignment.questions.map((q) => q.id));
    for (const qId of submittedById.keys()) {
      if (!validIds.has(qId)) {
        res.status(400).json({ error: `questionId tidak termasuk dalam assignment resmi: ${qId}` });
        return;
      }
    }
    const authoritativePairs = assignment.questions.map((q) => ({
      questionId: q.id,
      topic: q.topic,
      prompt: q.prompt,
      answer: submittedById.get(q.id) ?? '',
    }));

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah mentor karier TI VERUJI. Evaluasi substansi jawaban Daily Quest pengguna secara objektif dalam bahasa Indonesia.',
        'JANGAN menganggap jawaban benar hanya karena kolom terisi. Jawaban kosong atau tidak relevan adalah salah.',
        `Total soal: ${authoritativePairs.length}. Pastikan correctCount + wrongCount = ${authoritativePairs.length}.`,
        wrapUntrustedInput('daily_quest_answers', JSON.stringify(authoritativePairs), 12000),
        'Identifikasi correctCount, wrongCount, weakTopics (topik yang masih perlu latihan), improvedTopics (topik yang sudah dikuasai), dan feedback singkat 2 kalimat.',
      ].join('\n'),
      config: {
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 1536,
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

    const totalQs = assignment.questions.length;
    const rawCorrect = Math.max(0, Math.min(totalQs, Number(parsed.correctCount ?? 0)));
    const evaluation = {
      correctCount: rawCorrect,
      wrongCount: totalQs - rawCorrect,
      weakTopics: Array.isArray(parsed.weakTopics) ? parsed.weakTopics.slice(0, 20) : [],
      improvedTopics: Array.isArray(parsed.improvedTopics)
        ? parsed.improvedTopics.slice(0, 20)
        : [],
      feedback: String(parsed.feedback ?? 'Evaluasi Daily Quest selesai.').slice(0, 1000),
      completedAtUtc: nowUtcIso,
      durationSeconds: Math.max(0, Math.min(86400, Number(durationSeconds) || 0)),
      evaluationStatus: 'EVALUATED' as const,
    };

    let savedPermanently = false;
    if (assignment) {
      assignment.completedAtUtc = nowUtcIso;
      assignment.durationSeconds = evaluation.durationSeconds;
      assignment.evaluation = evaluation;
      const saveRes = await durableStore.saveDailyQuestAssignment(assignment);
      savedPermanently = saveRes.persisted;
    }

    res.json({
      ...evaluation,
      assignmentUtcDateKey: assignment?.utcDateKey ?? nowUtcIso.slice(0, 10),
      savedPermanently,
    });
  } catch (err) {
    console.error('[daily-quest/evaluate]', (err as Error).message);
    if (dqAssignmentId && dqClaimId) {
      await durableStore.releaseDailyQuestEvaluationClaim(dqAssignmentId, dqClaimId);
    }
    res.status(503).json({
      evaluationStatus: 'PENDING_EVALUATION',
      completedAtUtc: new Date().toISOString(),
      error: 'Evaluasi belum berhasil. Jawaban kamu tetap tersedia untuk dicoba kembali.',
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
      dailyQuestWeakTopics = [],
      dailyQuestImprovedTopics = [],
      interviewDateIso = '',
    } = req.body ?? {};

    const actor = await resolveAuthenticatedActor(req, userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }

    if (!String(jobApplicationId).trim()) {
      res.status(400).json({ error: 'jobApplicationId wajib diisi untuk Review H-1.' });
      return;
    }

    // SEC-017: Ambil tanggal wawancara terpercaya dari Firestore & wajib verifikasi jendela H-1.
    let trustedInterviewDateIso = String(interviewDateIso || '');
    if (actor.verified) {
      const eligibility = await durableStore.fetchUserEligibility(
        actor.uid,
        String(jobApplicationId),
      );
      if (eligibility) {
        if (!eligibility.applicationExists) {
          res.status(403).json({ error: 'Lowongan tidak ditemukan atau bukan milik Anda.' });
          return;
        }
        trustedInterviewDateIso = eligibility.interviewDate ?? '';
        const h1Window = evaluateReviewH1Window(trustedInterviewDateIso);
        if (!h1Window.eligible) {
          res.status(403).json({
            error: h1Window.reason ?? 'Review H-1 belum tersedia untuk jadwal wawancara ini.',
            diffCalendarDays: h1Window.diffCalendarDays,
          });
          return;
        }
      }
    }

    const cacheId = `${actor.uid}_${String(jobApplicationId)}`;
    const existing = await durableStore.getReviewH1(cacheId);
    const sameInterviewDate =
      (existing?.interviewDateIso ?? '') === trustedInterviewDateIso;
    if (
      existing &&
      sameInterviewDate &&
      (!Array.isArray(wrongItems) || wrongItems.length === 0)
    ) {
      res.json({ ...existing, cached: true });
      return;
    }

    const reviewRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai:review-h1:${actor.uid}`, Date.now(), ATTEMPT_WINDOW_MS, 15,
    );
    if (!reviewRate.allowed) {
      res.status(429).json({ error: 'Batas pembuatan Review H-1 per jam tercapai.' });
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
        trustedInterviewDateIso ? `Jadwal wawancara nyata: ${trustedInterviewDateIso}.` : '',
        `Persyaratan lowongan: ${targetJobRequirements || '-'}.`,
        `Kesalahan/jawaban sebelumnya KHUSUS lowongan ini: ${JSON.stringify(wrongItems)}.`,
        Array.isArray(dailyQuestWeakTopics) && dailyQuestWeakTopics.length > 0
          ? `Kelemahan tersisa dari Daily Quest lowongan ini: ${dailyQuestWeakTopics.join(', ')}.`
          : '',
        Array.isArray(dailyQuestImprovedTopics) && dailyQuestImprovedTopics.length > 0
          ? `Kemampuan yang sudah meningkat dari Daily Quest: ${dailyQuestImprovedTopics.join(', ')}.`
          : '',
        interviewTranscript
          ? `Transkrip wawancara pengguna sebelumnya: ${interviewTranscript}`
          : '',
        'ATURAN WAJIB:',
        '- Perbaiki jawaban dengan MEMPERTAHANKAN gaya bahasa alami dan karakter asli pengguna.',
        '- JANGAN mengarang pengalaman kerja, proyek, atau sertifikasi palsu.',
        '- Jika belum ada kesalahan tercatat, berikan 2-3 materi penguatan inti sesuai persyaratan lowongan.',
      ]
        .filter(Boolean)
        .join('\n'),
      config: {
        responseMimeType: 'application/json',
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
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
      userId: actor.uid,
      jobApplicationId: String(jobApplicationId),
      companyName: String(companyName),
      position: String(position),
      interviewDateIso: trustedInterviewDateIso,
      items: parsed.items ?? [],
      finalTips: parsed.finalTips ?? [],
      generatedAtUtc: new Date().toISOString(),
    };
    const saveRes = await durableStore.saveReviewH1(record);
    res.json({ ...record, cached: false, savedPermanently: saveRes.persisted });
  } catch (err) {
    console.error('[review-h1/generate]', (err as Error).message);
    res.status(503).json({ error: 'Gagal menyusun materi Review H-1.' });
  }
});

app.post('/api/interview/followup', async (req, res) => {
  try {
    const actor = await resolveAuthenticatedActor(req, req.body?.userId);
    if (!actor.ok) {
      res.status(actor.status).json({ error: actor.error });
      return;
    }
    const fuRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai_iv_followup:${actor.uid}`,
      Date.now(),
      ATTEMPT_WINDOW_MS,
      20,
    );
    if (!fuRate.allowed) {
      res.status(429).json({
        error: 'Batas pembuatan pertanyaan lanjutan per jam tercapai.',
      });
      return;
    }
    const {
      track = 'frontend',
      companyName = '',
      position = '',
      jobApplicationId = '',
      interviewSessionId = '',
      targetJobRequirements = '',
      previousAnswers = [],
    } = req.body ?? {};

    const cleanIvSid = String(interviewSessionId || '').trim();
    let officialStageAnswers = previousAnswers;
    if (cleanIvSid) {
      const session = await durableStore.getInterviewSession(cleanIvSid);
      if (!session || session.userId !== actor.uid) {
        res.status(403).json({ error: 'Sesi wawancara tidak ditemukan atau bukan milik Anda.' });
        return;
      }
      if (session.jobApplicationId !== String(jobApplicationId) ||
          normalizeCanonicalTrack(track) !== normalizeCanonicalTrack(session.track)) {
        res.status(403).json({ error: 'Sesi wawancara tidak cocok dengan lowongan atau bidang.' });
        return;
      }
      if (session.status !== 'IN_PROGRESS' || session.currentStage !== 4 || session.stages.length !== 4) {
        res.status(409).json({ error: 'Selesaikan empat tahap wawancara sebelum pertanyaan lanjutan.' });
        return;
      }
      if (session.followUpQuestionGenerated && session.officialQuestions?.[4]) {
        res.json({ question: session.officialQuestions[4], focusArea: '', cached: true });
        return;
      }
      officialStageAnswers = session.stages.map(({ stageIndex, question, transcript }) => ({
        stage: stageIndex + 1, question, transcript,
      }));
    } else if (jobApplicationId) {
      res.status(400).json({ error: 'Sesi wawancara resmi wajib disertakan.' });
      return;
    }

    if (actor.verified && jobApplicationId) {
      const eligibility = await durableStore.fetchUserEligibility(
        actor.uid,
        String(jobApplicationId),
      );
      if (
        eligibility &&
        (!eligibility.competencyPassed ||
          (eligibility.latestCompetencyScore !== null &&
            eligibility.latestCompetencyScore < 90))
      ) {
        res.status(403).json({
          error:
            'Wawancara hanya terbuka setelah lulus Tes Kompeten (nilai minimal 90) pada lowongan yang sama.',
        });
        return;
      }
    }

    if (!apiKey) {
      if (cleanIvSid) {
        const session = await durableStore.getInterviewSession(cleanIvSid);
        const fallback = session?.officialQuestions?.[4];
        if (fallback && session?.userId === actor.uid &&
            session.status === 'IN_PROGRESS' && session.currentStage === 4) {
          const saved = await durableStore.setInterviewFollowUpQuestion(cleanIvSid, actor.uid, fallback);
          const latest = await durableStore.getInterviewSession(cleanIvSid);
          if ((saved || latest?.followUpQuestionGenerated) && latest?.officialQuestions?.[4]) {
            res.json({ question: latest.officialQuestions[4], focusArea: '', fallback: true });
            return;
          }
        }
      }
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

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
          ? `Persyaratan lowongan: ${wrapUntrustedInput('job_requirements', String(targetJobRequirements), 2500)}`
          : '',
        `Jawaban kandidat pada pertanyaan 1-4:\n${wrapUntrustedInput('previous_answers', JSON.stringify(officialStageAnswers), 8000)}`,
        'WAJIB menggali secara spesifik jawaban kandidat sebelumnya (jangan membuat pertanyaan generik).',
      ]
        .filter(Boolean)
        .join('\n'),
      config: {
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 1024,
        responseMimeType: 'application/json',
        responseJsonSchema: schema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      question?: string;
      focusArea?: string;
    };
    if (typeof parsed.question !== 'string' || !parsed.question.trim()) {
      res.status(502).json({ error: 'Pertanyaan lanjutan tidak valid.' });
      return;
    }
    if (cleanIvSid) {
      const committed = await durableStore.setInterviewFollowUpQuestion(
        cleanIvSid, actor.uid, parsed.question.trim(),
      );
      if (!committed) {
        const latest = await durableStore.getInterviewSession(cleanIvSid);
        if (latest?.userId === actor.uid && latest.followUpQuestionGenerated &&
            latest.status === 'IN_PROGRESS' && latest.currentStage === 4 &&
            latest.officialQuestions?.[4]) {
          res.json({ question: latest.officialQuestions[4], focusArea: '', cached: true });
          return;
        }
        res.status(409).json({ error: 'Pertanyaan lanjutan tidak dapat disimpan.' });
        return;
      }
      const latest = await durableStore.getInterviewSession(cleanIvSid);
      res.json({ ...parsed, question: latest?.officialQuestions?.[4] ?? parsed.question.trim().slice(0, 1000) });
      return;
    }
    res.json(parsed);
  } catch (err) {
    console.error('[interview/followup]', (err as Error).message);
    res.status(503).json({ error: 'Gagal membuat pertanyaan lanjutan adaptif.' });
  }
});

app.post('/api/interview/evaluate', async (req, res) => {
  const nowUtcIso = new Date().toISOString();
  const {
    track,
    question = '',
    transcript = '',
    jobApplicationId = '',
    interviewSessionId = '',
    cameraFocusPercent = null,
    totalDurationSeconds = 0,
  } = req.body ?? {};
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }

  let claimedInterviewSessionId = '';
  let claimedInterviewClaimId = '';
  let officialQuestion = String(question);
  let officialTranscript = String(transcript);
  let officialDurationSec = Number(totalDurationSeconds || 0);

  try {
    if (actor.verified && jobApplicationId) {
      const eligibility = await durableStore.fetchUserEligibility(
        actor.uid,
        String(jobApplicationId),
      );
      if (
        eligibility &&
        (!eligibility.competencyPassed ||
          (eligibility.latestCompetencyScore !== null &&
            eligibility.latestCompetencyScore < 90))
      ) {
        res.status(403).json({
          error:
            'Wawancara hanya terbuka setelah lulus Tes Kompeten (nilai minimal 90) pada lowongan yang sama.',
        });
        return;
      }
    }

    // P0-04 / SEC-008: `interviewSessionId` WAJIB untuk setiap evaluasi wawancara resmi.
    // Validasi kepemilikan, jobApplicationId, dan track SEBELUM mengambil atomic claim!
    const cleanIvSessionId = String(interviewSessionId || '').trim();
    if (!cleanIvSessionId) {
      res.status(400).json({
        error:
          'interviewSessionId wajib disertakan. Selesaikan 5 tahap wawancara resmi secara berurutan terlebih dahulu.',
      });
      return;
    }
    const preCheckSession = await durableStore.getInterviewSession(cleanIvSessionId);
    if (!preCheckSession) {
      res.status(404).json({ error: 'Sesi wawancara resmi tidak ditemukan.' });
      return;
    }
    if (preCheckSession.userId !== 'anonymous' && preCheckSession.userId !== actor.uid) {
      res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi wawancara ini.' });
      return;
    }
    if (
      jobApplicationId &&
      preCheckSession.jobApplicationId &&
      preCheckSession.jobApplicationId !== String(jobApplicationId)
    ) {
      res.status(403).json({
        error: 'Sesi wawancara tidak cocok dengan lowongan yang dipilih.',
      });
      return;
    }
    const reqCanonicalTrack = track ? normalizeCanonicalTrack(track) : null;
    const sessCanonicalTrack = normalizeCanonicalTrack(preCheckSession.track);
    if (
      track &&
      (!reqCanonicalTrack ||
        !sessCanonicalTrack ||
        reqCanonicalTrack !== sessCanonicalTrack)
    ) {
      res.status(403).json({
        error: 'Bidang karier pada evaluasi tidak cocok dengan sesi wawancara resmi.',
      });
      return;
    }

    const claim = await durableStore.claimInterviewEvaluation(
      cleanIvSessionId,
      actor.uid,
    );
    if (claim.outcome === 'not_found') {
      res.status(404).json({ error: 'Sesi wawancara resmi tidak ditemukan.' });
      return;
    }
    if (claim.outcome === 'forbidden') {
      res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi wawancara ini.' });
      return;
    }
    if (claim.outcome === 'incomplete') {
      res.status(409).json({
        error:
          'Seluruh 5 tahap wawancara harus diselesaikan secara berurutan sebelum evaluasi dimulai.',
      });
      return;
    }
    if (claim.outcome === 'already_processing') {
      res.status(202).json({
        processing: true,
        evaluationStatus: 'PENDING_EVALUATION',
        message: 'Evaluasi wawancara sedang diproses.',
      });
      return;
    }
    if (claim.outcome === 'already_evaluated' && claim.session?.evaluation) {
      const saved = claim.session.evaluation;
      const originalCompletedAt = typeof saved.completedAtUtc === 'string'
        ? saved.completedAtUtc : nowUtcIso;
      const recovered = await durableStore.writeOfficialInterviewOutcome({
        uid: actor.uid,
        jobApplicationId: claim.session.jobApplicationId,
        evaluation: saved,
        evaluationStatus: 'EVALUATED',
        completedAtUtc: originalCompletedAt,
      });
      res.json({
        ...saved,
        idempotent: true,
        savedPermanently: recovered.persisted,
        firstDailyQuestAvailableAtUtc: recovered.firstDailyQuestAvailableAtUtc ?? null,
      });
      return;
    }
    const ivSession = claim.session!;
    claimedInterviewSessionId = ivSession.interviewSessionId;
    claimedInterviewClaimId = claim.claimId ?? '';
    officialQuestion = ivSession.stages
      .map((s) => `Q${s.stageIndex + 1}: ${s.question}`)
      .join('\n');
    officialTranscript = ivSession.stages
      .map((s) => `Q${s.stageIndex + 1} (${s.officialElapsedSec}s): ${s.transcript}`)
      .join('\n\n');
    officialDurationSec = ivSession.stages.reduce(
      (sum, s) => sum + s.officialElapsedSec,
      0,
    );

    // P1-04 / SEC-003: Durable per-user rate limit (hanya dihitung untuk evaluasi baru, bukan idempotent retry).
    const ivRate = await durableStore.checkAndIncrementAttemptRateLimit(
      `ai_iv_eval:${actor.uid}`,
      Date.now(),
      ATTEMPT_WINDOW_MS,
      12,
    );
    if (!ivRate.allowed) {
      await durableStore.finalizeInterviewSessionEvaluation(
        claimedInterviewSessionId,
        claimedInterviewClaimId,
        'PENDING_EVALUATION',
      );
      res.status(429).json({
        error: 'Batas evaluasi wawancara per jam tercapai. Coba lagi beberapa saat lagi.',
      });
      return;
    }

    if (!apiKey) {
      if (claimedInterviewSessionId && claimedInterviewClaimId) {
        await durableStore.finalizeInterviewSessionEvaluation(
          claimedInterviewSessionId,
          claimedInterviewClaimId,
          'PENDING_EVALUATION',
        );
      }
      const pendingSave = jobApplicationId
        ? await durableStore.writeOfficialInterviewOutcome({
            uid: actor.uid,
            jobApplicationId: String(jobApplicationId),
            evaluation: {
              question: officialQuestion,
              transcript: officialTranscript,
              contentScore: 0,
              fluencyScore: 0,
              confidenceScore: 0,
              cameraFocusScore: typeof cameraFocusPercent === 'number' ? cameraFocusPercent : 0,
              cameraFocusMeasured: typeof cameraFocusPercent === 'number',
              isMeasurementIncomplete: true,
              feedback:
                'Transkrip wawancara tersimpan. Evaluasi AI tertunda karena layanan belum siap.',
            },
            evaluationStatus: 'PENDING_EVALUATION',
            completedAtUtc: nowUtcIso,
          })
        : { persisted: false };
      res.status(503).json({
        evaluationStatus: 'PENDING_EVALUATION',
        savedPermanently: pendingSave.persisted,
        error: 'GEMINI_API_KEY belum dikonfigurasi di server.',
      });
      return;
    }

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
        `Bidang: ${track}. Total durasi bicara: ${officialDurationSec} detik.`,
        `Pertanyaan: ${wrapUntrustedInput('interview_questions', officialQuestion, 4000)}`,
        `Transkrip aktual kandidat: ${wrapUntrustedInput('interview_transcript', officialTranscript, 12000)}`,
        hasCamera
          ? `Data aktual fokus kamera dari perangkat CBT: ${cameraFocusPercent}/100.`
          : 'Data fokus kamera belum tersedia (set cameraFocusScore = 0).',
        'Aturan penting:',
        '- Nilai contentScore, fluencyScore, dan confidenceScore (cara penyampaian yang dapat diamati) murni dari transkrip dan durasi aktual.',
        '- JANGAN menyimpulkan kondisi psikologis dan JANGAN mengarang pengalaman baru pada betterAnswerExample.',
        '- Berikan strengths (2-3 poin), weaknesses (2-3 poin), betterAnswerExample (perbaikan dengan mempertahankan gaya bahasa & pengalaman kandidat), dan practiceRecommendation.',
      ].join('\n'),
      config: {
        systemInstruction: AI_PROMPT_INJECTION_SYSTEM_GUARD,
        maxOutputTokens: 2048,
        responseMimeType: 'application/json',
        responseJsonSchema: detailedInterviewSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    const payload = {
      ...parsed,
      question: officialQuestion,
      transcript: officialTranscript,
      sessionId: claimedInterviewSessionId || undefined,
      cameraFocusMeasured: hasCamera,
      isMeasurementIncomplete: false,
      evaluationStatus: 'EVALUATED' as const,
      completedAtUtc: nowUtcIso,
    };

    if (claimedInterviewSessionId && claimedInterviewClaimId) {
      const fin = await durableStore.finalizeInterviewSessionEvaluation(
        claimedInterviewSessionId,
        claimedInterviewClaimId,
        'EVALUATED',
        payload,
      );
      if (!fin.committed) {
        res.status(409).json({
          error: 'Klaim evaluasi wawancara sudah kedaluwarsa atau digantikan.',
        });
        return;
      }
    }

    const writeOutcome = jobApplicationId
      ? await durableStore.writeOfficialInterviewOutcome({
          uid: actor.uid,
          jobApplicationId: String(jobApplicationId),
          evaluation: payload,
          evaluationStatus: 'EVALUATED',
          completedAtUtc: nowUtcIso,
        })
      : { persisted: false, firstDailyQuestAvailableAtUtc: undefined };

    res.json({
      ...payload,
      savedPermanently: writeOutcome.persisted,
      firstDailyQuestAvailableAtUtc: writeOutcome.firstDailyQuestAvailableAtUtc ?? null,
    });
  } catch (err) {
    console.error('[interview]', (err as Error).message);
    if (claimedInterviewSessionId && claimedInterviewClaimId) {
      await durableStore.finalizeInterviewSessionEvaluation(
        claimedInterviewSessionId,
        claimedInterviewClaimId,
        'PENDING_EVALUATION',
      );
    }
    const pendingSave = jobApplicationId
      ? await durableStore.writeOfficialInterviewOutcome({
          uid: actor.uid,
          jobApplicationId: String(jobApplicationId),
          evaluation: {
            question: officialQuestion,
            transcript: officialTranscript,
            contentScore: 0,
            fluencyScore: 0,
            confidenceScore: 0,
            cameraFocusScore: typeof cameraFocusPercent === 'number' ? cameraFocusPercent : 0,
            cameraFocusMeasured: typeof cameraFocusPercent === 'number',
            isMeasurementIncomplete: true,
            feedback:
              'Transkrip wawancara tersimpan. Evaluasi AI sedang tertunda dan dapat dicoba kembali tanpa mengulang wawancara.',
          },
          evaluationStatus: 'PENDING_EVALUATION',
          completedAtUtc: nowUtcIso,
        })
      : { persisted: false };
    res.status(503).json({
      evaluationStatus: 'PENDING_EVALUATION',
      savedPermanently: pendingSave.persisted,
      error: 'Gagal menilai wawancara verbal. Transkrip tetap tersimpan untuk dicoba kembali.',
    });
  }
});

// SEC-008: Manajemen sesi wawancara 5 tahap yang persisten & berurutan di server.
app.post('/api/interview/session/start', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { jobApplicationId = '', track = 'frontend' } = req.body ?? {};
  if (!String(jobApplicationId).trim()) {
    res.status(400).json({ error: 'jobApplicationId wajib diisi.' });
    return;
  }
  if (actor.verified) {
    const eligibility = await durableStore.fetchUserEligibility(
      actor.uid,
      String(jobApplicationId),
    );
    if (
      eligibility &&
      (!eligibility.competencyPassed ||
        (eligibility.latestCompetencyScore !== null &&
          eligibility.latestCompetencyScore < 90))
    ) {
      res.status(403).json({
        error:
          'Wawancara hanya terbuka setelah lulus Tes Kompeten (nilai minimal 90) pada lowongan yang sama.',
      });
      return;
    }
  }
  const session = await durableStore.startInterviewSession({
    userId: actor.uid,
    jobApplicationId: String(jobApplicationId),
    track: String(track),
  });
  res.json(session);
});

app.post('/api/interview/session/stage-submit', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const { interviewSessionId = '', stageIndex = 0, question = '', transcript = '' } =
    req.body ?? {};
  const existing = await durableStore.getInterviewSession(String(interviewSessionId));
  if (!existing) {
    res.status(404).json({ error: 'Sesi wawancara tidak ditemukan.' });
    return;
  }
  if (existing.userId !== 'anonymous' && existing.userId !== actor.uid) {
    res.status(403).json({ error: 'Anda tidak memiliki akses ke sesi wawancara ini.' });
    return;
  }
  const outcome = await durableStore.submitInterviewStage(String(interviewSessionId), {
    stageIndex: Number(stageIndex),
    question: String(question),
    transcript: String(transcript),
  });
  if (!outcome.ok) {
    res.status(409).json({ error: outcome.reason ?? 'Tahap wawancara tidak valid.' });
    return;
  }
  res.json(outcome.session);
});

// SEC-013: Pelaporan soal terautentikasi, rate-limited, terisolasi per (uid, questionId).
app.post('/api/questions/report', async (req, res) => {
  const actor = await resolveAuthenticatedActor(req, req.body?.userId);
  if (!actor.ok) {
    res.status(actor.status).json({ error: actor.error });
    return;
  }
  const rate = await durableStore.checkAndIncrementAttemptRateLimit(
    `qrep:${actor.uid}`,
    Date.now(),
    ATTEMPT_WINDOW_MS,
    20,
  );
  if (!rate.allowed) {
    res.status(429).json({ error: 'Batas pelaporan soal per jam tercapai.' });
    return;
  }
  const { questionId = '', reason = '' } = req.body ?? {};
  const cleanedId = String(questionId).trim();
  if (!cleanedId || cleanedId.length > 128) {
    res.status(400).json({ error: 'ID soal tidak valid.' });
    return;
  }
  // SEC-013: Pastikan questionId benar-benar berasal dari sesi asesmen/Daily Quest milik pengguna.
  if (actor.verified) {
    const ownsQuestion = await durableStore.verifyUserOwnsQuestion(
      actor.uid,
      cleanedId,
    );
    if (!ownsQuestion) {
      res.status(403).json({
        error: 'Soal yang dilaporkan tidak ditemukan pada riwayat asesmen Anda.',
      });
      return;
    }
  }
  const result = await durableStore.saveQuestionReport(
    actor.uid,
    cleanedId,
    String(reason),
  );
  res.json({ ok: true, ...result });
});

// SEC-018: Safe error handler (tidak pernah membocorkan stack trace atau secret internal).
app.use(
  (
    err: Error,
    _req: express.Request,
    res: express.Response,
    _next: express.NextFunction,
  ) => {
    if (err.message.includes('CORS')) {
      res.status(403).json({ error: 'Origin tidak diizinkan.' });
      return;
    }
    console.error('[ExpressError]', err.message);
    res.status(500).json({ error: 'Terjadi kesalahan internal server.' });
  },
);

if (
  !process.env.VERCEL &&
  !process.env.NODE_TEST_CONTEXT &&
  process.env.VERUJI_SKIP_LISTEN !== 'true'
) {
  app.listen(PORT, () => {
    console.log(`[Veruji Backend] Berjalan di http://localhost:${PORT}`);
  });
}

export default app;
