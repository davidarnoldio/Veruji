import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class SampleCvProfile {
  const SampleCvProfile({
    required this.fileName,
    required this.fileFormat,
    required this.description,
    required this.recommendation,
  });

  final String fileName;
  final String fileFormat;
  final String description;
  final CareerRecommendation recommendation;
}

class InterestQuizQuestion {
  const InterestQuizQuestion({
    required this.prompt,
    required this.options,
  });

  final String prompt;
  final List<InterestQuizOption> options;
}

class InterestQuizOption {
  const InterestQuizOption({
    required this.label,
    required this.track,
  });

  final String label;
  final CareerTrack track;
}

abstract final class CvAnalysisMockData {
  static const List<SampleCvProfile> sampleCvs = [
    SampleCvProfile(
      fileName: 'CV_Mahasiswa_Frontend.pdf',
      fileFormat: 'PDF',
      description: 'Proyek tugas kuliah HTML/CSS, JavaScript dasar, dan organisasi kampus.',
      recommendation: CareerRecommendation(
        sourceLabel: 'Analisis CV · CV_Mahasiswa_Frontend.pdf',
        primaryTrack: CareerTrack.frontend,
        alternativeTrack: CareerTrack.uiux,
        summary:
            'Pengalaman proyek antarmuka web dan tata letak responsif paling cocok diarahkan ke Frontend Development, dengan Desain UI/UX sebagai alternatif kuat.',
        detectedSkills: ['HTML & CSS', 'JavaScript dasar', 'Kerja tim proyek'],
      ),
    ),
    SampleCvProfile(
      fileName: 'CV_FreshGrad_Backend.jpg',
      fileFormat: 'JPG',
      description: 'Pernah membuat REST API tugas akhir, query SQL, dan autentikasi pengguna.',
      recommendation: CareerRecommendation(
        sourceLabel: 'Analisis CV · CV_FreshGrad_Backend.jpg',
        primaryTrack: CareerTrack.backend,
        alternativeTrack: CareerTrack.frontend,
        summary:
            'Dasar pengolahan data, API, dan logika server sudah terbentuk. Backend Development menjadi bidang utama, sedangkan Frontend menjadi jalur alternatif.',
        detectedSkills: ['REST API', 'SQL dasar', 'Logika server'],
      ),
    ),
    SampleCvProfile(
      fileName: 'CV_Pemula_Desain.pdf',
      fileFormat: 'PDF',
      description: 'Aktif mendesain poster, wireframe Figma, dan riset pengguna sederhana.',
      recommendation: CareerRecommendation(
        sourceLabel: 'Analisis CV · CV_Pemula_Desain.pdf',
        primaryTrack: CareerTrack.uiux,
        alternativeTrack: CareerTrack.frontend,
        summary:
            'Kepekaan visual dan pengalaman membuat wireframe sangat mendukung jalur Desain UI/UX, dengan Frontend sebagai alternatif.',
        detectedSkills: ['Figma', 'Wireframing', 'Komunikasi visual'],
      ),
    ),
  ];

  static const List<InterestQuizQuestion> interestQuestions = [
    InterestQuizQuestion(
      prompt: 'Saat melihat aplikasi atau situs baru, bagian mana yang paling menarik perhatianmu?',
      options: [
        InterestQuizOption(
          label: 'Cara halaman web tersusun rapi, responsif, dan interaktif di browser.',
          track: CareerTrack.frontend,
        ),
        InterestQuizOption(
          label: 'Bagaimana data diproses aman di server, API bekerja, dan tersimpan di basis data.',
          track: CareerTrack.backend,
        ),
        InterestQuizOption(
          label: 'Kenyamanan interaksi langsung di ponsel dan performa aplikasi Android/iOS.',
          track: CareerTrack.mobile,
        ),
        InterestQuizOption(
          label: 'Alur pengguna, kejelasan tulisan, warna, dan kemudahan navigasi.',
          track: CareerTrack.uiux,
        ),
      ],
    ),
    InterestQuizQuestion(
      prompt: 'Kalau diminta menyelesaikan tugas proyek tim dalam seminggu, peran mana yang kamu pilih?',
      options: [
        InterestQuizOption(
          label: 'Membangun antarmuka web dan menghubungkannya ke endpoint API.',
          track: CareerTrack.frontend,
        ),
        InterestQuizOption(
          label: 'Merancang endpoint API, struktur basis data, dan aturan validasi di server.',
          track: CareerTrack.backend,
        ),
        InterestQuizOption(
          label: 'Menyusun layar aplikasi mobile Flutter dan menguji performanya.',
          track: CareerTrack.mobile,
        ),
        InterestQuizOption(
          label: 'Mewawancarai pengguna, membuat wireframe, dan merapikan alur layar.',
          track: CareerTrack.uiux,
        ),
      ],
    ),
    InterestQuizQuestion(
      prompt: 'Tantangan mana yang paling membuatmu bersemangat untuk dipelajari?',
      options: [
        InterestQuizOption(
          label: 'Membuat antarmuka web cepat, aksesibel, dan rapi di berbagai ukuran layar.',
          track: CareerTrack.frontend,
        ),
        InterestQuizOption(
          label: 'Menjaga layanan backend tetap aman, cepat, dan terstruktur saat diakses banyak pengguna.',
          track: CareerTrack.backend,
        ),
        InterestQuizOption(
          label: 'Merancang arsitektur aplikasi mobile yang stabil dan hemat memori.',
          track: CareerTrack.mobile,
        ),
        InterestQuizOption(
          label: 'Menemukan alasan pengguna bingung lalu menyederhanakan desainnya.',
          track: CareerTrack.uiux,
        ),
      ],
    ),
  ];

  static CareerRecommendation buildQuizRecommendation(
    List<CareerTrack> answers,
  ) {
    final counts = <CareerTrack, int>{
      CareerTrack.frontend: 0,
      CareerTrack.backend: 0,
      CareerTrack.mobile: 0,
      CareerTrack.uiux: 0,
    };
    for (final track in answers) {
      counts[track] = (counts[track] ?? 0) + 1;
    }

    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final primary = sorted[0].key;
    final alternative = sorted[1].key;

    return CareerRecommendation(
      sourceLabel: 'Tes Minat & Bakat',
      primaryTrack: primary,
      alternativeTrack: alternative,
      summary:
          'Berdasarkan kecenderungan jawabanmu, ${primary.fullName} paling selaras dengan cara berpikirmu. ${alternative.fullName} disiapkan sebagai opsi alternatif.',
      detectedSkills: const ['Pemecahan masalah', 'Minat terarah', 'Siap mulai dari Level 1'],
    );
  }
}
