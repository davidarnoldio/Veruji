import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';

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
  List<AssessmentQuestion> _questions = const <AssessmentQuestion>[];
  List<TextEditingController> _controllers = const <TextEditingController>[];
  int _currentIndex = 0;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  DateTime? _serverUtcNow;
  String? _assignmentId;
  bool _isLoading = true;
  bool _isEvaluating = false;
  String? _evalErrorMessage;
  String? _lockedReason;

  @override
  void initState() {
    super.initState();
    unawaited(_initDailyQuest());
  }

  Future<void> _initDailyQuest() async {
    final serverUtc = await widget.appState.syncServerUtcTime();
    if (!mounted) return;

    final app = widget.appState.applicationById(widget.applicationId);
    final availability = widget.appState.dailyQuestAvailabilityFor(
      applicationId: app?.id,
      serverNowUtc: serverUtc,
    );

    if (app == null || !availability.isUnlocked) {
      setState(() {
        _isLoading = false;
        _lockedReason = availability.reason;
      });
      return;
    }

    if (availability.isCompletedToday) {
      setState(() {
        _isLoading = false;
        _lockedReason =
            'Daily Quest untuk lowongan ${app.companyName} hari ini (${availability.todayUtcKey} UTC) sudah selesai.';
      });
      return;
    }

    final competencyWeak = widget.appState.attemptHistory
        .where((a) => a.jobApplicationId == app.id)
        .expand((a) => a.wrongItems.map((w) => w.topic));
    final priorDailyWeak = widget.appState.dailyQuestWeakTopicsFor(app.id);
    final priorImproved = widget.appState.dailyQuestImprovedTopicsFor(app.id);
    final weakTopics = {...competencyWeak, ...priorDailyWeak}.toList();

    final generated = await widget.appState.aiRepository.generateDailyQuest(
      userId: widget.appState.userEmail.isNotEmpty
          ? widget.appState.userEmail
          : 'user',
      jobApplicationId: app.id,
      track: app.track,
      companyName: app.companyName,
      position: app.position,
      targetJobRequirements: app.requirementsSummary,
      weakTopics: weakTopics,
      improvedTopics: priorImproved,
      missedUtcDays: availability.missedUtcDays,
      questionCount: availability.recommendedQuestionCount,
    );

    if (!mounted) return;
    if (generated == null || generated.questions.isEmpty) {
      setState(() {
        _isLoading = false;
        _lockedReason =
            'Soal Daily Quest personal sedang belum dapat dimuat dari layanan AI. Silakan coba lagi beberapa saat.';
      });
      return;
    }

    setState(() {
      _serverUtcNow = serverUtc;
      _assignmentId = generated.assignmentId;
      _questions = generated.questions;
      _controllers = List.generate(
        _questions.length,
        (_) => TextEditingController(),
      );
      _isLoading = false;
    });

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _finishQuest() async {
    if (_isEvaluating) return;
    _timer?.cancel();
    setState(() {
      _isEvaluating = true;
      _evalErrorMessage = null;
    });

    final answeredCount =
        _controllers.where((c) => c.text.trim().isNotEmpty).length;
    final answersPayload = _questions.asMap().entries.map((e) {
      return {
        'questionId': e.value.id,
        'topic': e.value.topic,
        'prompt': e.value.prompt,
        'answer': _controllers[e.key].text.trim(),
      };
    }).toList();

    final assignmentId = _assignmentId ?? '';
    final evalData = await widget.appState.aiRepository.evaluateDailyQuest(
      assignmentId: assignmentId,
      answers: answersPayload,
      durationSeconds: _elapsed.inSeconds,
      userId: widget.appState.userEmail,
    );

    if (!mounted) return;
    // ATURAN KRITIS: Jangan memanggil completeDailyQuest() sebelum
    // evaluationStatus == 'EVALUATED' DAN savedPermanently == true (saat login Firebase).
    final isEvaluated =
        evalData != null && evalData['evaluationStatus'] == 'EVALUATED';
    final isSavedPermanently = !widget.appState.isFirebaseSignedIn ||
        (evalData != null && evalData['savedPermanently'] == true);
    if (!isEvaluated || !isSavedPermanently) {
      setState(() {
        _isEvaluating = false;
        _evalErrorMessage = !isEvaluated
            ? 'Evaluasi belum berhasil. Jawaban kamu tetap tersedia untuk dicoba kembali.'
            : 'Hasil evaluasi belum terkonfirmasi tersimpan permanen di server. Jawaban tetap tersedia — ketuk coba kembali.';
      });
      return;
    }

    final newWeak = (evalData['weakTopics'] is List)
        ? (evalData['weakTopics'] as List)
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList()
        : const <String>[];
    final newImproved = (evalData['improvedTopics'] is List)
        ? (evalData['improvedTopics'] as List)
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList()
        : const <String>[];

    if (newWeak.isNotEmpty || newImproved.isNotEmpty) {
      widget.appState.saveDailyQuestWeakTopics(
        widget.applicationId,
        newWeak,
        improvedTopics: newImproved,
      );
    }

    // Pertahankan hubungan hasil dengan tanggal UTC asal assignment (mis. mulai 23:55, selesai 00:05).
    final assignmentDateKey = evalData['assignmentUtcDateKey'] as String?;
    final assignmentUtc = (assignmentDateKey != null &&
            assignmentDateKey.length == 10)
        ? (DateTime.tryParse('${assignmentDateKey}T00:00:00Z')?.toUtc() ??
            _serverUtcNow ??
            await widget.appState.syncServerUtcTime())
        : (_serverUtcNow ?? await widget.appState.syncServerUtcTime());
    if (!mounted) return;
    final persisted = await widget.appState.completeDailyQuest(
      _elapsed,
      applicationId: widget.applicationId,
      serverNowUtc: assignmentUtc,
    );
    if (!mounted) return;
    if (!persisted) {
      setState(() {
        _isEvaluating = false;
        _evalErrorMessage =
            'Gagal menyimpan progres Daily Quest ke cloud. Jawaban kamu tetap tersedia — coba lagi.';
      });
      return;
    }

    final feedback = evalData['feedback'] as String?;
    final correctCount = (evalData['correctCount'] as num?)?.toInt();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => DailyQuestProgressScreen(
          answeredCount: answeredCount,
          totalCount: _questions.length,
          elapsed: _elapsed,
          correctCount: correctCount,
          aiFeedback: feedback,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(centerTitle: true, title: const Text('Daily Quest')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_lockedReason != null || _questions.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(centerTitle: true, title: const Text('Daily Quest')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daily Quest Belum Tersedia',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  _lockedReason ??
                      'Selesaikan Tes Kompeten dan Wawancara terlebih dahulu.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Kembali'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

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
                  if (_evalErrorMessage != null) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _evalErrorMessage!,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: AppColors.danger),
                      ),
                    ),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isEvaluating ? null : _finishQuest,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.mintSoft,
                        foregroundColor: AppColors.textPrimary,
                      ),
                      child: Text(
                        _isEvaluating
                            ? 'Sedang mengevaluasi jawaban...'
                            : (_evalErrorMessage != null
                                ? 'Coba Evaluasi Kembali'
                                : 'Simpan & Selesaikan'),
                      ),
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
    this.correctCount,
    this.aiFeedback,
  });

  final int answeredCount;
  final int totalCount;
  final Duration elapsed;
  final int? correctCount;
  final String? aiFeedback;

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
                    if (correctCount != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Evaluasi AI: $correctCount dari $totalCount jawaban tepat',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.primaryInk,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                    if (aiFeedback != null && aiFeedback!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        aiFeedback!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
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
