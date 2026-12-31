import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';

/// Layar penuh Ulasan H-1 — opsional menjelang wawancara perusahaan.
/// Melewati Ulasan H-1 tidak mengurangi nilai ataupun progres.
class ReviewH1Screen extends StatelessWidget {
  const ReviewH1Screen({
    super.key,
    required this.appState,
    this.application,
  });

  final AppState appState;
  final JobApplication? application;

  @override
  Widget build(BuildContext context) {
    final targetApp = application ?? appState.nextInterviewApplication;
    final topics = appState.retrainTopics;
    final wrongItems = appState.attemptHistory
        .expand((a) => a.wrongItems)
        .take(5)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Review H-1 Wawancara')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            if (targetApp != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.softGreen,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${targetApp.position} · ${targetApp.companyName}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Persiapan opsional H-1 sebelum wawancara perusahaan. Melewati sesi ini tidak mengurangi nilai atau progres.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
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
                    'Ringkasan Materi & Kesalahan Sebelumnya',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    topics.isEmpty
                        ? 'Belum ada catatan topik yang salah atau lambat. Kamu tetap bisa mengulas ulang jawaban sebelumnya.'
                        : 'Topik prioritas untuk diperkuat dengan gaya bahasamu sendiri: ${topics.join(', ')}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (wrongItems.isNotEmpty) ...[
                    const Divider(height: 20),
                    for (final item in wrongItems) ...[
                      Text(
                        item.topic,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.primaryInk,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.prompt,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Saran perbaikan: ${item.aiFeedback}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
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
                        body: InterviewScreen(
                          appState: appState,
                          jobApplicationId: targetApp?.id,
                        ),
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
                onPressed: () {
                  if (targetApp != null) {
                    appState.skipH1Review(targetApp.id);
                  }
                  Navigator.of(context).pop();
                },
                child: const Text('Lewati (Tanpa Pengurangan Nilai)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
