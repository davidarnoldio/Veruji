import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/learn/presentation/chapter_test_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar penuh baca Materi (`materi.png`).
class MaterialScreen extends StatelessWidget {
  const MaterialScreen({
    super.key,
    required this.appState,
    required this.levelNode,
  });

  final AppState appState;
  final LevelNode levelNode;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Materi · Bab ${levelNode.level}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
          children: [
            Text(
              levelNode.title,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              levelNode.topicSummary,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ringkasan Konsep Inti',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '1. Pahami struktur dasar dan alasan pemilihan pendekatan teknis.\n'
                    '2. Biasakan menulis sintaks secara mandiri tanpa bergantung pada pilihan ganda.\n'
                    '3. Siapkan penjelasan singkat dengan bahasa sendiri untuk soal esai dan wawancara.',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.55,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ChapterTestScreen(
                        appState: appState,
                        levelNode: levelNode,
                      ),
                    ),
                  );
                },
                child: Text('Mulai Tes Bab ${levelNode.level}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
