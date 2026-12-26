import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class JobVacancyRecommendation {
  const JobVacancyRecommendation({
    required this.id,
    required this.companyName,
    required this.position,
    required this.location,
    required this.track,
    required this.requirementsSummary,
    required this.matchPercent,
  });

  final String id;
  final String companyName;
  final String position;
  final String location;
  final CareerTrack track;
  final String requirementsSummary;
  final int matchPercent;
}

abstract final class JobTrackerMockData {
  static List<JobVacancyRecommendation> recommendationsFor(CareerTrack track) {
    return switch (track) {
      CareerTrack.frontend => const [
          JobVacancyRecommendation(
            id: 'rec_fe_1',
            companyName: 'Sinar Data Teknologi',
            position: 'Junior Frontend Engineer',
            location: 'Jakarta · Hybrid',
            track: CareerTrack.frontend,
            requirementsSummary:
                'HTML semantik, CSS Flexbox/Grid, JavaScript ES6, dan integrasi REST API.',
            matchPercent: 92,
          ),
          JobVacancyRecommendation(
            id: 'rec_fe_2',
            companyName: 'Ruang Karya Digital',
            position: 'Frontend Developer Intern',
            location: 'Bandung · Remote',
            track: CareerTrack.frontend,
            requirementsSummary:
                'Dasar komponen web, formulir aksesibel, dan pengelolaan state dasar.',
            matchPercent: 87,
          ),
        ],
      CareerTrack.backend => const [
          JobVacancyRecommendation(
            id: 'rec_be_1',
            companyName: 'Arus Cloud Nusantara',
            position: 'Junior Backend Engineer',
            location: 'Jakarta · Remote',
            track: CareerTrack.backend,
            requirementsSummary:
                'REST API, validasi input, SQL parameterized, dan keamanan autentikasi.',
            matchPercent: 91,
          ),
          JobVacancyRecommendation(
            id: 'rec_be_2',
            companyName: 'Jaringan Solusi Mandiri',
            position: 'Backend Developer Intern',
            location: 'Bandung · Hybrid',
            track: CareerTrack.backend,
            requirementsSummary:
                'Pemodelan basis data, penanganan galat terpusat, dan integrasi layanan eksternal.',
            matchPercent: 86,
          ),
        ],
      CareerTrack.mobile => const [
          JobVacancyRecommendation(
            id: 'rec_mob_1',
            companyName: 'Lintas Solusi Mobile',
            position: 'Junior Flutter Developer',
            location: 'Jakarta · Remote',
            track: CareerTrack.mobile,
            requirementsSummary:
                'Dart null-safety, tata letak responsif, state management, dan integrasi HTTP.',
            matchPercent: 93,
          ),
          JobVacancyRecommendation(
            id: 'rec_mob_2',
            companyName: 'Gema Produk Digital',
            position: 'Mobile Engineer Intern',
            location: 'Yogyakarta · Hybrid',
            track: CareerTrack.mobile,
            requirementsSummary:
                'Navigasi Flutter, parsing JSON, dan penyimpanan lokal dasar.',
            matchPercent: 88,
          ),
        ],
      CareerTrack.uiux => const [
          JobVacancyRecommendation(
            id: 'rec_uiux_1',
            companyName: 'Studio Antarmuka Nusantara',
            position: 'Junior Product Designer (UI/UX)',
            location: 'Jakarta · Hybrid',
            track: CareerTrack.uiux,
            requirementsSummary:
                'Riset pengguna dasar, wireframe, sistem desain, dan usability testing.',
            matchPercent: 91,
          ),
          JobVacancyRecommendation(
            id: 'rec_uiux_2',
            companyName: 'Aksara Produk Kreatif',
            position: 'UI/UX Designer Intern',
            location: 'Surabaya · Remote',
            track: CareerTrack.uiux,
            requirementsSummary:
                'Hierarki visual, UX writing, prototipe interaktif, dan handoff.',
            matchPercent: 86,
          ),
        ],
    };
  }
}
