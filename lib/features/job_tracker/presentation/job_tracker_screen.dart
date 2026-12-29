import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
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
  String? _scannedFileName;
  List<String> _scannedKeyRequirements = const <String>[];
  CareerTrack? _scannedTrack;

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
            hintText: 'Job requirements hasil scan AI (bisa diedit manual)...',
          ),
        ),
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
                  status: ApplicationStatus.waiting,
                  requirementsSummary: _reqController.text.trim().isEmpty
                      ? 'Lowongan temuan pengguna.'
                      : _reqController.text.trim(),
                  isFromAiRecommendation: _scannedFileName != null,
                ),
              );
              _companyController.clear();
              _positionController.clear();
              _reqController.clear();
              setState(() {
                _scannedFileName = null;
                _scannedKeyRequirements = const <String>[];
                _scannedTrack = null;
                _subTab = 2;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Lowongan & job requirements disimpan. Soal tes & wawancara kini menyesuaikan syarat ini.',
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
          InkWell(
            onTap: () => _showStatusPicker(context, app),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
              ),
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
          ),
          const SizedBox(height: 10),
        ],
      ],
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
