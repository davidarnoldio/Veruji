import 'dart:async';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/utils/duration_formatter.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Wawancara Verbal tanpa transkrip dummy bawaan (pengguna menulis/merekam jawabannya sendiri).
class InterviewScreen extends StatefulWidget {
  const InterviewScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  State<InterviewScreen> createState() => _InterviewScreenState();
}

class _InterviewScreenState extends State<InterviewScreen> {
  final TextEditingController _transcriptController = TextEditingController();
  bool _isRecording = false;
  Duration _recordDuration = Duration.zero;
  Timer? _recordTimer;

  @override
  void dispose() {
    _recordTimer?.cancel();
    _transcriptController.dispose();
    super.dispose();
  }

  String _questionFor(CareerTrack track) {
    return switch (track) {
      CareerTrack.frontend =>
        'Bagaimana Anda memastikan web nyaman di ponsel?',
      CareerTrack.backend =>
        'Bagaimana cara Anda menjaga keamanan endpoint API dan kunci layanan AI?',
      CareerTrack.mobile =>
        'Bagaimana Anda menjaga tampilan Flutter tetap lancar untuk daftar panjang?',
      CareerTrack.uiux =>
        'Bagaimana proses Anda saat pengguna bingung pada alur layar di prototipe?',
    };
  }

  void _toggleRecording() {
    if (_isRecording) {
      _recordTimer?.cancel();
      setState(() => _isRecording = false);
      return;
    }

    _recordDuration = Duration.zero;
    setState(() => _isRecording = true);
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _recordDuration += const Duration(seconds: 1);
      });
    });
  }

  void _evaluateAnswer(CareerTrack track) {
    final text = _transcriptController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tulis atau rekam jawabanmu terlebih dahulu.'),
        ),
      );
      return;
    }

    final wordCount = text.split(RegExp(r'\s+')).length;
    final contentScore = (wordCount >= 20 ? 89 : 76).clamp(60, 95);
    final fluencyScore = (wordCount >= 16 ? 86 : 78).clamp(60, 95);
    const confidenceScore = 84;
    const cameraFocusScore = 90;

    widget.appState.saveInterviewEvaluation(
      InterviewEvaluation(
        question: _questionFor(track),
        transcript: text,
        contentScore: contentScore,
        fluencyScore: fluencyScore,
        confidenceScore: confidenceScore,
        cameraFocusScore: cameraFocusScore,
        feedback: wordCount >= 20
            ? 'Jawaban terstruktur dengan baik dan langsung menjawab inti pertanyaan. Pertahankan kontak mata ke kamera.'
            : 'Jawaban cukup singkat. Tambahkan contoh konkret agar penilaian isi jawaban lebih kuat.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final track = widget.appState.selectedTrack;
        if (track == null) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Pilih bidang karier terlebih dahulu di Beranda untuk memulai latihan Wawancara Verbal.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          );
        }

        final question = _questionFor(track);
        final latest = widget.appState.latestInterview;

        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Text(
                question,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 18),
              Container(
                height: 290,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.cameraFrame,
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: Alignment.center,
                child: Text(
                  _isRecording
                      ? 'Merekam · ${formatStopwatch(_recordDuration)}'
                      : 'Kamera siap · Tatap kamera',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _toggleRecording,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _isRecording ? AppColors.danger : AppColors.primary,
                  ),
                  child: Text(
                    _isRecording ? 'Hentikan Rekaman' : 'Mulai Menjawab',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _transcriptController,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: 'Tulis jawaban atau transkrip lisan Anda di sini...',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _evaluateAnswer(track),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.mintSoft,
                    foregroundColor: AppColors.textPrimary,
                  ),
                  child: const Text('Lihat Hasil Wawancara'),
                ),
              ),
              if (latest != null) ...[
                const SizedBox(height: 24),
                Text(
                  'Hasil Wawancara · Skor ${latest.averageScore}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MetricBar(
                        label: 'Isi jawaban',
                        score: latest.contentScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Kelancaran',
                        score: latest.fluencyScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Kepercayaan diri',
                        score: latest.confidenceScore,
                      ),
                      const SizedBox(height: 10),
                      _MetricBar(
                        label: 'Fokus pandangan ke kamera',
                        score: latest.cameraFocusScore,
                      ),
                      const SizedBox(height: 14),
                      const Divider(),
                      const SizedBox(height: 10),
                      Text(
                        latest.feedback,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MetricBar extends StatelessWidget {
  const _MetricBar({
    required this.label,
    required this.score,
  });

  final String label;
  final int score;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            Text(
              '$score/100',
              style: AppTypography.timer(
                fontSize: 13,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: score / 100,
            minHeight: 6,
            backgroundColor: AppColors.border,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
      ],
    );
  }
}
