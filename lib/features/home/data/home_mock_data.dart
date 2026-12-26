import 'package:langkah_karier/features/level_map/domain/level_node.dart';

class DailyQuestItem {
  const DailyQuestItem({
    required this.title,
    required this.subtitle,
    required this.estimatedMinutes,
  });

  final String title;
  final String subtitle;
  final int estimatedMinutes;
}

class ReviewItem {
  const ReviewItem({
    required this.topic,
    required this.reason,
  });

  final String topic;
  final String reason;
}

abstract final class HomeMockData {
  static DailyQuestItem dailyQuestFor(CareerTrack track) {
    return switch (track) {
      CareerTrack.frontend => const DailyQuestItem(
          title: 'Perbaiki struktur heading halaman profil',
          subtitle: 'Tanpa timer, waktu pengerjaan tetap dicatat.',
          estimatedMinutes: 3,
        ),
      CareerTrack.backend => const DailyQuestItem(
          title: 'Tentukan kode status HTTP untuk 3 kasus API',
          subtitle: 'Tanpa timer, waktu pengerjaan tetap dicatat.',
          estimatedMinutes: 3,
        ),
      CareerTrack.mobile => const DailyQuestItem(
          title: 'Rapikan tata letak kartu responsif di Flutter',
          subtitle: 'Tanpa timer, waktu pengerjaan tetap dicatat.',
          estimatedMinutes: 3,
        ),
      CareerTrack.uiux => const DailyQuestItem(
          title: 'Tulis ulang label tombol agar lebih jelas',
          subtitle: 'Tanpa timer, waktu pengerjaan tetap dicatat.',
          estimatedMinutes: 3,
        ),
    };
  }

  static List<ReviewItem> defaultReviewsFor(CareerTrack track) {
    return switch (track) {
      CareerTrack.frontend => const [
          ReviewItem(
            topic: 'HTML Semantik',
            reason: 'Opsional — segarkan ingatan sebelum masuk tes atau wawancara.',
          ),
        ],
      CareerTrack.backend => const [
          ReviewItem(
            topic: 'Keamanan Kunci API AI',
            reason: 'Opsional — segarkan ingatan sebelum masuk tes atau wawancara.',
          ),
        ],
      CareerTrack.mobile => const [
          ReviewItem(
            topic: 'Null Safety Dart',
            reason: 'Opsional — segarkan ingatan sebelum masuk tes atau wawancara.',
          ),
        ],
      CareerTrack.uiux => const [
          ReviewItem(
            topic: 'Hierarki Visual',
            reason: 'Opsional — segarkan ingatan sebelum masuk tes atau wawancara.',
          ),
        ],
    };
  }
}
