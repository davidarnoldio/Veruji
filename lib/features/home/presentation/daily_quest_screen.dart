import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/assessment/data/question_mock_data.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar penuh Daily Quest (`daily_quest.png`) & Perkembangan (`perkembangan_daily_quest.png`).
/// Tanpa batas waktu (timer), tetapi waktu pengerjaan tetap dicatat.
class DailyQuestScreen extends StatefulWidget {
  const DailyQuestScreen({
    super.key,
    required this.appState,
    this.applicationId,
  });

  final AppState appState;
  final String? applicationId;

  @override
  State<DailyQuestScreen> createState() => _DailyQuestScreenState();
}

class _DailyQuestScreenState extends State<DailyQuestScreen> {
  late final List<AssessmentQuestion> _questions;
  late final List<TextEditingController> _controllers;
  int _currentIndex = 0;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  DateTime? _serverUtcNow;

  @override
  void initState() {
    super.initState();
    final availability = widget.appState.dailyQuestAvailabilityFor(
      applicationId: widget.applicationId,
    );
    final baseQuestions = QuestionMockData.questionsFor(
      track: widget.appState.selectedTrack ?? CareerTrack.frontend,
      level: 4,
      adaptiveDifficulty: QuestionDifficulty.easy,
    );
    final extraCount =
        (availability.recommendedQuestionCount - baseQuestions.length)
            .clamp(0, 4);
    final extraQuestions = extraCount > 0
        ? QuestionMockData.questionsFor(
            track: widget.appState.selectedTrack ?? CareerTrack.frontend,
            level: 5,
            adaptiveDifficulty: QuestionDifficulty.medium,
          ).take(extraCount).toList()
        : const <AssessmentQuestion>[];
    _questions = [...baseQuestions, ...extraQuestions];
    _controllers = List.generate(
      _questions.length,
      (_) => TextEditingController(),
    );
    unawaited(_syncUtc());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
    });
  }

  Future<void> _syncUtc() async {
    final utc = await widget.appState.syncServerUtcTime();
    if (mounted) {
      setState(() => _serverUtcNow = utc);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _finishQuest() {
    _timer?.cancel();
    final answeredCount =
        _controllers.where((c) => c.text.trim().isNotEmpty).length;
    widget.appState.completeDailyQuest(
      _elapsed,
      applicationId: widget.applicationId,
      serverNowUtc: _serverUtcNow ?? widget.appState.effectiveServerUtcNow,
    );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => DailyQuestProgressScreen(
          answeredCount: answeredCount,
          totalCount: _questions.length,
          elapsed: _elapsed,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final question = _questions[_currentIndex];
    final answered = _controllers[_currentIndex].text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        centerTitle: true,
        title: const Text('Daily Quest'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Tanpa batas waktu',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Divider(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                children: [
                  Row(
                    children: [
                      Text(
                        'Pertanyaan ${_currentIndex + 1} dari ${_questions.length}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const Spacer(),
                      Text(
                        'Waktu dicatat · ${formatStopwatch(_elapsed)}',
                        style: AppTypography.timer(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (_currentIndex + 1) / _questions.length,
                      minHeight: 5,
                      backgroundColor: AppColors.border,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      for (var i = 0; i < _questions.length; i++) ...[
                        InkWell(
                          onTap: () => setState(() => _currentIndex = i),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            width: 34,
                            height: 44,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: i == _currentIndex
                                  ? AppColors.primary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: i == _currentIndex
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: answered
                              ? AppColors.mintSoft
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          answered ? 'Terjawab' : 'Belum dijawab',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          question.topic,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          question.prompt,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(height: 1.4),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _controllers[_currentIndex],
                          onChanged: (_) => setState(() {}),
                          minLines: 4,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            fillColor: AppColors.background,
                            hintText: 'Tulis jawaban ringkas Anda...',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _currentIndex > 0
                              ? () => setState(() => _currentIndex -= 1)
                              : null,
                          child: const Text('Sebelumnya'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _currentIndex < _questions.length - 1
                              ? () => setState(() => _currentIndex += 1)
                              : null,
                          child: const Text('Selanjutnya'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _finishQuest,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.mintSoft,
                        foregroundColor: AppColors.textPrimary,
                      ),
                      child: const Text('Simpan & Selesaikan'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DailyQuestProgressScreen extends StatelessWidget {
  const DailyQuestProgressScreen({
    super.key,
    required this.answeredCount,
    required this.totalCount,
    required this.elapsed,
  });

  final int answeredCount;
  final int totalCount;
  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Perkembangan Daily Quest')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Latihan harian selesai',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Waktu pengerjaan dicatat tanpa timer untuk memantau konsistensi belajarmu.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Soal terjawab: $answeredCount dari $totalCount',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Durasi tercatat: ${formatStopwatch(elapsed)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Kembali ke Beranda'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
