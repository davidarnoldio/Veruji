import 'package:langkah_karier/features/learn/domain/module_material.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Konten materi fondasi lengkap per bidang (Frontend, Backend, Mobile, UI/UX).
/// Setiap sub-bab, contoh sintaks, dan catatan kesalahan umum disusun agar
/// selaras langsung dengan soal esai & lengkapi sintaks yang akan diujikan.
abstract final class ModuleMaterialData {
  static ModuleMaterial materialFor({
    required CareerTrack track,
    required int level,
    required String fallbackTitle,
    required String fallbackSummary,
  }) {
    final trackMap = switch (track) {
      CareerTrack.frontend => _frontendMaterials,
      CareerTrack.backend => _backendMaterials,
      CareerTrack.mobile => _mobileMaterials,
      CareerTrack.uiux => _uiuxMaterials,
    };

    final exact = trackMap[level];
    if (exact != null) return exact;

    // Untuk level lanjutan (5-10) yang belum punya materi khusus, bangun fondasi
    // terstruktur sesuai judul & topik level agar tetap dalam dan selaras dengan AI.
    return ModuleMaterial(
      level: level,
      title: fallbackTitle,
      estimatedReadMinutes: 6,
      whyItMatters:
          'Pada tahap Level $level (${track.fullName}), perusahaan menilai kemampuanmu menerapkan $fallbackSummary secara mandiri pada skenario nyata, bukan sekadar hafalan.',
      sections: [
        MaterialSection(
          heading: '1. Konsep Inti & Arsitektur',
          explanation:
              'Fokus utama bab ini adalah $fallbackSummary. Sebelum menulis kode atau merancang solusi, pastikan kamu bisa menjelaskan masalah yang diselesaikan, batasan utamanya, dan dampak ke pengguna akhir.',
          commonMistake:
              'Langsung menulis solusi tanpa memvalidasi kondisi gagal (edge case) atau kebutuhan pengguna.',
        ),
        MaterialSection(
          heading: '2. Pola Implementasi yang Aman & Terstruktur',
          explanation:
              'Pisahkan tanggung jawab tiap bagian agar mudah diuji dan dirawat. Gunakan penamaan yang jelas, validasi masukan sejak awal, dan tangani kondisi error secara eksplisit.',
          commonMistake:
              'Mencampur logika tampilan, validasi, dan akses data di satu tempat sehingga sulit di-debug.',
        ),
        MaterialSection(
          heading: '3. Cara Menjawab Soal Esai & Sintaks di Level Ini',
          explanation:
              'Saat mengerjakan soal esai, susun jawaban dalam pola: (1) apa penyebab atau prinsipnya, (2) bagaimana dampaknya, dan (3) satu contoh penerapan nyata. Pada soal sintaks, perhatikan ketepatan kata kunci dan struktur blok.',
        ),
      ],
      readinessChecklist: [
        'Mampu menjelaskan tujuan utama dari $fallbackTitle dengan bahasa sendiri.',
        'Memahami minimal satu kesalahan umum dan cara mencegahnya.',
        'Siap menulis potongan sintaks atau solusi terstruktur tanpa pilihan ganda.',
      ],
      alignedTopics: [fallbackTitle, fallbackSummary],
    );
  }

  static const Map<int, ModuleMaterial> _frontendMaterials = {
    1: ModuleMaterial(
      level: 1,
      title: 'Fondasi HTML & Semantik',
      estimatedReadMinutes: 5,
      whyItMatters:
          'HTML semantik adalah syarat dasar di hampir semua tes teknikal Frontend Junior. Struktur tag yang tepat menentukan aksesibilitas pembaca layar (screen reader), SEO, dan kemudahan perawatan kode.',
      sections: [
        MaterialSection(
          heading: '1. Tag Semantik vs <div> Generik',
          explanation:
              'Tag semantik seperti <header>, <nav>, <main>, <article>, dan <footer> memberi makna jelas tentang peran elemen di halaman. Khusus untuk membungkus kumpulan tautan navigasi utama, gunakan <nav> bukan <div>.',
          codeExample: '<header>\n  <nav>\n    <a href="/beranda">Beranda</a>\n    <a href="/level">Peta Level</a>\n  </nav>\n</header>',
          commonMistake:
              'Membungkus semua bagian halaman dengan <div> sehingga pembaca layar tidak tahu mana menu navigasi utama.',
        ),
        MaterialSection(
          heading: '2. Aksesibilitas Formulir dengan <label>',
          explanation:
              'Menghubungkan <label for="email"> ke <input id="email"> memberikan dua manfaat penting: (1) pembaca layar membacakan keterangan kolom saat pengguna memfokuskan input, dan (2) klik pada teks label otomatis mengarahkan fokus ke kolom input (area klik lebih luas di ponsel).',
          codeExample: '<label for="user-email">Alamat email</label>\n<input id="user-email" type="email" required />',
          commonMistake:
              'Hanya memakai placeholder tanpa <label>, sehingga pengguna kehilangan konteks saat mulai mengetik.',
        ),
        MaterialSection(
          heading: '3. Dasar Penataan Horizontal dengan Flexbox',
          explanation:
              'Saat membuat bilah navigasi atau toolbar, gunakan display: flex. Untuk meratakan elemen anak ke ujung kiri dan ujung kanan dengan jarak merata di tengah, gunakan properti justify-content: space-between; bersama align-items: center;.',
          codeExample: '.toolbar {\n  display: flex;\n  justify-content: space-between;\n  align-items: center;\n}',
          commonMistake:
              'Tertukar antara justify-content (sumbu utama horizontal) dan align-items (sumbu silang vertikal).',
        ),
      ],
      readinessChecklist: [
        'Tahu tag pembuka & penutup semantik untuk menu navigasi (<nav>).',
        'Bisa menjelaskan manfaat atribut for dan id pada <label> untuk aksesibilitas.',
        'Hafal properti CSS Flexbox untuk memberi jarak merata antar ujung (justify-content: space-between;).',
      ],
      alignedTopics: ['HTML Semantik', 'Aksesibilitas Formulir', 'CSS Flexbox'],
    ),
    2: ModuleMaterial(
      level: 2,
      title: 'Tata Letak CSS, Flexbox & Fetch API',
      estimatedReadMinutes: 6,
      whyItMatters:
          'Di pekerjaan nyata, tampilan responsif selalu berjalan beriringan dengan pengambilan data dari server. Memahami Flexbox, pengolahan array, dan perilaku error fetch() wajib dikuasai sejak awal.',
      sections: [
        MaterialSection(
          heading: '1. Meratakan Komponen Toolbar dengan Flexbox',
          explanation:
              'Properti justify-content mengatur distribusi ruang pada sumbu utama (horizontal pada flex-direction: row). Nilai space-between menempatkan item pertama di tepi kiri, item terakhir di tepi kanan, dan membagi sisa ruang secara merata.',
          codeExample: '.toolbar {\n  display: flex;\n  justify-content: space-between;\n  align-items: center;\n}',
        ),
        MaterialSection(
          heading: '2. Penanganan Galat pada fetch()',
          explanation:
              'Berbeda dari library seperti Axios, fetch() hanya masuk ke blok catch bila terjadi kegagalan jaringan (offline/DNS gagal). Respons HTTP 404 (Not Found) atau 500 (Server Error) tetap dianggap resolve oleh Promise, sehingga kamu WAJIB memeriksa response.ok secara manual.',
          codeExample: 'const res = await fetch("/api/levels");\nif (!res.ok) {\n  throw new Error(`HTTP error: \${res.status}`);\n}\nconst data = await res.json();',
          commonMistake:
              'Mengira try/catch sudah otomatis menangkap status 404 atau 500 dari server.',
        ),
        MaterialSection(
          heading: '3. Menyaring Data dengan Array.filter()',
          explanation:
              'Method .filter() membuat array baru berisi seluruh elemen yang memenuhi kondisi (mengembalikan true) tanpa mengubah array aslinya. Sangat berguna untuk menyaring daftar nilai lulus atau hasil pencarian.',
          codeExample: 'const lulus = scores.filter(nilai => nilai >= 85);',
        ),
      ],
      readinessChecklist: [
        'Paham mengapa response.ok tetap harus dicek walaupun sudah ada try/catch.',
        'Bisa melengkapi sintaks Array.filter() untuk menyaring data.',
        'Menguasai properti Flexbox untuk tata letak responsif.',
      ],
      alignedTopics: ['CSS Flexbox', 'Fetch API & Error Handling', 'JavaScript Array'],
    ),
  };

  static const Map<int, ModuleMaterial> _backendMaterials = {
    1: ModuleMaterial(
      level: 1,
      title: 'Dasar HTTP, Keamanan API Key & SQL Aman',
      estimatedReadMinutes: 6,
      whyItMatters:
          'Backend bertanggung jawab atas kebenaran data, keamanan kredensial, dan ketahanan API. Kesalahan dasar seperti menaruh API key di klien atau menyambung string SQL langsung bisa menyebabkan kebocoran fatal.',
      sections: [
        MaterialSection(
          heading: '1. Kode Status HTTP yang Tepat',
          explanation:
              'Gunakan kode status HTTP sesuai maknanya: 200 OK untuk pembacaan/update sukses, 201 Created saat resource baru berhasil dibuat lewat POST, 400 Bad Request untuk input tidak valid, 401/403 untuk masalah autentikasi/otorisasi, dan 404 jika data tidak ditemukan.',
          codeExample: 'res.status(201).json({ id: newRecord.id, status: "created" });',
          commonMistake:
              'Mengembalikan status 200 untuk semua respons termasuk saat data baru dibuat atau saat terjadi error validasi.',
        ),
        MaterialSection(
          heading: '2. Mengapa API Key AI Harus di Backend',
          explanation:
              'Aplikasi mobile (APK/IPA) dapat didekompilasi sehingga kunci API di dalam kode klien mudah dicuri. Menempatkan pemanggilan Gemini API di backend memungkinkan penyimpanan rahasia di environment server, penerapan rate limit, kontrol biaya, dan validasi skor secara objektif di server.',
          commonMistake:
              'Menaruh GEMINI_API_KEY langsung di kode Flutter atau file .env yang ikut di-commit ke repositori publik.',
        ),
        MaterialSection(
          heading: '3. Mencegah SQL Injection dengan Parameterized Query',
          explanation:
              'Jangan pernah menggabungkan input pengguna langsung ke string SQL. Gunakan placeholder parameter seperti \$1 (PostgreSQL) atau ? (MySQL/SQLite) dan kirim nilainya di array terpisah agar database memperlakukannya murni sebagai data, bukan perintah SQL.',
          codeExample: 'const result = await db.query(\n  "SELECT id, email FROM users WHERE email = \$1",\n  [userEmail],\n);',
        ),
      ],
      readinessChecklist: [
        'Tahu kode status HTTP 201 untuk resource baru hasil POST.',
        'Bisa menjelaskan alasan keamanan & kontrol biaya menempatkan API key di backend.',
        'Mampu melengkapi parameterized query (\$1 atau ?) untuk mencegah SQL Injection.',
      ],
      alignedTopics: ['Kode Status HTTP', 'Keamanan Kunci API AI', 'Query SQL Parameterized'],
    ),
    2: ModuleMaterial(
      level: 2,
      title: 'Privasi Data & Efisiensi Cache Bank Soal',
      estimatedReadMinutes: 5,
      whyItMatters:
          'Aplikasi berbasis AI yang menyimpan CV dan data pengawasan harus menjaga privasi data sensitif sekaligus mengendalikan biaya pemakaian token AI.',
      sections: [
        MaterialSection(
          heading: '1. Prinsip Privasi & Retensi Data Sensitif',
          explanation:
              'Data sensitif (CV, wajah, rekaman) harus dilindungi dengan enkripsi, pembatasan akses berbasis izin, penyimpanan seperlunya (tidak menyimpan rekaman tes lebih lama dari yang dibutuhkan), serta menyediakan fitur hapus akun permanen.',
        ),
        MaterialSection(
          heading: '2. Caching Bank Soal di Server',
          explanation:
              'Sebelum memanggil Gemini API, periksa terlebih dahulu apakah soal untuk kombinasi bidang/topik/kesulitan sudah tersedia di cache. Jika cached != null, kembalikan langsung dari cache agar respons cepat dan biaya AI tidak membengkak.',
          codeExample: 'const cached = await questionCache.get(cacheKey);\nif (cached != null) return cached;\nconst generated = await callGeminiBackend(prompt);',
        ),
      ],
      readinessChecklist: [
        'Memahami 4 langkah perlindungan data sensitif (enkripsi, batas akses, retensi minimal, hapus akun).',
        'Bisa melengkapi logika pengecekan cache sebelum memanggil API AI.',
      ],
      alignedTopics: ['Privasi & Retensi Data', 'Cache Bank Soal'],
    ),
  };

  static const Map<int, ModuleMaterial> _mobileMaterials = {
    1: ModuleMaterial(
      level: 1,
      title: 'Dasar Dart, Widget & Tata Letak Flutter',
      estimatedReadMinutes: 6,
      whyItMatters:
          'Tiga fondasi ini paling sering diujikan untuk posisi Flutter Developer Junior: memilih jenis widget, mencegah overflow tata letak, dan memanfaatkan null-safety Dart dengan benar.',
      sections: [
        MaterialSection(
          heading: '1. Kapan Memilih StatefulWidget vs StatelessWidget',
          explanation:
              'Gunakan StatelessWidget untuk tampilan yang hanya bergantung pada parameter konstruktor. Pilih StatefulWidget ketika widget perlu menyimpan state internal yang berubah seiring interaksi pengguna atau waktu (misalnya timer soal, tab aktif, atau teks input) dan memicu rebuild lewat setState.',
        ),
        MaterialSection(
          heading: '2. Mencegah RenderFlex Overflow di Dalam Row',
          explanation:
              'Teks panjang di dalam Row tidak otomatis membungkus ke baris baru karena Row memberi ruang tak terbatas secara horizontal. Bungkus widget Text dengan Expanded atau Flexible agar teks mengambil sisa lebar yang tersedia.',
          codeExample: 'Row(\n  children: [\n    const Icon(Icons.info_outline),\n    const SizedBox(width: 8),\n    Expanded(\n      child: Text(description),\n    ),\n  ],\n)',
          commonMistake:
              'Membiarkan Text panjang langsung di dalam Row sehingga muncul garis kuning-hitam overflow di layar kecil.',
        ),
        MaterialSection(
          heading: '3. Operator Null Safety Dart (??)',
          explanation:
              'Operator if-null (??) mengembalikan nilai sebelah kiri jika tidak null, atau nilai cadangan di sebelah kanan jika null. Ini menjaga kode tetap ringkas dan aman dari NullPointerException.',
          codeExample: "final label = score?.toString() ?? 'Belum dinilai';",
        ),
      ],
      readinessChecklist: [
        'Bisa membedakan kapan harus memakai StatefulWidget beserta contoh nyatanya.',
        'Tahu cara mencegah overflow di Row menggunakan Expanded/Flexible.',
        'Hafal penggunaan operator if-null (??) di Dart.',
      ],
      alignedTopics: ['Stateless vs Stateful', 'Flutter Layout', 'Null Safety Dart'],
    ),
    2: ModuleMaterial(
      level: 2,
      title: 'Pengawasan On-Device & Async Lifecycle Flutter',
      estimatedReadMinutes: 5,
      whyItMatters:
          'Aplikasi mobile modern sering memproses tugas asynchronous dan AI on-device. Kesalahan lifecycle setelah await adalah penyebab crash paling umum di Flutter.',
      sections: [
        MaterialSection(
          heading: '1. Mengapa Deteksi Wajah Berjalan On-Device',
          explanation:
              'Memproses arah wajah langsung di perangkat (ML Kit / MediaPipe) menghasilkan respons cepat tanpa latensi jaringan, menghemat kuota/biaya bandwidth, dan menjaga privasi karena video pengguna tidak perlu terus-menerus dikirim ke server.',
        ),
        MaterialSection(
          heading: '2. Pengecekan mounted Setelah await',
          explanation:
              'Saat proses async (seperti submitAnswer()) sedang berjalan, pengguna bisa saja sudah menutup halaman tersebut. Selalu periksa if (!mounted) return; sebelum memakai BuildContext atau Navigator agar aplikasi tidak crash.',
          codeExample: 'await submitAnswer();\nif (!mounted) return;\nNavigator.of(context).pop();',
        ),
      ],
      readinessChecklist: [
        'Bisa menjelaskan keunggulan kecepatan, kuota, dan privasi pemrosesan on-device.',
        'Tahu cara menjaga keamanan BuildContext setelah await dengan properti mounted.',
      ],
      alignedTopics: ['Pengawasan di Perangkat', 'Async Lifecycle'],
    ),
  };

  static const Map<int, ModuleMaterial> _uiuxMaterials = {
    1: ModuleMaterial(
      level: 1,
      title: 'Hierarki Visual, Design Token & UX Writing',
      estimatedReadMinutes: 5,
      whyItMatters:
          'Desainer UI/UX yang kuat tidak mengandalkan banyak warna mencolok. Kejelasan produk datang dari hierarki visual yang disiplin, token desain konsisten, dan tulisan antarmuka yang membantu.',
      sections: [
        MaterialSection(
          heading: '1. Membangun Hierarki Visual yang Tenang',
          explanation:
              'Pengguna mengenali aksi utama lewat kontras ukuran, bobot tipografi, ruang kosong (whitespace), dan penempatan tombol utama yang jelas — bukan dengan memberi warna terang ke semua elemen sekaligus.',
        ),
        MaterialSection(
          heading: '2. Konsistensi Design Token dalam JSON',
          explanation:
              'Menyimpan warna, tipografi, dan spasi sebagai design token JSON memudahkan kolaborasi dengan developer. Setiap nilai warna (misalnya latar terang #F6F8FC atau #F5F5EF) didefinisikan satu kali dan dipakai merata.',
          codeExample: '{\n  "color": {\n    "background": "#F6F8FC",\n    "primary": "#3D6BFF"\n  }\n}',
        ),
        MaterialSection(
          heading: '3. UX Writing Pesan Galat yang Membantu',
          explanation:
              'Hindari pesan teknis seperti "Error 400: Invalid input". Tulis pesan galat dalam bahasa pengguna dengan kalimat aktif: jelaskan apa yang keliru dan langkah perbaikan spesifik (contoh: "Format email belum sesuai. Periksa kembali lalu coba lagi.").',
        ),
      ],
      readinessChecklist: [
        'Bisa menjelaskan cara membangun fokus visual memakai kontras, ukuran, dan whitespace.',
        'Paham struktur design token JSON untuk warna antarmuka.',
        'Mampu menulis ulang pesan galat teknis menjadi kalimat aktif berbahasa Indonesia.',
      ],
      alignedTopics: ['Hierarki Visual', 'Design Token JSON', 'UX Writing Pesan Galat'],
    ),
    2: ModuleMaterial(
      level: 2,
      title: 'Aksesibilitas Gerakan & Usability Testing',
      estimatedReadMinutes: 5,
      whyItMatters:
          'Desain yang inklusif menghormati preferensi kenyamanan pengguna dan selalu divalidasi lewat pengamatan nyata, bukan asumsi desainer.',
      sections: [
        MaterialSection(
          heading: '1. Menghormati Preferensi Kurangi Gerakan',
          explanation:
              'Sebagian pengguna merasa pusing dengan animasi bergerak. Di web, gunakan media query @media (prefers-reduced-motion: reduce) untuk mematikan atau menyederhanakan transisi; di Flutter, periksa MediaQuery.disableAnimations.',
          codeExample: '@media (prefers-reduced-motion: reduce) {\n  .path-line { transition: none; }\n}',
        ),
        MaterialSection(
          heading: '2. Skenario Tugas dalam Usability Testing',
          explanation:
              'Beri pengguna skenario tugas alami (misalnya "Coba pilih bidang belajarmu") alih-alih menyuruh mereka mengklik tombol tertentu. Cara ini menghindari bias dan memperlihatkan apakah label serta alur benar-benar mudah dipahami.',
        ),
      ],
      readinessChecklist: [
        'Hafal media query CSS prefers-reduced-motion untuk aksesibilitas.',
        'Bisa menjelaskan mengapa usability testing memakai skenario tugas, bukan instruksi klik langsung.',
      ],
      alignedTopics: ['Aksesibilitas Gerakan', 'Usability Testing'],
    ),
  };
}
