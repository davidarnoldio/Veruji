import 'dotenv/config';
import cors from 'cors';
import express from 'express';
import crypto from 'node:crypto';
import { GoogleGenAI } from '@google/genai';

const app = express();
app.use(cors());
app.use(express.json({ limit: '10mb' }));

const PORT = Number(process.env.PORT ?? 8080);
const MODEL = process.env.GEMINI_MODEL ?? 'gemini-2.5-flash';
const apiKey = process.env.GEMINI_API_KEY;

if (!apiKey) {
  console.warn(
    '[Veruji Backend] GEMINI_API_KEY belum diatur. Atur di backend/.env sebelum memanggil endpoint AI.',
  );
}

const ai = new GoogleGenAI({ apiKey: apiKey ?? '' });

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
  questions: StoredQuestion[];
  createdAt: number;
}

// Penyimpanan sementara in-memory (di produksi diganti Cloud Firestore).
const sessions = new Map<string, AssessmentSession>();
const reportedQuestions = new Set<string>();

function questionCountFor(level: number, mode: string): number {
  if (mode === 'daily_quest') return 4;
  if (level <= 3) return 3;
  if (level <= 9) return 4;
  return 5;
}

function difficultyPlanFor(
  level: number,
  adaptiveDifficulty: Difficulty,
  count: number,
): Difficulty[] {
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

app.get('/health', (_req, res) => {
  res.json({
    ok: true,
    service: 'veruji-backend',
    geminiConfigured: Boolean(apiKey),
  });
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
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const {
      track = 'frontend',
      level = 1,
      mode = 'tes_kompeten',
      adaptiveDifficulty = 'medium',
      retrainTopics = [],
      seenQuestionPrompts = [],
      targetJobRequirements = '',
      moduleMaterialContext = '',
    } = req.body ?? {};

    const count = questionCountFor(Number(level), String(mode));
    const plan = difficultyPlanFor(
      Number(level),
      adaptiveDifficulty as Difficulty,
      count,
    );

    const prompt = [
      'Kamu adalah pembuat soal asesmen karier TI untuk aplikasi Veruji dalam bahasa Indonesia.',
      `Bidang karier: ${track}. Level: ${level} dari 10. Mode: ${mode}.`,
      `Buat tepat ${count} soal unik dengan urutan tingkat kesulitan: ${plan.join(', ')}.`,
      'ATURAN WAJIB:',
      '- HANYA gunakan tipe "essay" atau "syntaxCompletion" (JANGAN pernah membuat pilihan ganda).',
      '- Untuk "syntaxCompletion", isi codeBefore dan codeAfter dengan potongan kode realistis di mana pengguna cukup melengkapi bagian sintaks yang kosong.',
      '- Untuk "essay", kosongkan codeBefore dan codeAfter.',
      '- Sertakan "rubric" penilaian objektif yang jelas untuk setiap soal.',
      moduleMaterialContext
        ? `- WAJIB SELARAS DENGAN MATERI MODUL: Semua soal harus menguji konsep dan sintaks yang diajarkan dalam materi fondasi berikut agar mahasiswa yang membaca modul dapat menjawab dengan baik:\n${moduleMaterialContext}`
        : '',
      retrainTopics.length > 0
        ? `- Wajib sisipkan variasi soal baru untuk topik yang sebelumnya salah/lambat: ${retrainTopics.join(', ')}.`
        : '',
      targetJobRequirements
        ? `- Sesuaikan konteks soal dengan syarat lowongan target: ${targetJobRequirements}.`
        : '',
      seenQuestionPrompts.length > 0
        ? `- JANGAN mengulang soal yang mirip dengan daftar ini: ${seenQuestionPrompts.slice(0, 10).join(' | ')}.`
        : '',
    ]
      .filter(Boolean)
      .join('\n');

    const response = await ai.models.generateContent({
      model: MODEL,
      contents: prompt,
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: generateResponseSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}') as {
      questions?: Array<Omit<StoredQuestion, 'id'>>;
    };

    const rawQuestions = parsed.questions ?? [];
    if (rawQuestions.length === 0) {
      res.status(502).json({ error: 'AI tidak mengembalikan daftar soal yang valid.' });
      return;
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
      questions: storedQuestions,
      createdAt: Date.now(),
    });

    // Kirim soal ke Flutter TANPA rubrik/kunci jawaban.
    res.json({
      sessionId,
      questions: storedQuestions.map(({ rubric: _rubric, ...clientQuestion }) => clientQuestion),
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

    const { sessionId, answers = [] } = req.body ?? {};
    const session = sessions.get(String(sessionId));
    if (!session) {
      res.status(404).json({ error: 'Sesi tes tidak ditemukan atau sudah kedaluwarsa.' });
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
        'Jika userAnswer kosong, beri skor 0 dan isCorrect false.',
        'Jawaban dianggap isCorrect true jika skor >= 80.',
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

    const evals = parsed.evaluations ?? [];
    const totalScore =
      evals.length === 0
        ? 0
        : Math.round(
            evals.reduce((sum, e) => sum + Math.max(0, Math.min(100, e.score)), 0) /
              evals.length,
          );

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

    sessions.delete(session.sessionId);

    res.json({
      level: session.level,
      score: totalScore,
      passed: totalScore >= 85,
      nextRecommendedDifficulty,
      evaluations: evals,
    });
  } catch (err) {
    console.error('[grade]', err);
    res.status(500).json({ error: 'Gagal menilai jawaban melalui Gemini API.' });
  }
});

app.post('/api/interview/evaluate', async (req, res) => {
  try {
    if (!apiKey) {
      res.status(503).json({ error: 'GEMINI_API_KEY belum dikonfigurasi di server.' });
      return;
    }

    const { track, question, transcript, cameraFocusPercent = 90 } = req.body ?? {};
    const response = await ai.models.generateContent({
      model: MODEL,
      contents: [
        'Kamu adalah pewawancara teknis TI Veruji. Nilai transkrip jawaban lisan kandidat dalam bahasa Indonesia.',
        `Bidang: ${track}. Pertanyaan: ${question}`,
        `Transkrip kandidat: ${transcript}`,
        `Skor fokus tatapan kamera dari perangkat CBT: ${cameraFocusPercent}/100.`,
        'Berikan nilai 0-100 untuk contentScore, fluencyScore, confidenceScore, cameraFocusScore, dan feedback konstruktif 2 kalimat.',
      ].join('\n'),
      config: {
        responseMimeType: 'application/json',
        responseJsonSchema: interviewResponseSchema,
      },
    });

    const parsed = JSON.parse(response.text ?? '{}');
    res.json(parsed);
  } catch (err) {
    console.error('[interview]', err);
    res.status(500).json({ error: 'Gagal menilai wawancara verbal.' });
  }
});

app.post('/api/questions/report', (req, res) => {
  const { questionId } = req.body ?? {};
  if (questionId) {
    reportedQuestions.add(String(questionId));
  }
  res.json({ ok: true, totalReported: reportedQuestions.size });
});

app.listen(PORT, () => {
  console.log(`[Veruji Backend] Berjalan di http://localhost:${PORT}`);
});
