import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class LevelBlueprint {
  const LevelBlueprint({
    required this.level,
    required this.title,
    required this.topicSummary,
  });

  final int level;
  final String title;
  final String topicSummary;
}

/// Data contoh 10 level untuk setiap bidang karier (Frontend, Backend, Mobile, UI/UX).
abstract final class LevelMockData {
  static List<LevelBlueprint> blueprintsFor(CareerTrack track) {
    return switch (track) {
      CareerTrack.frontend => const [
          LevelBlueprint(
            level: 1,
            title: 'Fondasi HTML & Semantik',
            topicSummary: 'Struktur dokumen, aksesibilitas dasar, dan tag semantik',
          ),
          LevelBlueprint(
            level: 2,
            title: 'Tata Letak CSS & Responsif',
            topicSummary: 'Flexbox, Grid, dan breakpoint layar mobile-desktop',
          ),
          LevelBlueprint(
            level: 3,
            title: 'Logika JavaScript Dasar',
            topicSummary: 'Variabel, fungsi, array, dan manipulasi objek',
          ),
          LevelBlueprint(
            level: 4,
            title: 'Interaksi DOM & Event',
            topicSummary: 'Penanganan event, validasi formulir, dan state lokal',
          ),
          LevelBlueprint(
            level: 5,
            title: 'Asynchronous & Fetch API',
            topicSummary: 'Promise, async/await, dan penanganan galat jaringan',
          ),
          LevelBlueprint(
            level: 6,
            title: 'Komponen & State Aplikasi',
            topicSummary: 'Pemecahan komponen, aliran data, dan siklus render',
          ),
          LevelBlueprint(
            level: 7,
            title: 'Routing & Proteksi Halaman',
            topicSummary: 'Navigasi halaman, guard rute, dan sesi klien',
          ),
          LevelBlueprint(
            level: 8,
            title: 'Integrasi REST API & Cache',
            topicSummary: 'CRUD aman, paginasi, dan manajemen cache klien',
          ),
          LevelBlueprint(
            level: 9,
            title: 'Performa & Keamanan Frontend',
            topicSummary: 'Optimasi muat halaman, XSS, dan sanitasi masukan',
          ),
          LevelBlueprint(
            level: 10,
            title: 'Studi Kasus Frontend Siap Kerja',
            topicSummary: 'Arsitektur fitur lengkap, pengujian, dan rilis produksi',
          ),
        ],
      CareerTrack.backend => const [
          LevelBlueprint(
            level: 1,
            title: 'Dasar HTTP & REST API',
            topicSummary: 'Metode HTTP, kode status, dan struktur respons JSON',
          ),
          LevelBlueprint(
            level: 2,
            title: 'Routing & Validasi Masukan',
            topicSummary: 'Endpoint terstruktur, validasi skema, dan pesan galat aman',
          ),
          LevelBlueprint(
            level: 3,
            title: 'Pemodelan Basis Data',
            topicSummary: 'Relasi tabel, indeks dasar, dan query efisien',
          ),
          LevelBlueprint(
            level: 4,
            title: 'Autentikasi & Otorisasi',
            topicSummary: 'Hash kata sandi, token sesi, dan kontrol akses peran',
          ),
          LevelBlueprint(
            level: 5,
            title: 'Penanganan Galat & Logging',
            topicSummary: 'Middleware galat terpusat dan pencatatan aktivitas aman',
          ),
          LevelBlueprint(
            level: 6,
            title: 'Integrasi Layanan AI di Server',
            topicSummary: 'Pemanggilan Gemini API lewat server dan pengelolaan secret',
          ),
          LevelBlueprint(
            level: 7,
            title: 'Caching & Pembatasan Permintaan',
            topicSummary: 'Rate limiting, cache bank soal, dan efisiensi biaya API',
          ),
          LevelBlueprint(
            level: 8,
            title: 'Keamanan & Privasi Data',
            topicSummary: 'Enkripsi data sensitif, retensi rekaman, dan hapus akun',
          ),
          LevelBlueprint(
            level: 9,
            title: 'Pengujian API & Skalabilitas',
            topicSummary: 'Integration test, transaksi data, dan Cloud Run/Functions',
          ),
          LevelBlueprint(
            level: 10,
            title: 'Studi Kasus Backend Produksi',
            topicSummary: 'Arsitektur backend siap deploy dengan pemantauan stabilitas',
          ),
        ],
      CareerTrack.mobile => const [
          LevelBlueprint(
            level: 1,
            title: 'Dasar Dart & Struktur Widget',
            topicSummary: 'Tipe data null-safety, Stateless, dan StatefulWidget',
          ),
          LevelBlueprint(
            level: 2,
            title: 'Tata Letak & Responsivitas',
            topicSummary: 'Row, Column, ListView, dan batas ukuran layar',
          ),
          LevelBlueprint(
            level: 3,
            title: 'Navigasi & Interaksi Input',
            topicSummary: 'Perpindahan layar, formulir, dan validasi masukan',
          ),
          LevelBlueprint(
            level: 4,
            title: 'Manajemen State Fitur',
            topicSummary: 'ChangeNotifier, pemisahan UI dan logika bisnis',
          ),
          LevelBlueprint(
            level: 5,
            title: 'Asynchronous & Integrasi HTTP',
            topicSummary: 'Future, parsing JSON, dan penanganan timeout',
          ),
          LevelBlueprint(
            level: 6,
            title: 'Penyimpanan Lokal & Offline',
            topicSummary: 'Cache data, preferensi lokal, dan sinkronisasi ringan',
          ),
          LevelBlueprint(
            level: 7,
            title: 'Arsitektur Per Fitur',
            topicSummary: 'Repository, model domain, dan injeksi dependensi',
          ),
          LevelBlueprint(
            level: 8,
            title: 'Animasi Terukur & Aksesibilitas',
            topicSummary: 'Transisi responsif, semantik layar, dan reduce motion',
          ),
          LevelBlueprint(
            level: 9,
            title: 'Pengujian & Optimasi Performa',
            topicSummary: 'Unit test, widget test, dan pencegahan rebuild berlebih',
          ),
          LevelBlueprint(
            level: 10,
            title: 'Studi Kasus Rilis Aplikasi',
            topicSummary: 'Keamanan kunci API lewat backend dan kesiapan rilis',
          ),
        ],
      CareerTrack.uiux => const [
          LevelBlueprint(
            level: 1,
            title: 'Riset Pengguna & Masalah',
            topicSummary: 'Wawancara singkat, perumusan masalah, dan tujuan pengguna',
          ),
          LevelBlueprint(
            level: 2,
            title: 'Arsitektur Informasi & Alur',
            topicSummary: 'Peta layar, hierarki menu, dan alur tugas utama',
          ),
          LevelBlueprint(
            level: 3,
            title: 'Wireframe & Hierarki Visual',
            topicSummary: 'Sketsa struktur, prioritas konten, dan keterbacaan',
          ),
          LevelBlueprint(
            level: 4,
            title: 'Tipografi, Warna & Kontras',
            topicSummary: 'Skala huruf, aksesibilitas kontras, dan konsistensi',
          ),
          LevelBlueprint(
            level: 5,
            title: 'Sistem Komponen & Token',
            topicSummary: 'Status tombol, form, jarak, dan spesifikasi desain',
          ),
          LevelBlueprint(
            level: 6,
            title: 'UX Writing & Umpan Balik',
            topicSummary: 'Bahasa aksi jelas, pesan galat, dan kondisi kosong',
          ),
          LevelBlueprint(
            level: 7,
            title: 'Prototipe Interaktif',
            topicSummary: 'Transisi antar layar, skenario uji, dan micro-interaction',
          ),
          LevelBlueprint(
            level: 8,
            title: 'Uji Kegunaan (Usability Testing)',
            topicSummary: 'Skenario tugas, observasi hambatan, dan iterasi desain',
          ),
          LevelBlueprint(
            level: 9,
            title: 'Handoff ke Developer',
            topicSummary: 'Spesifikasi responsif, edge case, dan kolaborasi kode',
          ),
          LevelBlueprint(
            level: 10,
            title: 'Studi Kasus Portofolio',
            topicSummary: 'Presentasi keputusan desain berbasis data dan dampak',
          ),
        ],
    };
  }
}
