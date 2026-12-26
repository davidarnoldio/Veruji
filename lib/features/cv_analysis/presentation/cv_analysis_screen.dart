import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/cv_analysis/data/cv_analysis_mock_data.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar Penilaian Karier & Analisis CV dalam kondisi bersih tanpa rekomendasi dummy awal.
class CvAnalysisScreen extends StatefulWidget {
  const CvAnalysisScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  State<CvAnalysisScreen> createState() => _CvAnalysisScreenState();
}

class _CvAnalysisScreenState extends State<CvAnalysisScreen> {
  bool _showInterestQuiz = false;
  final Map<int, CareerTrack> _quizAnswers = <int, CareerTrack>{};

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final recommendation = widget.appState.latestRecommendation;
        final isLocked = widget.appState.isTrackLocked;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            centerTitle: true,
            title: const Text('Penilaian Karier'),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
              children: [
                Text(
                  'Temukan arah\nkarier IT Anda.',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                        fontSize: 30,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Unggah satu CV untuk memetakan pendidikan, pengalaman, dan keterampilan Anda, atau ikuti tes minat & bakat.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                if (!_showInterestQuiz)
                  _CvUploadBox(
                    uploadedFileName: widget.appState.uploadedCvName,
                    onPickCv: () => _showCvInputSheet(context),
                    onOpenQuiz: () => setState(() => _showInterestQuiz = true),
                  )
                else
                  _InterestQuizSection(
                    answers: _quizAnswers,
                    onSelectOption: (index, track) {
                      setState(() => _quizAnswers[index] = track);
                    },
                    onBackToCv: () => setState(() => _showInterestQuiz = false),
                    onSubmit: () {
                      final rec = CvAnalysisMockData.buildQuizRecommendation(
                        _quizAnswers.values.toList(),
                      );
                      widget.appState.saveCareerRecommendation(rec);
                      setState(() => _showInterestQuiz = false);
                    },
                  ),
                if (recommendation != null) ...[
                  const SizedBox(height: 26),
                  Text(
                    recommendation.sourceLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih satu bidang belajar',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    recommendation.summary,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  _TrackRecommendationCard(
                    label: 'Bidang Utama',
                    badge: 'Kecocokan Tinggi',
                    badgeColor: AppColors.mintSoft,
                    track: recommendation.primaryTrack,
                    selected: widget.appState.selectedTrack ==
                        recommendation.primaryTrack,
                    onTap: () => _selectTrack(
                      context,
                      recommendation.primaryTrack,
                      isLocked,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _TrackRecommendationCard(
                    label: 'Bidang Alternatif',
                    badge: 'Alternatif Selaras',
                    badgeColor: AppColors.background,
                    track: recommendation.alternativeTrack,
                    selected: widget.appState.selectedTrack ==
                        recommendation.alternativeTrack,
                    onTap: () => _selectTrack(
                      context,
                      recommendation.alternativeTrack,
                      isLocked,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: widget.appState.selectedTrack == null
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Lanjut ke Beranda'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _selectTrack(BuildContext context, CareerTrack track, bool isLocked) {
    if (isLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Bidang sedang terkunci sampai seluruh 10 level selesai.',
          ),
        ),
      );
      return;
    }
    widget.appState.selectTrack(track);
  }

  Future<void> _showCvInputSheet(BuildContext context) async {
    final fileNameController = TextEditingController();
    final skillsController = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Unggah data CV Anda',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Masukkan nama berkas PDF/JPG dan ringkasan pengalaman atau keterampilan Anda untuk dianalisis.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: fileNameController,
                decoration: const InputDecoration(
                  hintText: 'Nama berkas (mis. CV_Saya.pdf)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: skillsController,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText:
                      'Tulis pengalaman / keterampilan (mis. HTML, CSS, API, SQL, Flutter, Figma)...',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    final fileName = fileNameController.text.trim().isEmpty
                        ? 'CV_Pengguna.pdf'
                        : fileNameController.text.trim();
                    final text = skillsController.text.toLowerCase();
                    final rec = _analyzeUserText(fileName, text);
                    widget.appState.saveCareerRecommendation(
                      rec,
                      cvFileName: fileName,
                    );
                    Navigator.of(sheetContext).pop();
                  },
                  child: const Text('Analisis CV Sekarang'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  CareerRecommendation _analyzeUserText(String fileName, String text) {
    if (text.contains('api') ||
        text.contains('sql') ||
        text.contains('backend') ||
        text.contains('database') ||
        text.contains('server')) {
      return CareerRecommendation(
        sourceLabel: 'Analisis CV · $fileName',
        primaryTrack: CareerTrack.backend,
        alternativeTrack: CareerTrack.frontend,
        summary:
            'Keterampilan pengolahan data dan layanan server paling cocok diarahkan ke Backend Development, dengan Frontend sebagai alternatif.',
        detectedSkills: const ['Backend & API', 'Basis Data'],
      );
    }
    if (text.contains('flutter') ||
        text.contains('dart') ||
        text.contains('android') ||
        text.contains('mobile')) {
      return CareerRecommendation(
        sourceLabel: 'Analisis CV · $fileName',
        primaryTrack: CareerTrack.mobile,
        alternativeTrack: CareerTrack.frontend,
        summary:
            'Pengalaman pengembangan aplikasi seluler paling cocok diarahkan ke Mobile Development, dengan Frontend sebagai alternatif.',
        detectedSkills: const ['Pengembangan Mobile'],
      );
    }
    if (text.contains('figma') ||
        text.contains('ui') ||
        text.contains('ux') ||
        text.contains('desain') ||
        text.contains('wireframe')) {
      return CareerRecommendation(
        sourceLabel: 'Analisis CV · $fileName',
        primaryTrack: CareerTrack.uiux,
        alternativeTrack: CareerTrack.frontend,
        summary:
            'Pengalaman desain antarmuka dan alur pengguna paling cocok diarahkan ke Desain UI/UX, dengan Frontend sebagai alternatif.',
        detectedSkills: const ['Desain UI/UX'],
      );
    }
    return CareerRecommendation(
      sourceLabel: 'Analisis CV · $fileName',
      primaryTrack: CareerTrack.frontend,
      alternativeTrack: CareerTrack.uiux,
      summary:
          'Rekomendasi awal diarahkan ke Frontend Development sebagai fondasi web, dengan Desain UI/UX sebagai bidang alternatif.',
      detectedSkills: const ['Dasar Web'],
    );
  }
}

class _CvUploadBox extends StatelessWidget {
  const _CvUploadBox({
    required this.uploadedFileName,
    required this.onPickCv,
    required this.onOpenQuiz,
  });

  final String? uploadedFileName;
  final VoidCallback onPickCv;
  final VoidCallback onOpenQuiz;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.upload_file_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              SizedBox(width: 6),
              Text(
                'Unggah CV',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            uploadedFileName != null
                ? 'Terunggah: $uploadedFileName'
                : 'PDF atau JPG · Maks. 5 MB',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onPickCv,
              icon: const Icon(Icons.attach_file_rounded, size: 18),
              label: const Text('Pilih Berkas CV'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: onOpenQuiz,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Belum punya pengalaman IT?',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onOpenQuiz,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Tes minat & bakat',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InterestQuizSection extends StatelessWidget {
  const _InterestQuizSection({
    required this.answers,
    required this.onSelectOption,
    required this.onBackToCv,
    required this.onSubmit,
  });

  final Map<int, CareerTrack> answers;
  final void Function(int index, CareerTrack track) onSelectOption;
  final VoidCallback onBackToCv;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final questions = CvAnalysisMockData.interestQuestions;
    final allAnswered = answers.length == questions.length;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Tes Minat & Bakat',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              TextButton(
                onPressed: onBackToCv,
                child: const Text('Unggah CV'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < questions.length; i++) ...[
            Text(
              '${i + 1}. ${questions[i].prompt}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final option in questions[i].options)
              InkWell(
                onTap: () => onSelectOption(i, option.track),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: answers[i] == option.track
                        ? AppColors.mintSoft
                        : AppColors.background,
                    borderRadius: BorderRadius.circular(14),
                    border: answers[i] == option.track
                        ? Border.all(color: AppColors.primary)
                        : null,
                  ),
                  child: Text(
                    option.label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: allAnswered ? onSubmit : null,
              child: const Text('Lihat Rekomendasi Bidang'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackRecommendationCard extends StatelessWidget {
  const _TrackRecommendationCard({
    required this.label,
    required this.badge,
    required this.badgeColor,
    required this.track,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String badge;
  final Color badgeColor;
  final CareerTrack track;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF3F8EE) : AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: selected
              ? Border.all(color: AppColors.primary, width: 1.5)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              track.fullName,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              track.summary,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
