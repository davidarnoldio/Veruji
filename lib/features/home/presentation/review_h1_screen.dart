import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';

/// Layar penuh Ulasan H-1 (`ulasan_h_1.png`) — opsional menjelang wawancara.
class ReviewH1Screen extends StatelessWidget {
  const ReviewH1Screen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final topics = appState.retrainTopics;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Ulasan H-1')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Jawaban yang perlu diperbaiki',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    topics.isEmpty
                        ? 'Belum ada catatan topik yang salah atau lambat. Anda tetap bisa melakukan pemanasan wawancara verbal.'
                        : 'Topik untuk disegarkan dengan bahasamu sendiri: ${topics.join(', ')}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Wawancara Verbal')),
                        body: InterviewScreen(appState: appState),
                      ),
                    ),
                  );
                },
                child: const Text('Latihan Wawancara'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Lewati'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
