import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/assessment/data/ai_assessment_repository.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';

/// Layar penuh Review H-1 — personal khusus untuk satu lowongan perusahaan.
/// Tidak pernah mencampurkan kesalahan dari perusahaan atau bidang lain.
/// Bersifat opsional dan boleh dilewati tanpa pengurangan nilai/progres.
class ReviewH1Screen extends StatefulWidget {
  const ReviewH1Screen({
    super.key,
    required this.appState,
    this.application,
  });

  final AppState appState;
  final JobApplication? application;

  @override
  State<ReviewH1Screen> createState() => _ReviewH1ScreenState();
}

class _ReviewH1ScreenState extends State<ReviewH1Screen> {
  PersonalizedReviewH1Data? _aiReview;
  bool _loadingAi = false;
  bool _aiFailed = false;

  JobApplication? get _targetApp =>
      widget.application ?? widget.appState.nextInterviewApplication;

  List<AttemptQuestionFeedback> get _scopedWrongItems {
    final app = _targetApp;
    if (app == null) return const <AttemptQuestionFeedback>[];
    // STRICT ISOLATION: hanya ambil kesalahan milik lowongan ini!
    return widget.appState.attemptHistory
        .where((a) => a.jobApplicationId == app.id)
        .expand((a) => a.wrongItems)
        .take(6)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadPersonalizedReview());
  }

  Future<void> _loadPersonalizedReview() async {
    final app = _targetApp;
    if (app == null) return;
    setState(() {
      _loadingAi = true;
      _aiFailed = false;
    });
    final wrong = _scopedWrongItems;
    final interviewTranscript = widget.appState
        .getLatestInterviewForApplication(app.id)
        ?.transcript;
    final data = await widget.appState.aiRepository.generateReviewH1(
      userId: widget.appState.userEmail.isNotEmpty
          ? widget.appState.userEmail
          : 'user',
      jobApplicationId: app.id,
      companyName: app.companyName,
      position: app.position,
      targetJobRequirements: app.requirementsSummary,
      wrongItems: wrong.map((w) => w.toJson()).toList(),
      interviewTranscript: interviewTranscript,
      dailyQuestWeakTopics: widget.appState.dailyQuestWeakTopicsFor(app.id),
      dailyQuestImprovedTopics:
          widget.appState.dailyQuestImprovedTopicsFor(app.id),
      interviewDateIso: app.interviewDate?.toIso8601String(),
    );
    if (!mounted) return;
    setState(() {
      _aiReview = data;
      _aiFailed = data == null;
      _loadingAi = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final targetApp = _targetApp;
    final wrongItems = _scopedWrongItems;
    final canOpenInterview = targetApp != null &&
        widget.appState.isInterviewUnlockedForApplication(targetApp.id);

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
                      'Persiapan opsional H-1 khusus lowongan ini. Melewati sesi ini tidak mengurangi nilai atau progres.',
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
                    'Ringkasan Materi & Perbaikan Jawaban',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (_aiFailed && !_loadingAi) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Ringkasan AI sedang tidak tersedia. Menampilkan catatan aktual dari riwayat lowongan ini.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _loadPersonalizedReview,
                        child: const Text('Coba Muat Ulang Ringkasan AI'),
                      ),
                    ),
                  ],
                  if (_loadingAi)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: LinearProgressIndicator(),
                    )
                  else if (_aiReview != null && _aiReview!.items.isNotEmpty) ...[
                    for (final item in _aiReview!.items) ...[
                      Text(
                        item['topic'] ?? 'Kompetensi Inti',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.primaryInk,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      if ((item['mistakeSummary'] ?? '').isNotEmpty)
                        Text(
                          'Evaluasi: ${item['mistakeSummary']}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if ((item['improvedAnswer'] ?? '').isNotEmpty)
                        Text(
                          'Contoh perbaikan: ${item['improvedAnswer']}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.textPrimary,
                              ),
                        ),
                      const SizedBox(height: 10),
                    ],
                  ] else if (wrongItems.isNotEmpty) ...[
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
                  ] else
                    Text(
                      targetApp == null
                          ? 'Belum ada lowongan aktif dengan jadwal wawancara.'
                          : 'Belum ada kesalahan tercatat pada lowongan ${targetApp.companyName}. Fokuskan persiapan pada syarat utama: ${targetApp.requirementsSummary}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (canOpenInterview) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Wawancara Verbal')),
                          body: InterviewScreen(
                            appState: widget.appState,
                            jobApplicationId: targetApp.id,
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Latihan Wawancara'),
                ),
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () {
                  if (targetApp != null) {
                    widget.appState.skipH1Review(targetApp.id);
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
