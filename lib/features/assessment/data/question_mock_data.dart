import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Bank soal contoh (hanya esai dan lengkapi sintaks, tanpa pilihan ganda).
/// Level 1 selalu memuat 3 soal (Mudah, Sedang, Sulit) untuk membaca kemampuan awal.
/// Level berikutnya menyesuaikan tingkat kesulitan adaptif dari jawaban & waktu.
abstract final class QuestionMockData {
  static List<AssessmentQuestion> questionsFor({
    required CareerTrack track,
    required int level,
    required QuestionDifficulty adaptiveDifficulty,
  }) {
    final targetCount = level <= 3 ? 3 : (level <= 9 ? 4 : 5);
    final pool = switch (track) {
      CareerTrack.frontend => _frontendPool,
      CareerTrack.backend => _backendPool,
      CareerTrack.mobile => _mobilePool,
      CareerTrack.uiux => _uiuxPool,
    };

    final startIndex = ((level - 1) * 2) % pool.length;
    return List<AssessmentQuestion>.generate(targetCount, (index) {
      final source = pool[(startIndex + index) % pool.length];
      final QuestionDifficulty difficulty;
      if (level == 1) {
        // Standarisasi PDF: Level 1 berisi 3 soal (mudah, sedang, sulit).
        difficulty = switch (index) {
          0 => QuestionDifficulty.easy,
          1 => QuestionDifficulty.medium,
          _ => QuestionDifficulty.hard,
        };
      } else {
        difficulty = _adaptiveDifficultyForIndex(
          adaptiveDifficulty: adaptiveDifficulty,
          index: index,
          total: targetCount,
        );
      }

      return AssessmentQuestion(
        id: '${track.name}_lv${level}_q${index + 1}',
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
