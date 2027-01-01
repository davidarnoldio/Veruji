/// Mesin aturan waktu UTC untuk Daily Quest & Review H-1 Wawancara Perusahaan.
/// Seluruh keputusan menggunakan timestamp UTC server, bukan tanggal lokal perangkat.
class DailyQuestAvailability {
  const DailyQuestAvailability({
    required this.isUnlocked,
    required this.isCompletedToday,
    required this.todayUtcKey,
    required this.missedUtcDays,
    required this.recommendedQuestionCount,
    required this.reason,
    this.firstAvailableAtUtc,
    this.nextResetAtUtc,
  });

  final bool isUnlocked;
  final bool isCompletedToday;
  final String todayUtcKey;
  final int missedUtcDays;
  final int recommendedQuestionCount;
  final String reason;
  final DateTime? firstAvailableAtUtc;
  final DateTime? nextResetAtUtc;
}

abstract final class UtcDailyQuestEngine {
  static const int baseQuestionCount = 4;
  static const int maxExtraQuestions = 4;

  /// Mengonversi [dateTime] ke kunci tanggal UTC konsisten `YYYY-MM-DD`.
  static String formatUtcDateKey(DateTime dateTime) {
    final utc = dateTime.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Awal tanggal UTC (00:00:00.000Z) untuk [dateTime].
  static DateTime startOfUtcDay(DateTime dateTime) {
    final utc = dateTime.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }

  /// Awal tanggal UTC berikutnya (00:00:00.000Z besok UTC) setelah [completedAt].
  /// Contoh:
  /// - 1 Jan 06:50 WIB (31 Des 23:50 UTC) -> 1 Jan 00:00 UTC (1 Jan 07:00 WIB)
  /// - 1 Jan 10:00 WIB (1 Jan 03:00 UTC)  -> 2 Jan 00:00 UTC (2 Jan 07:00 WIB)
  /// - 2 Jan 07:00 WIB (2 Jan 00:00 UTC)  -> 3 Jan 00:00 UTC (3 Jan 07:00 WIB)
  static DateTime computeFirstAvailableAtUtc(DateTime completedAt) {
    final utc = completedAt.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day + 1);
  }

  /// Mem-parse kunci `YYYY-MM-DD` menjadi `DateTime.utc(y, m, d)`.
  static DateTime? parseUtcDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  /// Mengevaluasi ketersediaan Daily Quest untuk satu lowongan berdasarkan
  /// [serverNowUtc] (waktu server UTC resmi).
  static DailyQuestAvailability evaluate({
    required bool competencyPassed,
    required bool interviewCompleted,
    required DateTime? competencyCompletedAtUtc,
    required DateTime? interviewCompletedAtUtc,
    required DateTime? persistedFirstAvailableAtUtc,
    required List<String> completedUtcDateKeys,
    required DateTime serverNowUtc,
  }) {
    final nowUtc = serverNowUtc.toUtc();
    final todayStart = startOfUtcDay(nowUtc);
    final todayKey = formatUtcDateKey(nowUtc);
    final nextReset = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day + 1);

    if (!competencyPassed) {
      return DailyQuestAvailability(
        isUnlocked: false,
        isCompletedToday: false,
        todayUtcKey: todayKey,
        missedUtcDays: 0,
        recommendedQuestionCount: baseQuestionCount,
        reason:
            'Selesaikan Tes Kompeten dengan nilai minimal 90 untuk membuka jalur wawancara dan Daily Quest.',
        nextResetAtUtc: nextReset,
      );
    }

    if (!interviewCompleted) {
      return DailyQuestAvailability(
        isUnlocked: false,
        isCompletedToday: false,
        todayUtcKey: todayKey,
        missedUtcDays: 0,
        recommendedQuestionCount: baseQuestionCount,
        reason:
            'Selesaikan Tes Wawancara AI terlebih dahulu untuk mengaktifkan Daily Quest harian.',
        nextResetAtUtc: nextReset,
      );
    }

    // completedAt = waktu terakhir dari penyelesaian Tes Kompeten lulus dan Tes Wawancara.
    DateTime? latestCompletedAt;
    if (competencyCompletedAtUtc != null && interviewCompletedAtUtc != null) {
      latestCompletedAt =
          competencyCompletedAtUtc.isAfter(interviewCompletedAtUtc)
              ? competencyCompletedAtUtc.toUtc()
              : interviewCompletedAtUtc.toUtc();
    } else {
      latestCompletedAt =
          (interviewCompletedAtUtc ?? competencyCompletedAtUtc)?.toUtc();
    }

    final firstAvailable = persistedFirstAvailableAtUtc?.toUtc() ??
        (latestCompletedAt != null
            ? computeFirstAvailableAtUtc(latestCompletedAt)
            : nextReset);

    if (nowUtc.isBefore(firstAvailable)) {
      return DailyQuestAvailability(
        isUnlocked: false,
        isCompletedToday: false,
        todayUtcKey: todayKey,
        missedUtcDays: 0,
        recommendedQuestionCount: baseQuestionCount,
        firstAvailableAtUtc: firstAvailable,
        nextResetAtUtc: firstAvailable,
        reason:
            'Daily Quest pertama terbuka saat pergantian hari UTC (00:00 UTC / 07:00 WIB).',
      );
    }

    final uniqueCompleted = completedUtcDateKeys.toSet();
    final isCompletedToday = uniqueCompleted.contains(todayKey);

    // Hitung hari UTC yang terlewat: hanya hari penuh sejak firstAvailable
    // hingga kemarin (TIDAK menghitung hari sebelum eligible & TIDAK menghitung hari ini).
    final firstDay = startOfUtcDay(firstAvailable);
    int missedDays = 0;
    if (todayStart.isAfter(firstDay)) {
      final totalPriorEligibleDays = todayStart.difference(firstDay).inDays;
      int completedPriorDays = 0;
      for (final key in uniqueCompleted) {
        final parsed = parseUtcDateKey(key);
        if (parsed != null &&
            !parsed.isBefore(firstDay) &&
            parsed.isBefore(todayStart)) {
          completedPriorDays += 1;
        }
      }
      missedDays = (totalPriorEligibleDays - completedPriorDays).clamp(0, 365);
    }

    // Tambahan soal proporsional untuk hari terlewat (maks. +4 soal, idempoten).
    final extra = missedDays.clamp(0, maxExtraQuestions);
    final totalQuestions = baseQuestionCount + extra;

    return DailyQuestAvailability(
      isUnlocked: true,
      isCompletedToday: isCompletedToday,
      todayUtcKey: todayKey,
      missedUtcDays: missedDays,
      recommendedQuestionCount: totalQuestions,
      firstAvailableAtUtc: firstAvailable,
      nextResetAtUtc: nextReset,
      reason: isCompletedToday
          ? 'Daily Quest hari ini ($todayKey UTC) selesai. Reset berikutnya pukul 00:00 UTC (07:00 WIB).'
          : (missedDays > 0
              ? 'Tersedia $totalQuestions soal latihan (termasuk +$extra penguatan karena $missedDays hari terlewat).'
              : 'Daily Quest hari ini ($todayKey UTC) siap dikerjakan tanpa batas waktu.'),
    );
  }

  /// Mengecek apakah Review H-1 terbuka (tepat H-1 sebelum tanggal wawancara
  /// perusahaan berdasarkan tanggal kalender yang disimpan).
  static bool isH1ReviewAvailable({
    required DateTime? companyInterviewDate,
    required DateTime now,
  }) {
    if (companyInterviewDate == null) return false;
    final interviewWib = companyInterviewDate.toUtc().add(const Duration(hours: 7));
    final nowWib = now.toUtc().add(const Duration(hours: 7));
    final interviewDay = DateTime.utc(interviewWib.year, interviewWib.month, interviewWib.day);
    final today = DateTime.utc(nowWib.year, nowWib.month, nowWib.day);
    final diffDays = interviewDay.difference(today).inDays;
    // Terbuka tepat 1 hari sebelum wawancara perusahaan (H-1) hingga hari-H sebelum sesi.
    return diffDays == 1 || diffDays == 0;
  }
}
