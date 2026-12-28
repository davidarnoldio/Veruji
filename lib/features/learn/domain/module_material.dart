/// Sub-bagian materi fondasi dalam satu bab modul.
class MaterialSection {
  const MaterialSection({
    required this.heading,
    required this.explanation,
    this.codeExample,
    this.commonMistake,
  });

  final String heading;
  final String explanation;
  final String? codeExample;
  final String? commonMistake;
}

/// Materi fondasi lengkap untuk satu bab/level yang selaras langsung dengan soal.
class ModuleMaterial {
  const ModuleMaterial({
    required this.level,
    required this.title,
    required this.estimatedReadMinutes,
    required this.whyItMatters,
    required this.sections,
    required this.readinessChecklist,
    required this.alignedTopics,
  });

  final int level;
  final String title;
  final int estimatedReadMinutes;
  final String whyItMatters;
  final List<MaterialSection> sections;
  final List<String> readinessChecklist;
  final List<String> alignedTopics;

  /// Mengubah isi materi modul menjadi konteks ringkas terstruktur untuk prompt
  /// Gemini API di backend agar 100% soal selaras dengan materi yang dibaca.
  String toAiContext() {
    final buffer = StringBuffer()
      ..writeln('Judul Modul (Level $level): $title')
      ..writeln('Topik wajib yang diuji: ${alignedTopics.join(', ')}')
      ..writeln('Fondasi materi yang telah dipelajari mahasiswa:');
    for (final s in sections) {
      buffer.writeln('- ${s.heading}: ${s.explanation}');
      if (s.codeExample != null && s.codeExample!.isNotEmpty) {
        buffer.writeln('  Contoh sintaks: ${s.codeExample!.replaceAll('\n', ' ')}');
      }
    }
    return buffer.toString();
  }
}
