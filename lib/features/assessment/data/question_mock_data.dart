import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/learn/data/module_material_data.dart';
import 'package:langkah_karier/features/level_map/data/level_mock_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Bank soal per level (hanya esai dan lengkapi sintaks, tanpa pilihan ganda).
/// Setiap level (1..10) memiliki soal unik khusus sesuai materi & topik levelnya,
/// sehingga soal Level 1 TIDAK PERNAH muncul kembali di Level 2, 3, dst.
abstract final class QuestionMockData {
  static List<AssessmentQuestion> questionsFor({
    required CareerTrack track,
    required int level,
    required QuestionDifficulty adaptiveDifficulty,
  }) {
    final safeLevel = level.clamp(1, 10);
    final targetCount = safeLevel <= 3 ? 3 : (safeLevel <= 9 ? 4 : 5);

    // Level 1 gunakan bank soal fondasi khusus Level 1 agar presisi;
    // Level 2..10 disusun 100% spesifik dari materi modul & konsep unik tiap levelnya
    // sehingga tidak ada soal yang berulang lintas level!
    if (safeLevel == 1) {
      final pool = switch (track) {
        CareerTrack.frontend => _frontendPool,
        CareerTrack.backend => _backendPool,
        CareerTrack.mobile => _mobilePool,
        CareerTrack.uiux => _uiuxPool,
      };
      return List<AssessmentQuestion>.generate(targetCount, (index) {
        final source = pool[index % pool.length];
        final difficulty = switch (index) {
          0 => QuestionDifficulty.easy,
          1 => QuestionDifficulty.medium,
          _ => QuestionDifficulty.hard,
        };
        return AssessmentQuestion(
          id: '${track.name}_lv1_q${index + 1}',
          topic: source.topic,
          type: source.type,
          difficulty: difficulty,
          prompt: source.prompt,
          hint: source.hint,
          expectedKeywords: source.expectedKeywords,
          codeBefore: source.codeBefore,
          codeAfter: source.codeAfter,
          expectedSnippet: source.expectedSnippet,
        );
      });
    }

    final blueprints = LevelMockData.blueprintsFor(track);
    final bp = blueprints[(safeLevel - 1).clamp(0, blueprints.length - 1)];
    final material = ModuleMaterialData.materialFor(
      track: track,
      level: safeLevel,
      fallbackTitle: bp.title,
      fallbackSummary: bp.topicSummary,
    );

    final sections = material.sections;
    final checklist = material.readinessChecklist;
    final generated = <AssessmentQuestion>[];

    for (var i = 0; i < targetCount; i++) {
      final diff = _adaptiveDifficultyForIndex(
        adaptiveDifficulty: adaptiveDifficulty,
        index: i,
        total: targetCount,
      );
      final sec = sections.isNotEmpty ? sections[i % sections.length] : null;

      if (i == 0 && sec != null) {
        generated.add(
          AssessmentQuestion(
            id: '${track.name}_lv${safeLevel}_q${i + 1}',
            topic: 'Bab $safeLevel · ${sec.heading}',
            type: QuestionType.essay,
            difficulty: diff,
            prompt:
                'Pada Level $safeLevel (${bp.title}), jelaskan prinsip utama dari "${sec.heading}" dan mengapa hal ini penting pada proyek ${track.fullName}.',
            hint: checklist.isNotEmpty
                ? checklist.first
                : 'Jelaskan konsep inti ${bp.title} beserta penerapannya.',
            expectedKeywords:
                _keywordsFrom('${bp.title} ${sec.heading} ${sec.explanation}'),
          ),
        );
      } else if (i == 1 && sec != null) {
        final mistake = sec.commonMistake ?? 'implementasi yang tidak terstruktur';
        generated.add(
          AssessmentQuestion(
            id: '${track.name}_lv${safeLevel}_q${i + 1}',
            topic: 'Bab $safeLevel · ${sec.heading}',
            type: QuestionType.essay,
            difficulty: diff,
            prompt:
                'Dalam materi Level $safeLevel mengenai "${sec.heading}", kesalahan umum apa yang sering terjadi (mis. terkait "$mistake") dan bagaimana cara mencegahnya?',
            hint: 'Jelaskan risiko kesalahan tersebut dan solusi teknis yang tepat.',
            expectedKeywords: _keywordsFrom('${sec.heading} $mistake'),
          ),
        );
      } else if (i == 2) {
        final takeaway = checklist.length > 1
            ? checklist[1]
            : (checklist.isNotEmpty ? checklist.first : bp.topicSummary);
        generated.add(
          AssessmentQuestion(
            id: '${track.name}_lv${safeLevel}_q${i + 1}',
            topic: 'Bab $safeLevel · Studi Kasus ${bp.title}',
            type: QuestionType.essay,
            difficulty: diff,
            prompt:
                'Studi kasus Level $safeLevel (${bp.title}): kamu diminta meninjau implementasi ${bp.topicSummary} yang bermasalah di produksi. Langkah teknis apa yang kamu lakukan untuk memperbaikinya?',
            hint: 'Kaitkan dengan poin penting: $takeaway',
            expectedKeywords:
                _keywordsFrom('${bp.title} ${bp.topicSummary} $takeaway'),
          ),
        );
      } else {
        final extraSec = sections.isNotEmpty
            ? sections[(i + 1) % sections.length]
            : null;
        final focus = extraSec?.heading ?? bp.topicSummary;
        generated.add(
          AssessmentQuestion(
            id: '${track.name}_lv${safeLevel}_q${i + 1}',
            topic: 'Bab $safeLevel · Optimasi $focus',
            type: QuestionType.essay,
            difficulty: diff,
            prompt:
                'Bagaimana cara mengukur dan memastikan kualitas implementasi "$focus" pada tahap Level $safeLevel (${bp.title}) agar siap diuji di lingkungan tim?',
            hint:
                'Sebutkan indikator keberhasilan, pengujian, atau validasi yang relevan untuk $focus.',
            expectedKeywords:
                _keywordsFrom('$focus ${bp.title} pengujian validasi'),
          ),
        );
      }
    }

    return generated;
  }

  /// 8 soal Tes Kompeten Akhir (2 Mudah 10 mnt, 4 Sedang 30 mnt, 2 Sulit 50 mnt = 90 mnt)
  /// disusun dari kriteria lowongan kerja yang diinputkan user.
  static List<AssessmentQuestion> finalCompetencyQuestionsFor({
    required CareerTrack track,
    required String jobRequirements,
  }) {
    final req = jobRequirements.trim().isEmpty
        ? 'pengembangan aplikasi ${track.fullName} siap produksi, performa, dan pengujian'
        : jobRequirements.trim();
    final kw = _keywordsFrom('$req ${track.fullName}');

    return [
      // Kelompok Mudah (2 soal · 10 menit)
      AssessmentQuestion(
        id: '${track.name}_final_e1',
        topic: 'Kriteria Lowongan · Fondasi',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.easy,
        prompt:
            'Berdasarkan syarat lowongan "$req", jelaskan komponen dasar utama yang wajib dikuasai seorang ${track.fullName} pada hari pertama kerja.',
        hint: 'Sebutkan konsep fundamental dan alat kerja yang langsung berkaitan dengan syarat lowongan.',
        expectedKeywords: kw,
      ),
      AssessmentQuestion(
        id: '${track.name}_final_e2',
        topic: 'Kriteria Lowongan · Praktik Dasar',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.easy,
        prompt:
            'Bagaimana kamu memverifikasi bahwa implementasi dasar sesuai kriteria "$req" berjalan bersih tanpa error sebelum diserahkan ke tim?',
        hint: 'Jelaskan langkah validasi dasar, linting, atau pengujian manual/otomatis.',
        expectedKeywords: kw,
      ),
      // Kelompok Sedang (4 soal · 30 menit)
      AssessmentQuestion(
        id: '${track.name}_final_m1',
        topic: 'Kriteria Lowongan · Implementasi Fitur',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.medium,
        prompt:
            'Rancang alur implementasi fitur inti yang memenuhi kebutuhan "$req" secara modular dan mudah dirawat oleh tim.',
        hint: 'Uraikan pemisahan tanggung jawab, struktur data, dan alur kerja komponen.',
        expectedKeywords: kw,
      ),
      AssessmentQuestion(
        id: '${track.name}_final_m2',
        topic: 'Kriteria Lowongan · Penanganan Error & Edge Case',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.medium,
        prompt:
            'Sebutkan minimal 3 skenario gagal (edge case) yang paling mungkin terjadi saat menerapkan "$req" dan bagaimana strategi penanganannya.',
        hint: 'Fokus pada jaringan lambat, input tidak valid, atau kondisi data kosong.',
        expectedKeywords: kw,
      ),
      AssessmentQuestion(
        id: '${track.name}_final_m3',
        topic: 'Kriteria Lowongan · Integrasi & Kolaborasi',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.medium,
        prompt:
            'Bagaimana kamu menyelaraskan kontrak data dan kolaborasi antara frontend, backend, dan QA saat mengerjakan kebutuhan "$req"?',
        hint: 'Jelaskan dokumentasi kontrak, code review, dan pengujian integrasi.',
        expectedKeywords: kw,
      ),
      AssessmentQuestion(
        id: '${track.name}_final_m4',
        topic: 'Kriteria Lowongan · Pengujian & Kualitas',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.medium,
        prompt:
            'Strategi pengujian (unit/widget/integrasi) apa yang paling tepat untuk memastikan syarat "$req" tidak mengalami regresi saat rilis baru?',
        hint: 'Jelaskan bagian paling kritis yang wajib diuji otomatis.',
        expectedKeywords: kw,
      ),
      // Kelompok Sulit — Penentu Utama Kompeten (2 soal · 50 menit)
      AssessmentQuestion(
        id: '${track.name}_final_h1',
        topic: 'Penentu Kompeten · Arsitektur & Skala Produksi',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.hard,
        prompt:
            'Studi Kasus Produksi (Penentu Kompeten): Sistem yang menerapkan "$req" tiba-tiba mengalami lonjakan trafik 10x lipat, bottleneck performa, dan kegagalan sebagian request. Susun diagnosis akar masalah serta rencana perbaikan arsitektur end-to-end.',
        hint: 'Bahas profiling bottleneck, caching/batching, isolasi kegagalan, dan metrik pemantauan.',
        expectedKeywords: kw,
      ),
      AssessmentQuestion(
        id: '${track.name}_final_h2',
        topic: 'Penentu Kompeten · Keamanan & Trade-off Teknis',
        type: QuestionType.essay,
        difficulty: QuestionDifficulty.hard,
        prompt:
            'Studi Kasus Keamanan & Trade-off (Penentu Kompeten): Dalam memenuhi kriteria "$req" dengan tenggat ketat, risiko keamanan atau utang teknis apa yang paling berbahaya, bagaimana mitigasinya tanpa mengorbankan reliabilitas produksi?',
        hint: 'Jelaskan validasi sisi server, proteksi data sensitif, dan keputusan trade-off yang terukur.',
        expectedKeywords: kw,
      ),
    ];
  }

  static List<String> _keywordsFrom(String raw) {
    final words = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 4)
        .toSet()
        .take(6)
        .toList();
    return words.isEmpty ? const ['implementasi', 'konsep', 'solusi'] : words;
  }

  static QuestionDifficulty _adaptiveDifficultyForIndex({
    required QuestionDifficulty adaptiveDifficulty,
    required int index,
    required int total,
  }) {
    return switch (adaptiveDifficulty) {
      QuestionDifficulty.easy =>
        index < total - 1 ? QuestionDifficulty.easy : QuestionDifficulty.medium,
      QuestionDifficulty.medium =>
        index == total - 1 ? QuestionDifficulty.hard : QuestionDifficulty.medium,
      QuestionDifficulty.hard =>
        index == 0 ? QuestionDifficulty.medium : QuestionDifficulty.hard,
    };
  }

  static const List<AssessmentQuestion> _frontendPool = [
    AssessmentQuestion(
      id: 'fe_1',
      topic: 'HTML Semantik',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi tag pembuka yang tepat untuk membungkus menu navigasi utama halaman.',
      codeBefore: '<header>\n  ',
      codeAfter:
          '\n    <a href="/beranda">Beranda</a>\n    <a href="/level">Peta Level</a>\n  </nav>\n</header>',
      expectedSnippet: '<nav>',
      hint: 'Gunakan elemen semantik khusus navigasi (contoh: <nav>).',
      expectedKeywords: ['<nav', 'nav'],
    ),
    AssessmentQuestion(
      id: 'fe_2',
      topic: 'Aksesibilitas Formulir',
      type: QuestionType.essay,
      prompt:
          'Mengapa elemen <label> perlu dihubungkan ke <input> menggunakan atribut for dan id? Jelaskan dampaknya bagi pengguna.',
      hint: 'Sebutkan kemudahan klik area label dan dukungan pembaca layar (screen reader).',
      expectedKeywords: ['screen reader', 'pembaca layar', 'fokus', 'klik', 'aksesibilitas'],
    ),
    AssessmentQuestion(
      id: 'fe_3',
      topic: 'CSS Flexbox',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi properti CSS agar elemen anak sejajar secara horizontal dengan jarak merata di antara ujung kiri dan kanan.',
      codeBefore: '.toolbar {\n  display: flex;\n  ',
      codeAfter: '\n  align-items: center;\n}',
      expectedSnippet: 'justify-content: space-between;',
      hint: 'Gunakan properti justify-content dengan nilai space-between.',
      expectedKeywords: ['justify-content', 'space-between'],
    ),
    AssessmentQuestion(
      id: 'fe_4',
      topic: 'Fetch API & Error Handling',
      type: QuestionType.essay,
      prompt:
          'Saat memanggil API dengan fetch(), mengapa memeriksa response.ok tetap diperlukan walaupun blok catch sudah ada?',
      hint: 'Jelaskan perilaku fetch saat menerima status HTTP 404 atau 500.',
      expectedKeywords: ['404', '500', 'status', 'reject', 'jaringan', 'http'],
    ),
    AssessmentQuestion(
      id: 'fe_5',
      topic: 'JavaScript Array',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi ekspresi berikut untuk menyaring daftar nilai yang lulus (minimal 85).',
      codeBefore: 'const lulus = scores.',
      codeAfter: '(nilai => nilai >= 85);',
      expectedSnippet: 'filter',
      hint: 'Gunakan method array bawaan untuk menyaring item.',
      expectedKeywords: ['filter'],
    ),
  ];

  static const List<AssessmentQuestion> _backendPool = [
    AssessmentQuestion(
      id: 'be_1',
      topic: 'Kode Status HTTP',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi kode status HTTP yang tepat saat resource baru berhasil dibuat melalui endpoint POST.',
      codeBefore: 'res.status(',
      codeAfter: ').json({ id: newRecord.id, status: "created" });',
      expectedSnippet: '201',
      hint: 'Gunakan kode status standar untuk Created (201).',
      expectedKeywords: ['201'],
    ),
    AssessmentQuestion(
      id: 'be_2',
      topic: 'Keamanan Kunci API AI',
      type: QuestionType.essay,
      prompt:
          'Mengapa aplikasi mobile harus mengirim permintaan ke backend terlebih dahulu sebelum menghubungi Gemini API?',
      hint: 'Jelaskan perlindungan API key, kontrol biaya/rate limit, dan validasi penilaian di server.',
      expectedKeywords: ['api key', 'bocor', 'server', 'validasi', 'rate limit', 'aman'],
    ),
    AssessmentQuestion(
      id: 'be_3',
      topic: 'Query SQL Parameterized',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi placeholder parameter agar query pencarian pengguna aman dari SQL Injection.',
      codeBefore: 'const result = await db.query(\n  "SELECT id, email FROM users WHERE email = ',
      codeAfter: '",\n  [userEmail],\n);',
      expectedSnippet: r'$1',
      hint: r'Gunakan placeholder parameter seperti $1 atau ?.',
      expectedKeywords: [r'$1', '?'],
    ),
    AssessmentQuestion(
      id: 'be_4',
      topic: 'Privasi & Retensi Data',
      type: QuestionType.essay,
      prompt:
          'Bagaimana cara backend melindungi data sensitif seperti CV dan data pengawasan tes agar risiko kebocoran minimal?',
      hint: 'Sebutkan enkripsi, pembatasan akses, penyimpanan seperlunya, dan opsi hapus akun.',
      expectedKeywords: ['enkripsi', 'akses', 'hapus', 'retensi', 'privasi', 'seperlunya'],
    ),
    AssessmentQuestion(
      id: 'be_5',
      topic: 'Cache Bank Soal',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi pengecekan cache sebelum memanggil API AI agar biaya pemakaian AI tidak membengkak.',
      codeBefore: 'const cached = await questionCache.get(cacheKey);\nif (',
      codeAfter: ') return cached;\nconst generated = await callGeminiBackend(prompt);',
      expectedSnippet: 'cached != null',
      hint: 'Periksa apakah variabel cached tersedia (mis. cached != null atau cached).',
      expectedKeywords: ['cached'],
    ),
  ];

  static const List<AssessmentQuestion> _mobilePool = [
    AssessmentQuestion(
      id: 'mob_1',
      topic: 'Stateless vs Stateful',
      type: QuestionType.essay,
      prompt:
          'Kapan kamu memilih StatefulWidget dibandingkan StatelessWidget di Flutter? Berikan satu contoh kasus nyata.',
      hint: 'Jelaskan perubahan state internal seperti input pengguna, tab aktif, atau timer.',
      expectedKeywords: ['state', 'berubah', 'interaksi', 'setstate', 'rebuild'],
    ),
    AssessmentQuestion(
      id: 'mob_2',
      topic: 'Flutter Layout',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi widget pembungkus agar teks panjang di dalam Row tidak menyebabkan RenderFlex overflow.',
      codeBefore:
          'Row(\n  children: [\n    const Icon(Icons.info_outline),\n    const SizedBox(width: 8),\n    ',
      codeAfter: '(\n      child: Text(description),\n    ),\n  ],\n)',
      expectedSnippet: 'Expanded',
      hint: 'Gunakan widget Expanded atau Flexible.',
      expectedKeywords: ['expanded', 'flexible'],
    ),
    AssessmentQuestion(
      id: 'mob_3',
      topic: 'Null Safety Dart',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi operator Dart agar mengembalikan "Belum dinilai" jika variabel score bernilai null.',
      codeBefore: 'final label = score?.toString() ',
      codeAfter: " 'Belum dinilai';",
      expectedSnippet: '??',
      hint: 'Gunakan operator if-null di Dart.',
      expectedKeywords: ['??'],
    ),
    AssessmentQuestion(
      id: 'mob_4',
      topic: 'Pengawasan di Perangkat',
      type: QuestionType.essay,
      prompt:
          'Mengapa pengecekan arah wajah/gerakan saat tes diusahakan berjalan langsung di perangkat mobile daripada mengirim video terus-menerus ke server?',
      hint: 'Jelaskan kecepatan respons, hemat kuota/biaya, dan privasi video pengguna.',
      expectedKeywords: ['cepat', 'privasi', 'video', 'kuota', 'bandwidth', 'perangkat'],
    ),
    AssessmentQuestion(
      id: 'mob_5',
      topic: 'Async Lifecycle',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi pengecekan yang diperlukan sebelum memanggil Navigator setelah proses await selesai di State.',
      codeBefore: 'await submitAnswer();\nif (!',
      codeAfter: ') return;\nNavigator.of(context).pop();',
      expectedSnippet: 'mounted',
      hint: 'Periksa properti mounted atau context.mounted.',
      expectedKeywords: ['mounted'],
    ),
  ];

  static const List<AssessmentQuestion> _uiuxPool = [
    AssessmentQuestion(
      id: 'uiux_1',
      topic: 'Hierarki Visual',
      type: QuestionType.essay,
      prompt:
          'Bagaimana cara membuat pengguna langsung mengenali aksi utama di layar tanpa menambahkan banyak warna mencolok?',
      hint: 'Bahasa soal ukuran, bobot tipografi, ruang kosong (whitespace), dan kontras tombol utama.',
      expectedKeywords: ['kontras', 'ukuran', 'spasi', 'whitespace', 'hierarki', 'fokus'],
    ),
    AssessmentQuestion(
      id: 'uiux_2',
      topic: 'Design Token JSON',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi nilai warna latar utama sesuai panduan sistem desain aplikasi ini.',
      codeBefore: '{\n  "color": {\n    "background": "',
      codeAfter: '",\n    "primary": "#3D6BFF"\n  }\n}',
      expectedSnippet: '#F6F8FC',
      hint: 'Gunakan kode hex latar terang dari palet desain (#F6F8FC).',
      expectedKeywords: ['#f6f8fc', 'f6f8fc'],
    ),
    AssessmentQuestion(
      id: 'uiux_3',
      topic: 'UX Writing Pesan Galat',
      type: QuestionType.essay,
      prompt:
          'Ubah pesan galat "Error 400: Invalid input" menjadi kalimat antarmuka berbahasa Indonesia yang membantu pengguna.',
      hint: 'Jelaskan apa yang salah dan langkah perbaikan spesifik dalam kalimat aktif.',
      expectedKeywords: ['periksa', 'isi', 'format', 'ulang', 'masukkan', 'benar'],
    ),
    AssessmentQuestion(
      id: 'uiux_4',
      topic: 'Aksesibilitas Gerakan',
      type: QuestionType.syntaxCompletion,
      prompt:
          'Lengkapi media query CSS untuk menghormati pengaturan kurangi gerakan pengguna.',
      codeBefore: '@media (',
      codeAfter: ': reduce) {\n  .path-line { transition: none; }\n}',
      expectedSnippet: 'prefers-reduced-motion',
      hint: 'Gunakan fitur media prefers-reduced-motion.',
      expectedKeywords: ['prefers-reduced-motion'],
    ),
    AssessmentQuestion(
      id: 'uiux_5',
      topic: 'Usability Testing',
      type: QuestionType.essay,
      prompt:
          'Saat menguji prototipe ke pengguna baru, mengapa kita memberi skenario tugas alih-alih menyuruh mereka mengklik tombol tertentu?',
      hint: 'Jelaskan cara mengamati apakah alur dan label antarmuka benar-benar mudah dipahami.',
      expectedKeywords: ['alami', 'paham', 'hambatan', 'label', 'alur', 'bias'],
    ),
  ];
}
