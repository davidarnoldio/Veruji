import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/features/assessment/data/question_mock_data.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class ScannedJobRequirement {
  const ScannedJobRequirement({
    required this.companyName,
    required this.position,
    required this.track,
    required this.requirementsSummary,
    required this.keyRequirements,
  });

  final String companyName;
  final String position;
  final CareerTrack track;
  final String requirementsSummary;
  final List<String> keyRequirements;
}

class GeneratedAssessmentSession {
  const GeneratedAssessmentSession({
    required this.questions,
    required this.isFromAiBackend,
    this.sessionId,
  });

  final List<AssessmentQuestion> questions;
  final bool isFromAiBackend;
  final String? sessionId;
}

/// Repository asesmen adaptif yang menghubungi backend Veruji (Gemini API di server).
/// Tidak pernah menyimpan API key di aplikasi Flutter.
/// Jika `VERUJI_API_BASE_URL` tidak diatur atau server tidak aktif, otomatis fallback lokal.
class AiAssessmentRepository {
  AiAssessmentRepository({
    String? baseUrl,
    http.Client? client,
  })  : _baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'VERUJI_API_BASE_URL',
                  defaultValue: 'https://backend-nine-flame-69.vercel.app',
                ))
            .trim(),
        _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;
  final List<String> _seenPrompts = <String>[];

  /// Memasukkan seluruh riwayat soal yang pernah dikerjakan user (lintas bab/level)
  /// dari Firestore agar tidak pernah diulang kembali pada bab berbeda.
  void seedSeenPrompts(Iterable<String> prompts) {
    for (final raw in prompts) {
      final prompt = raw.trim();
      if (prompt.isNotEmpty && !_seenPrompts.contains(prompt)) {
        _seenPrompts.add(prompt);
      }
    }
    if (_seenPrompts.length > 80) {
      _seenPrompts.removeRange(0, _seenPrompts.length - 80);
    }
  }

  void clearSeenPrompts() {
    _seenPrompts.clear();
  }

  void _rememberPrompts(List<AssessmentQuestion> questions) {
    seedSeenPrompts(questions.map((q) => q.prompt));
  }

  bool get isRemoteConfigured => _baseUrl.isNotEmpty;

  Future<GeneratedAssessmentSession> generateSession({
    required CareerTrack track,
    required int level,
    required String mode,
    required QuestionDifficulty adaptiveDifficulty,
    required List<String> retrainTopics,
    String? targetJobRequirements,
    String? moduleMaterialContext,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/assessment/generate');
        final response = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'track': track.name,
                'level': level,
                'mode': mode,
                'adaptiveDifficulty': adaptiveDifficulty.name,
                'retrainTopics': retrainTopics,
                'seenQuestionPrompts': _seenPrompts.take(50).toList(),
                'randomSeed': Random().nextInt(1 << 30),
                'targetJobRequirements': targetJobRequirements ?? '',
                'moduleMaterialContext': moduleMaterialContext ?? '',
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final sessionId = data['sessionId'] as String?;
          final rawList = (data['questions'] as List<dynamic>? ?? const []);
          final questions = rawList.map((item) {
            final map = item as Map<String, dynamic>;
            return AssessmentQuestion(
              id: map['id'] as String? ?? 'ai_q',
              topic: map['topic'] as String? ?? 'Umum',
              type: (map['type'] as String?) == 'syntaxCompletion'
                  ? QuestionType.syntaxCompletion
                  : QuestionType.essay,
              difficulty: _parseDifficulty(map['difficulty'] as String?),
              prompt: map['prompt'] as String? ?? '',
              hint: map['hint'] as String? ?? '',
              expectedKeywords: const <String>[],
              codeBefore: map['codeBefore'] as String?,
              codeAfter: map['codeAfter'] as String?,
            );
          }).toList(growable: false);

          if (questions.isNotEmpty) {
            _rememberPrompts(questions);
            return GeneratedAssessmentSession(
              sessionId: sessionId,
              questions: questions,
              isFromAiBackend: true,
            );
          }
        }
      } catch (_) {
        // Fallback otomatis ke soal lokal jika backend belum aktif.
      }
    }

    final fallback = List<AssessmentQuestion>.from(
      QuestionMockData.questionsFor(
        track: track,
        level: level,
        adaptiveDifficulty: adaptiveDifficulty,
      ),
    )..shuffle(Random());
    _rememberPrompts(fallback);
    return GeneratedAssessmentSession(
      questions: fallback,
      isFromAiBackend: false,
    );
  }

  Future<AssessmentResult> gradeSession({
    required GeneratedAssessmentSession session,
    required List<QuestionAnswerRecord> records,
    required int level,
  }) async {
    if (session.isFromAiBackend &&
        session.sessionId != null &&
        isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/assessment/grade');
        final response = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'sessionId': session.sessionId,
                'answers': records
                    .map(
                      (r) => {
                        'questionId': r.question.id,
                        'answer': r.answer,
                        'elapsedSeconds': r.elapsed.inSeconds,
                        'timedOut': r.timedOut,
                      },
                    )
                    .toList(),
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final score = (data['score'] as num?)?.round() ?? 0;
          final passed = data['passed'] as bool? ?? (score >= LevelNode.passingScore);
          final nextDiff = _parseDifficulty(
            data['nextRecommendedDifficulty'] as String?,
          );

          final evalList = (data['evaluations'] as List<dynamic>? ?? const []);
          final evalById = <String, ({bool isCorrect, String? feedback})>{};
          for (final e in evalList) {
            final map = e as Map<String, dynamic>;
            final qId = map['questionId'] as String?;
            if (qId != null) {
              evalById[qId] = (
                isCorrect: map['isCorrect'] as bool? ?? false,
                feedback: map['feedback'] as String?,
              );
            }
          }

          final updatedRecords = records.map((r) {
            final serverEval = evalById[r.question.id];
            if (serverEval == null) return r;
            return QuestionAnswerRecord(
              question: r.question,
              answer: r.answer,
              elapsed: r.elapsed,
              isCorrect: serverEval.isCorrect,
              isSlow: r.isSlow,
              timedOut: r.timedOut,
              aiFeedback: serverEval.feedback,
            );
          }).toList(growable: false);

          return AssessmentResult(
            level: level,
            score: score,
            passed: passed,
            terminatedByViolation: false,
            records: updatedRecords,
            nextRecommendedDifficulty: nextDiff,
          );
        }
      } catch (_) {
        // Lanjut ke penilaian lokal bila server tidak terjangkau.
      }
    }

    final correctCount = records.where((r) => r.isCorrect).length;
    final score =
        records.isEmpty ? 0 : ((correctCount / records.length) * 100).round();
    final slowOrTimeoutCount =
        records.where((r) => r.isSlow || r.timedOut).length;
    final nextDifficulty = (score >= 90 && slowOrTimeoutCount == 0)
        ? QuestionDifficulty.hard
        : (score >= 70 ? QuestionDifficulty.medium : QuestionDifficulty.easy);

    return AssessmentResult(
      level: level,
      score: score,
      passed: score >= LevelNode.passingScore,
      terminatedByViolation: false,
      records: records,
      nextRecommendedDifficulty: nextDifficulty,
    );
  }

  Future<InterviewEvaluation> evaluateInterview({
    required CareerTrack track,
    required String question,
    required String transcript,
    int cameraFocusPercent = 90,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/interview/evaluate');
        final response = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'track': track.fullName,
                'question': question,
                'transcript': transcript,
                'cameraFocusPercent': cameraFocusPercent,
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          return InterviewEvaluation(
            question: question,
            transcript: transcript,
            contentScore: (data['contentScore'] as num?)?.round() ?? 80,
            fluencyScore: (data['fluencyScore'] as num?)?.round() ?? 80,
            confidenceScore: (data['confidenceScore'] as num?)?.round() ?? 80,
            cameraFocusScore:
                (data['cameraFocusScore'] as num?)?.round() ?? cameraFocusPercent,
            feedback: data['feedback'] as String? ??
                'Jawaban sudah dievaluasi oleh AI Veruji.',
          );
        }
      } catch (_) {
        // Fallback lokal bila backend tidak aktif.
      }
    }

    final wordCount = transcript.split(RegExp(r'\s+')).length;
    return InterviewEvaluation(
      question: question,
      transcript: transcript,
      contentScore: (wordCount >= 20 ? 89 : 76).clamp(60, 95),
      fluencyScore: (wordCount >= 16 ? 86 : 78).clamp(60, 95),
      confidenceScore: 84,
      cameraFocusScore: cameraFocusPercent,
      feedback: wordCount >= 20
          ? 'Jawaban terstruktur dengan baik dan langsung menjawab inti pertanyaan. Pertahankan kontak mata ke kamera.'
          : 'Jawaban cukup singkat. Tambahkan contoh konkret agar penilaian isi jawaban lebih kuat.',
    );
  }

  Future<void> reportQuestion(String questionId) async {
    if (!isRemoteConfigured) return;
    try {
      await _client
          .post(
            Uri.parse('$_baseUrl/api/questions/report'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'questionId': questionId}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Abaikan error jaringan untuk pelaporan latar belakang.
    }
  }

  /// Menghasilkan 5 soal wawancara acak yang berbeda-beda tiap sesi/user,
  /// diselaraskan dengan bidang yang dilamar & persyaratan lowongan target.
  List<String> generateRandomizedInterviewQuestions({
    required CareerTrack track,
    String? targetJobRequirements,
    String? targetCompany,
    String? targetPosition,
    int count = 5,
  }) {
    final rng = Random();
    final pool = List<String>.from(
      switch (track) {
        CareerTrack.frontend => const [
            'Bagaimana Anda memastikan tampilan web tetap nyaman, cepat, dan mudah dibaca di layar ponsel maupun desktop?',
            'Jelaskan cara Anda mengelola state aplikasi web agar komponen tidak sering re-render tanpa perlu.',
            'Bagaimana pendekatan Anda saat menerjemahkan desain Figma menjadi halaman web yang aksesibel untuk pengguna keyboard dan pembaca layar?',
            'Ceritakan cara Anda mendebug bug layout CSS atau masalah responsivitas yang hanya muncul di perangkat tertentu.',
            'Bagaimana Anda mengoptimalkan waktu muat halaman web (Core Web Vitals / LCP) yang memiliki banyak gambar dan aset?',
            'Apa perbedaan penanganan asynchronous data fetching dengan error state dan loading skeleton yang baik menurut Anda?',
            'Bagaimana Anda menjaga struktur komponen frontend tetap rapi dan mudah dirawat saat fitur terus bertambah?',
          ],
        CareerTrack.backend => const [
            'Bagaimana cara Anda menjaga keamanan endpoint API, autentikasi pengguna, dan kerahasiaan kunci layanan eksternal?',
            'Jelaskan bagaimana Anda merancang struktur skema database dan indeks agar kueri tetap cepat saat data bertambah besar.',
            'Bagaimana strategi Anda menangani kegagalan layanan pihak ketiga (timeout, rate limit, atau server error) di sisi backend?',
            'Ceritakan cara Anda memvalidasi input pengguna di server untuk mencegah celah keamanan seperti injeksi data.',
            'Bagaimana Anda menentukan kapan harus menggunakan caching dan bagaimana menjaga data cache tetap sinkron?',
            'Apa langkah yang Anda lakukan saat menemukan endpoint API yang lambat di lingkungan produksi?',
            'Bagaimana Anda merancang respons error API yang konsisten dan mudah dipahami oleh tim frontend/mobile?',
          ],
        CareerTrack.mobile => const [
            'Bagaimana Anda menjaga performa aplikasi mobile tetap 60 FPS saat menampilkan daftar data yang sangat panjang dan gambar?',
            'Jelaskan arsitektur pemisahan UI, logika bisnis, dan lapisan data yang biasa Anda terapkan pada proyek mobile.',
            'Bagaimana Anda menangani kondisi jaringan tidak stabil atau offline pada aplikasi mobile agar pengalaman pengguna tetap aman?',
            'Ceritakan cara Anda mengelola izin perangkat sensitif seperti kamera, mikrofon, dan penyimpanan agar transparan bagi pengguna.',
            'Bagaimana pendekatan Anda saat menguji alur penting aplikasi mobile sebelum merilis versi baru?',
            'Apa langkah Anda untuk mendeteksi dan memperbaiki masalah kebocoran memori atau tampilan overflow di berbagai ukuran layar?',
            'Bagaimana Anda mengamankan data lokal dan sesi login pengguna pada perangkat mobile?',
          ],
        CareerTrack.uiux => const [
            'Bagaimana proses Anda saat pengguna terlihat bingung pada alur layar utama di sesi uji kegunaan prototipe?',
            'Jelaskan cara Anda menyeimbangkan kebutuhan bisnis dengan kenyamanan serta aksesibilitas pengguna awam.',
            'Bagaimana Anda menyusun arsitektur informasi dan hierarki visual untuk layar yang memiliki banyak data penting?',
            'Ceritakan bagaimana Anda melakukan handoff desain dan spesifikasi komponen kepada tim developer agar hasil akhir presisi.',
            'Bagaimana Anda menentukan ukuran target sentuh, kontras warna, dan umpan balik interaksi pada desain aplikasi mobile?',
            'Apa metode riset cepat yang Anda pilih ketika waktu pengembangan terbatas namun keputusan desain tetap harus berbasis data?',
            'Bagaimana Anda mengevaluasi apakah revisi desain yang dibuat benar-benar memecahkan masalah pengguna?',
          ],
      },
    )..shuffle(rng);

    final selected = pool.take(count).toList();

    // Sisipkan soal khusus yang langsung mengacu pada persyaratan lowongan perusahaan target!
    final req = targetJobRequirements?.trim() ?? '';
    if (req.isNotEmpty) {
      final roleLabel = (targetPosition != null && targetPosition.isNotEmpty)
          ? targetPosition
          : track.fullName;
      final companyLabel = (targetCompany != null && targetCompany.isNotEmpty)
          ? ' di $targetCompany'
          : '';
      final reqSnippet = req.length > 130 ? '${req.substring(0, 130)}...' : req;
      selected[0] =
          'Untuk posisi $roleLabel$companyLabel, lowongan mensyaratkan: "$reqSnippet". Jelaskan pengalaman atau proyek nyata Anda yang paling membuktikan kesiapan pada syarat tersebut.';
      if (selected.length >= 3) {
        selected[2] =
            'Dari persyaratan $roleLabel$companyLabel tersebut, bagian teknis mana yang paling Anda kuasai dan bagian mana yang sedang Anda perkuat? Jelaskan rencana belajarnya.';
      }
    }

    return selected;
  }

  /// Memindai foto/screenshot lowongan kerja menggunakan AI untuk mengekstrak
  /// nama perusahaan, posisi, bidang, dan daftar job requirements spesifik.
  Future<ScannedJobRequirement> scanJobRequirementImage({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    required CareerTrack fallbackTrack,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/jobs/scan-screenshot');
        final response = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'fileName': fileName,
                'mimeType': mimeType,
                'base64Data': base64Encode(bytes),
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final reqs = (data['keyRequirements'] as List<dynamic>? ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false);
          return ScannedJobRequirement(
            companyName: (data['companyName'] as String?)?.trim().isNotEmpty ==
                    true
                ? (data['companyName'] as String).trim()
                : 'Perusahaan Target',
            position:
                (data['position'] as String?)?.trim().isNotEmpty == true
                    ? (data['position'] as String).trim()
                    : 'Junior ${fallbackTrack.fullName}',
            track: _parseTrack(data['track'] as String?),
            requirementsSummary:
                (data['requirementsSummary'] as String?)?.trim().isNotEmpty ==
                        true
                    ? (data['requirementsSummary'] as String).trim()
                    : reqs.join(', '),
            keyRequirements: reqs,
          );
        }
      } catch (_) {
        // Lanjut ke pemindaian lokal cerdas.
      }
    }

    // Pemindaian lokal dari nama berkas & bidang aktif agar tetap menghasilkan
    // daftar requirement spesifik yang bisa langsung diedit/dikonfirmasi user.
    final lower = fileName.toLowerCase();
    CareerTrack detectedTrack = fallbackTrack;
    if (lower.contains('back') || lower.contains('api') || lower.contains('node')) {
      detectedTrack = CareerTrack.backend;
    } else if (lower.contains('mobile') || lower.contains('flutter') || lower.contains('android')) {
      detectedTrack = CareerTrack.mobile;
    } else if (lower.contains('ui') || lower.contains('ux') || lower.contains('design')) {
      detectedTrack = CareerTrack.uiux;
    } else if (lower.contains('front') || lower.contains('react') || lower.contains('web')) {
      detectedTrack = CareerTrack.frontend;
    }

    final cleanName = fileName
        .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
        .replaceAll(RegExp(r'[_\-]+'), ' ')
        .trim();

    final reqs = switch (detectedTrack) {
      CareerTrack.frontend => const [
          'HTML Semantik, CSS Responsif, & JavaScript/TypeScript',
          'Penguasaan komponen UI modern (React / Next.js / Vue)',
          'Integrasi REST API & penanganan loading/error state',
          'Aksesibilitas dasar & kolaborasi Git',
        ],
      CareerTrack.backend => const [
          'Perancangan REST API aman & autentikasi token',
          'Basis data relasional/NoSQL (SQL, indexing, transaksi)',
          'Penanganan error, logging, & keamanan kredensial server',
          'Pengujian endpoint & manajemen versi Git',
        ],
      CareerTrack.mobile => const [
          'Pengembangan aplikasi mobile responsif (Flutter / Android / iOS)',
          'Manajemen state bersih & performa scroll 60 FPS',
          'Integrasi API, penyimpanan lokal/cloud, & izin kamera/mikrofon',
          'Pengujian widget dan kesiapan rilis aplikasi',
        ],
      CareerTrack.uiux => const [
          'Riset pengguna, user flow, dan arsitektur informasi',
          'Wireframing & prototipe interaktif di Figma',
          'Design system konsisten & standar aksesibilitas kontras',
          'Uji kegunaan (usability testing) & handoff ke developer',
        ],
    };

    return ScannedJobRequirement(
      companyName: cleanName.isNotEmpty ? 'Lowongan · $cleanName' : 'Perusahaan Target',
      position: 'Junior ${detectedTrack.fullName}',
      track: detectedTrack,
      requirementsSummary: reqs.join(' · '),
      keyRequirements: reqs,
    );
  }

  Future<CareerRecommendation> analyzeCvFile({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (isRemoteConfigured) {
      try {
        final uri = Uri.parse('$_baseUrl/api/cv/analyze');
        final response = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'fileName': fileName,
                'mimeType': mimeType,
                'base64Data': base64Encode(bytes),
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final primary = _parseTrack(data['primaryTrack'] as String?);
          var alternative = _parseTrack(data['alternativeTrack'] as String?);
          if (alternative == primary) {
            alternative = primary == CareerTrack.frontend
                ? CareerTrack.uiux
                : CareerTrack.frontend;
          }
          final skills = (data['detectedSkills'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .where((e) => e.trim().isNotEmpty)
              .toList(growable: false);
          final strengths = (data['strengths'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .where((e) => e.trim().isNotEmpty)
              .toList(growable: false);
          final improvements =
              (data['improvementAreas'] as List<dynamic>? ?? const [])
                  .map((e) => e.toString())
                  .where((e) => e.trim().isNotEmpty)
                  .toList(growable: false);

          return CareerRecommendation(
            sourceLabel: 'Analisis CV AI · $fileName',
            primaryTrack: primary,
            alternativeTrack: alternative,
            primaryMatchPercent:
                (data['primaryMatchPercent'] as num?)?.toInt().clamp(60, 98) ??
                    88,
            alternativeMatchPercent: (data['alternativeMatchPercent'] as num?)
                    ?.toInt()
                    .clamp(50, 88) ??
                74,
            educationSummary: data['educationSummary'] as String?,
            experienceSummary: data['experienceSummary'] as String?,
            detectedFieldSummary: data['detectedFieldSummary'] as String?,
            summary: data['summary'] as String? ??
                'Berkas CV berhasil dianalisis secara mendalam.',
            detectedSkills: skills.isEmpty ? const ['Analisis CV'] : skills,
            strengths: strengths,
            improvementAreas: improvements,
          );
        }
      } catch (_) {
        // Lanjut ke pemindaian isi berkas lokal.
      }
    }

    return _analyzeCvLocally(fileName: fileName, bytes: bytes);
  }

  CareerRecommendation _analyzeCvLocally({
    required String fileName,
    required Uint8List bytes,
  }) {
    // Ekstrak teks mentah yang terbaca dari berkas PDF/dokumen + nama berkas.
    final rawText = latin1.decode(bytes, allowInvalid: true);
    final corpus = '${fileName.toLowerCase()} ${rawText.toLowerCase()}';

    const trackKeywords = <CareerTrack, Map<String, String>>{
      CareerTrack.frontend: {
        'react': 'React',
        'next': 'Next.js',
        'vue': 'Vue.js',
        'tailwind': 'Tailwind CSS',
        'html': 'HTML Semantik',
        'css': 'CSS Responsif',
        'javascript': 'JavaScript',
        'typescript': 'TypeScript',
        'frontend': 'Frontend Web',
        'web': 'Pengembangan Web',
      },
      CareerTrack.backend: {
        'node': 'Node.js',
        'express': 'Express.js',
        'laravel': 'Laravel',
        'php': 'PHP',
        'python': 'Python',
        'django': 'Django',
        'golang': 'Go',
        'java': 'Java / Spring',
        'sql': 'SQL & Basis Data',
        'postgres': 'PostgreSQL',
        'mysql': 'MySQL',
        'mongodb': 'MongoDB',
        'docker': 'Docker',
        'api': 'REST API',
        'backend': 'Backend Engineering',
      },
      CareerTrack.mobile: {
        'flutter': 'Flutter',
        'dart': 'Dart',
        'android': 'Android',
        'kotlin': 'Kotlin',
        'swift': 'Swift / iOS',
        'react native': 'React Native',
        'firebase': 'Firebase',
        'mobile': 'Pengembangan Mobile',
      },
      CareerTrack.uiux: {
        'figma': 'Figma',
        'wireframe': 'Wireframing',
        'prototype': 'Prototyping',
        'prototipe': 'Prototyping',
        'user research': 'User Research',
        'usability': 'Usability Testing',
        'design system': 'Design System',
        'ui/ux': 'UI/UX Design',
        'uiux': 'UI/UX Design',
        'desain': 'Desain Antarmuka',
      },
    };

    final scores = <CareerTrack, int>{
      for (final t in CareerTrack.values) t: 0,
    };
    final detectedSkills = <String>[];

    trackKeywords.forEach((track, kwMap) {
      kwMap.forEach((kw, label) {
        if (corpus.contains(kw)) {
          scores[track] = (scores[track] ?? 0) + 1;
          if (!detectedSkills.contains(label)) {
            detectedSkills.add(label);
          }
        }
      });
    });

    final ranked = CareerTrack.values.toList()
      ..sort((a, b) => (scores[b] ?? 0).compareTo(scores[a] ?? 0));

    final primary = ranked[0];
    final alternative = ranked[1];
    final primaryHits = scores[primary] ?? 0;
    final altHits = scores[alternative] ?? 0;

    final primaryMatch = (74 + primaryHits * 4).clamp(76, 95);
    final altMatch = (64 + altHits * 4).clamp(64, primaryMatch - 6);

    final educationSummary = corpus.contains('informatika') ||
            corpus.contains('computer science') ||
            corpus.contains('ilmu komputer')
        ? 'Terdeteksi latar pendidikan Ilmu Komputer / Teknik Informatika.'
        : corpus.contains('sistem informasi')
            ? 'Terdeteksi latar pendidikan Sistem Informasi / Teknologi Informasi.'
            : 'Pendidikan tercantum pada berkas $fileName dan relevan untuk jalur karier TI.';

    final experienceSummary = corpus.contains('intern') ||
            corpus.contains('magang')
        ? 'Terdeteksi pengalaman magang dan proyek aplikasi pada CV.'
        : corpus.contains('project') || corpus.contains('proyek')
            ? 'Terdeteksi riwayat pengerjaan proyek digital / portofolio pada CV.'
            : 'Profil siap diarahkan ke proyek terstruktur dan uji kompetensi level pemula-menengah.';

    final fieldDesc = switch (primary) {
      CareerTrack.frontend =>
        'CV Anda paling kuat mengarah ke bidang Pengembangan Frontend — terlihat dari pola keterampilan antarmuka web, tata letak responsif, dan interaksi pengguna. Jalur alternatif yang dekat adalah ${alternative.fullName}.',
      CareerTrack.backend =>
        'CV Anda paling kuat mengarah ke bidang Pengembangan Backend — ditandai oleh orientasi pada logika server, perancangan API, serta pengelolaan basis data. Jalur alternatif yang selaras adalah ${alternative.fullName}.',
      CareerTrack.mobile =>
        'CV Anda paling kuat mengarah ke bidang Pengembangan Mobile — menonjol pada pembangunan aplikasi Android/iOS, navigasi layar, dan integrasi layanan perangkat. Jalur alternatif yang selaras adalah ${alternative.fullName}.',
      CareerTrack.uiux =>
        'CV Anda paling kuat mengarah ke bidang Desain UI/UX — berfokus pada pengalaman pengguna, arsitektur informasi, wireframe, dan prototipe antarmuka. Jalur alternatif yang selaras adalah ${alternative.fullName}.',
    };

    final strengths = switch (primary) {
      CareerTrack.frontend => const [
          'Fondasi pembangunan antarmuka web dan komponen responsif sudah terlihat.',
          'Mudah dikembangkan menuju standar aksesibilitas dan performa produksi.',
        ],
      CareerTrack.backend => const [
          'Pemahaman alur data, API, dan logika layanan server menjadi nilai jual utama.',
          'Kuat untuk peran Junior Backend Engineer yang membutuhkan ketelitian struktur data.',
        ],
      CareerTrack.mobile => const [
          'Memiliki arah jelas pada pengembangan aplikasi lintas perangkat (Android/iOS).',
          'Siap ditingkatkan pada manajemen state, performa render, dan integrasi API.',
        ],
      CareerTrack.uiux => const [
          'Peka terhadap keterbacaan visual, alur interaksi, dan kebutuhan pengguna.',
          'Potensial membangun studi kasus portofolio yang terukur untuk rekruter.',
        ],
    };

    final improvements = switch (primary) {
      CareerTrack.frontend => const [
          'Perkuat pengujian komponen, manajemen state kompleks, dan optimasi performa web.',
          'Tambahkan metrik dampak terukur pada setiap proyek di portofolio CV.',
        ],
      CareerTrack.backend => const [
          'Perdalam keamanan autentikasi, optimasi kueri basis data, dan penanganan error API.',
          'Sertakan arsitektur sistem serta dokumentasi endpoint pada portofolio proyek.',
        ],
      CareerTrack.mobile => const [
          'Perkuat arsitektur fitur terpisah, penyimpanan lokal/cloud, dan pengujian widget.',
          'Tunjukkan hasil build aplikasi nyata beserta tantangan teknis yang diselesaikan.',
        ],
      CareerTrack.uiux => const [
          'Lengkapi studi kasus dengan temuan riset pengguna, iterasi wireframe, dan uji kegunaan.',
          'Perkuat pemahaman handoff desain ke developer agar implementasi lebih presisi.',
        ],
    };

    return CareerRecommendation(
      sourceLabel: 'Analisis CV · $fileName',
      primaryTrack: primary,
      alternativeTrack: alternative,
      primaryMatchPercent: primaryMatch,
      alternativeMatchPercent: altMatch,
      educationSummary: educationSummary,
      experienceSummary: experienceSummary,
      detectedFieldSummary: fieldDesc,
      summary:
          'Pemindaian berkas $fileName selesai. ${primary.fullName} menjadi rekomendasi utama ($primaryMatch%) diikuti ${alternative.fullName} ($altMatch%).',
      detectedSkills: detectedSkills.isEmpty
          ? [primary.fullName, 'Pemecahan Masalah', 'Kolaborasi Tim']
          : detectedSkills.take(8).toList(growable: false),
      strengths: strengths,
      improvementAreas: improvements,
    );
  }

  CareerTrack _parseTrack(String? raw) {
    return switch (raw) {
      'backend' => CareerTrack.backend,
      'mobile' => CareerTrack.mobile,
      'uiux' => CareerTrack.uiux,
      _ => CareerTrack.frontend,
    };
  }

  QuestionDifficulty _parseDifficulty(String? raw) {
    return switch (raw) {
      'easy' => QuestionDifficulty.easy,
      'hard' => QuestionDifficulty.hard,
      _ => QuestionDifficulty.medium,
    };
  }
}
