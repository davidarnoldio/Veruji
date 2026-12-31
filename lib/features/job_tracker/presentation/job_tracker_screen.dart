import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/assessment/presentation/competency_prep_screen.dart';
import 'package:langkah_karier/features/home/presentation/daily_quest_screen.dart';
import 'package:langkah_karier/features/home/presentation/review_h1_screen.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Layar Lowongan dan Lamaran bersih tanpa lowongan atau riwayat dummy.
class JobTrackerScreen extends StatefulWidget {
  const JobTrackerScreen({
    super.key,
    required this.appState,
    required this.onStartCompetencyTest,
  });

  final AppState appState;
  final VoidCallback onStartCompetencyTest;

  @override
  State<JobTrackerScreen> createState() => _JobTrackerScreenState();
}

class _JobTrackerScreenState extends State<JobTrackerScreen> {
  int _subTab = 0; // 0: Rekomendasi, 1: Tambah Manual, 2: Riwayat

  final TextEditingController _companyController = TextEditingController();
  final TextEditingController _positionController = TextEditingController();
  final TextEditingController _reqController = TextEditingController();
  bool _isScanningJobPhoto = false;
  bool _isAnalyzingManualJob = false;
  String? _scannedFileName;
  List<String> _scannedKeyRequirements = const <String>[];
  CareerTrack? _scannedTrack;
  JobRequirementAnalysis? _manualJobAnalysis;
  DateTime? _selectedInterviewDate;

  Future<void> _analyzeManualRequirements() async {
    final reqText = _reqController.text.trim();
    if (reqText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan atau tempel kriteria lowongan terlebih dahulu.'),
        ),
      );
      return;
    }
    setState(() => _isAnalyzingManualJob = true);
    final analysis = await widget.appState.aiRepository.analyzeJobRequirements(
      companyName: _companyController.text.trim(),
      position: _positionController.text.trim(),
      track: _scannedTrack ??
          widget.appState.selectedTrack ??
          CareerTrack.frontend,
      requirementsText: reqText,
    );
    if (!mounted) return;
    setState(() {
      _isAnalyzingManualJob = false;
      if (analysis != null) {
        _manualJobAnalysis = analysis.copyWith(confirmed: true);
        _scannedTrack = analysis.track;
        if (_positionController.text.trim().isEmpty &&
            analysis.position.trim().isNotEmpty) {
          _positionController.text = analysis.position.trim();
        }
      }
    });
    if (analysis == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Layanan analisis AI sedang sibuk. Kriteria manual tetap bisa disimpan.',
          ),
        ),
      );
    }
  }

  Future<void> _pickInterviewDate({JobApplication? existing}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: existing?.interviewDate ??
          _selectedInterviewDate ??
          now.add(const Duration(days: 2)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    if (existing != null) {
      widget.appState.setApplicationInterviewDate(existing.id, picked);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Jadwal wawancara ${existing.companyName} diperbarui. Review H-1 otomatis menyesuaikan.',
          ),
        ),
      );
    } else {
      setState(() => _selectedInterviewDate = picked);
    }
  }

  Future<void> _pickAndScanJobPhoto() async {
    if (_isScanningJobPhoto) return;
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Pilih Foto / Screenshot Lowongan',
        type: FileType.image,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) return;

      setState(() {
        _isScanningJobPhoto = true;
        _scannedFileName = picked.name;
      });

      final ext = (picked.extension ?? 'jpg').toLowerCase();
      final mime = ext == 'png'
          ? 'image/png'
          : ext == 'webp'
              ? 'image/webp'
              : 'image/jpeg';

      final scanned =
          await widget.appState.aiRepository.scanJobRequirementImage(
        fileName: picked.name,
        mimeType: mime,
        bytes: bytes,
        fallbackTrack: widget.appState.selectedTrack ?? CareerTrack.frontend,
      );

      if (!mounted) return;
      setState(() {
        _isScanningJobPhoto = false;
        _companyController.text = scanned.companyName;
        _positionController.text = scanned.position;
        _reqController.text = scanned.requirementsSummary;
        _scannedKeyRequirements = scanned.keyRequirements;
        _scannedTrack = scanned.track;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isScanningJobPhoto = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal membaca foto lowongan. Coba pilih gambar lain.'),
        ),
      );
    }
  }

  @override
  void dispose() {
    _companyController.dispose();
    _positionController.dispose();
    _reqController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final applications = widget.appState.applications;

        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EditorialStaggerItem(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Text(
                    'Lowongan dan Lamaran',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
              ),
              EditorialStaggerItem(
                index: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      _SubTabButton(
                        label: 'Rekomendasi',
                        active: _subTab == 0,
                        onTap: () => setState(() => _subTab = 0),
                      ),
                      _SubTabButton(
                        label: 'Tambah Manual',
                        active: _subTab == 1,
                        onTap: () => setState(() => _subTab = 1),
                      ),
                      _SubTabButton(
                        label: 'Riwayat',
                        active: _subTab == 2,
                        onTap: () => setState(() => _subTab = 2),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.of(context).disableAnimations
                      ? Duration.zero
                      : EditorialMotion.tabDuration,
                  switchInCurve: EditorialMotion.enterCurve,
                  switchOutCurve: EditorialMotion.exitCurve,
                  transitionBuilder: (child, animation) {
                    if (MediaQuery.of(context).disableAnimations) return child;
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.025),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey('job_subtab_$_subTab'),
                    child: switch (_subTab) {
                      0 => _buildRecommendationsTab(context),
                      1 => _buildAddManualTab(context),
                      _ => _buildHistoryTab(context, applications),
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRecommendationsTab(BuildContext context) {
    final track = widget.appState.selectedTrack;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 116),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track == null
                    ? 'Belum ada rekomendasi lowongan'
                    : 'Rekomendasi ${track.fullName} belum tersedia',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                track == null
                    ? 'Tentukan bidang karier terlebih dahulu atau masukkan lowongan temuanmu secara manual.'
                    : 'Belum ada rekomendasi lowongan yang cocok saat ini. Kamu dapat menambahkan lowongan targetmu secara manual di tab Tambah Manual.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => setState(() => _subTab = 1),
                  child: const Text('Tambah Lowongan Manual'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAddManualTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 116),
      children: [
        Text(
          'Scan foto lowongan atau isi manual',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          'Unggah screenshot lowongan perusahaan yang ingin kamu lamar agar AI mengekstrak syaratnya — soal Tes Kompetensi dan 5 soal Wawancara Verbal otomatis menyesuaikan requirement tersebut.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.document_scanner_outlined,
                    size: 20,
                    color: AppColors.primaryInk,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI Scan Foto Job Requirements',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _scannedFileName != null
                    ? 'Terpindai: $_scannedFileName'
                    : 'Format JPG, PNG, atau WEBP (screenshot lowongan)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              VerujiGradientButton(
                label: _isScanningJobPhoto
                    ? 'Memindai Job Requirements...'
                    : 'Unggah Foto Lowongan (AI Scan)',
                icon: _isScanningJobPhoto
                    ? Icons.hourglass_top_rounded
                    : Icons.add_photo_alternate_outlined,
                onPressed: _isScanningJobPhoto ? null : _pickAndScanJobPhoto,
              ),
              if (_isScanningJobPhoto) ...[
                const SizedBox(height: 12),
                const Skeletonizer(
                  enabled: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Memindai nama perusahaan dan posisi lowongan...'),
                      SizedBox(height: 6),
                      Text('Mengekstrak daftar syarat teknis utama dari foto...'),
                    ],
                  ),
                ),
              ] else if (_scannedKeyRequirements.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Syarat Terdeteksi dari Foto:',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primaryInk,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _scannedKeyRequirements
                      .map(
                        (item) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.softGreen,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            item,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _companyController,
          decoration: const InputDecoration(hintText: 'Nama perusahaan'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _positionController,
          decoration: const InputDecoration(hintText: 'Posisi yang dilamar'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reqController,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText:
                'Tempel atau tulis kriteria lowongan kerja (bahasa, framework, tanggung jawab, kualifikasi)...',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    _isAnalyzingManualJob ? null : _analyzeManualRequirements,
                icon: Icon(
                  _isAnalyzingManualJob
                      ? Icons.hourglass_top_rounded
                      : Icons.auto_awesome_outlined,
                  size: 18,
                ),
                label: Text(
                  _isAnalyzingManualJob
                      ? 'Menganalisis...'
                      : 'Analisis Kriteria AI',
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _pickInterviewDate(),
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                _selectedInterviewDate == null
                    ? 'Jadwal'
                    : '${_selectedInterviewDate!.day}/${_selectedInterviewDate!.month}',
              ),
            ),
          ],
        ),
        if (_manualJobAnalysis != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.softGreen,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primary),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hasil Analisis AI (Terkonfirmasi)',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  _manualJobAnalysis!.summary,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_manualJobAnalysis!.coreTestTopics.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Kompetensi utama yang akan diuji: ${_manualJobAnalysis!.coreTestTopics.join(', ')}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              final company = _companyController.text.trim();
              final position = _positionController.text.trim();
              if (company.isEmpty || position.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Isi nama perusahaan dan posisi terlebih dahulu.',
                    ),
                  ),
                );
                return;
              }
              widget.appState.addApplication(
                JobApplication(
                  id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                  companyName: company,
                  position: position,
                  track: _scannedTrack ??
                      widget.appState.selectedTrack ??
                      CareerTrack.frontend,
                  appliedAtLabel: 'Hari ini',
                  status: _selectedInterviewDate != null
                      ? ApplicationStatus.interview
                      : ApplicationStatus.waiting,
                  requirementsSummary: _reqController.text.trim().isEmpty
                      ? 'Lowongan temuan pengguna.'
                      : _reqController.text.trim(),
                  isFromAiRecommendation: _scannedFileName != null,
                  interviewDate: _selectedInterviewDate,
                  jobAnalysis: _manualJobAnalysis,
                ),
              );
              _companyController.clear();
              _positionController.clear();
              _reqController.clear();
              setState(() {
                _scannedFileName = null;
                _scannedKeyRequirements = const <String>[];
                _scannedTrack = null;
                _manualJobAnalysis = null;
                _selectedInterviewDate = null;
                _subTab = 2;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Lowongan & job requirements disimpan. Soal Tes Kompeten & Wawancara kini menyesuaikan syarat ini.',
                  ),
                ),
              );
            },
            child: const Text('Simpan ke Riwayat'),
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab(
    BuildContext context,
    List<JobApplication> applications,
  ) {
    if (applications.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Belum ada lamaran tercatat',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Catat lamaran pertamamu untuk memantau status panggilan, wawancara, dan pengingat Review H-1.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => setState(() => _subTab = 1),
                    child: const Text('Tambah Lowongan'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Text(
          'Ketuk status untuk memperbarui tahap lamaran. Status Wawancara memunculkan pengingat Review H-1 di Beranda.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        for (final app in applications) ...[
          _buildApplicationCard(context, app),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildApplicationCard(BuildContext context, JobApplication app) {
    final dq = widget.appState.dailyQuestAvailabilityFor(applicationId: app.id);
    final h1Open = widget.appState.isH1ReviewAvailableFor(app);
    final canTakeCompetency = widget.appState.isFinalCompetencyUnlocked;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _showStatusPicker(context, app),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.position,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${app.companyName} · ${app.appliedAtLabel}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (app.interviewDate != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Jadwal wawancara: ${app.interviewDate!.day}/${app.interviewDate!.month}/${app.interviewDate!.year}',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: AppColors.primaryInk),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: app.status == ApplicationStatus.accepted ||
                            app.status == ApplicationStatus.interview
                        ? AppColors.mintSoft
                        : AppColors.background,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    app.status.label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: Text(
                  app.competencyPassed
                      ? 'Kompeten (${app.latestCompetencyScore?.toStringAsFixed(2) ?? "90+"})'
                      : (canTakeCompetency
                          ? 'Tes Kompeten'
                          : 'Tes Kompeten (${widget.appState.completedLevelCount}/6 Bab)'),
                ),
                onPressed: () {
                  if (!canTakeCompetency) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Selesaikan minimal 6 bab di Pusat Pembelajaran untuk membuka Tes Kompeten.',
                        ),
                      ),
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CompetencyPrepScreen(
                        appState: widget.appState,
                        levelNode: const LevelNode(
                          level: 6,
                          title: 'Tes Kompeten',
                          topicSummary: 'Kriteria Lowongan Kerja',
                          status: LevelStatus.unlocked,
                        ),
                        isFinalCompetencyExam: true,
                        customJobRequirements: app.requirementsSummary,
                        jobApplicationId: app.id,
                        companyName: app.companyName,
                        position: app.position,
                      ),
                    ),
                  );
                },
              ),
              ActionChip(
                label: Text(
                  app.competencyPassed
                      ? (app.interviewCompleted
                          ? 'Wawancara (Selesai)'
                          : 'Mulai Wawancara')
                      : 'Wawancara (Terkunci)',
                ),
                onPressed: () {
                  if (!app.competencyPassed) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Lulus Tes Kompeten (nilai minimal 90) untuk lowongan ini agar Wawancara terbuka.',
                        ),
                      ),
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Wawancara Verbal')),
                        body: InterviewScreen(
                          appState: widget.appState,
                          jobApplicationId: app.id,
                        ),
                      ),
                    ),
                  );
                },
              ),
              ActionChip(
                label: Text(
                  dq.isUnlocked
                      ? (dq.isCompletedToday
                          ? 'Daily Quest (Selesai)'
                          : 'Daily Quest (${dq.recommendedQuestionCount} Soal)')
                      : 'Daily Quest (Terkunci)',
                ),
                onPressed: () {
                  if (!dq.isUnlocked) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(dq.reason)),
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DailyQuestScreen(
                        appState: widget.appState,
                        applicationId: app.id,
                      ),
                    ),
                  );
                },
              ),
              if (h1Open)
                ActionChip(
                  label: const Text('Review H-1'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReviewH1Screen(
                          appState: widget.appState,
                          application: app,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showStatusPicker(
    BuildContext context,
    JobApplication application,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Perbarui status lamaran',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                for (final status in ApplicationStatus.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(status.label),
                    trailing: application.status == status
                        ? const Icon(Icons.check, color: AppColors.primary)
                        : null,
                    onTap: () {
                      widget.appState
                          .updateApplicationStatus(application.id, status);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('Atur / Ubah Jadwal Wawancara Perusahaan'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _pickInterviewDate(existing: application);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.delete_outline,
                    color: AppColors.danger,
                  ),
                  title: const Text(
                    'Hapus Lamaran',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: const Text('Hapus lamaran ini?'),
                        content: Text(
                          'Lamaran ${application.position} di ${application.companyName} akan dihapus dari riwayat.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dCtx).pop(false),
                            child: const Text('Batal'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(dCtx).pop(true),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.danger,
                            ),
                            child: const Text('Hapus'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      widget.appState.deleteApplication(application.id);
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SubTabButton extends StatelessWidget {
  const _SubTabButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? AppColors.primary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
