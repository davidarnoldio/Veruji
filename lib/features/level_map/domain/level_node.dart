enum CareerTrack {
  frontend(
    label: 'Frontend',
    fullName: 'Frontend Development',
    summary: 'HTML semantik, CSS responsif, JavaScript, komponen UI, dan aksesibilitas.',
  ),
  backend(
    label: 'Backend',
    fullName: 'Backend Development',
    summary: 'REST API, basis data, autentikasi, keamanan server, dan arsitektur layanan.',
  ),
  mobile(
    label: 'Mobile',
    fullName: 'Mobile Development',
    summary: 'Widget Flutter, state management, navigasi, dan integrasi API.',
  ),
  uiux(
    label: 'UI/UX',
    fullName: 'Desain UI/UX',
    summary: 'Riset pengguna, arsitektur informasi, tata letak, dan uji kegunaan.',
  );

  const CareerTrack({
    required this.label,
    required this.fullName,
    required this.summary,
  });

  final String label;
  final String fullName;
  final String summary;
}

enum LevelStatus {
  completed,
  unlocked,
  locked,
}

class LevelNode {
  const LevelNode({
    required this.level,
    required this.title,
    required this.topicSummary,
    required this.status,
    this.bestScore,
  });

  final int level;
  final String title;
  final String topicSummary;
  final LevelStatus status;
  final int? bestScore;

  /// Aturan jumlah soal: Level 1-3 (3 soal), Level 4-9 (4 soal), Level 10 (5 soal).
  int get questionCount {
    if (level <= 3) return 3;
    if (level <= 9) return 4;
    return 5;
  }

  static const int passingScore = 85;
}
