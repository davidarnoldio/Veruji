import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Text(
                  'Lowongan dan Lamaran',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
              Padding(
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
              const Divider(),
              Expanded(
                child: switch (_subTab) {
                  0 => _buildRecommendationsTab(context),
                  1 => _buildAddManualTab(context),
                  _ => _buildHistoryTab(context, applications),
                },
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
                track == null
                    ? 'Belum ada rekomendasi lowongan'
                    : 'Rekomendasi ${track.fullName} belum tersedia',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                track == null
                    ? 'Tentukan bidang karier terlebih dahulu atau masukkan lowongan temuanmu secara manual.'
                    : 'Rekomendasi otomatis akan muncul setelah backend lowongan terhubung. Sementara ini, kamu bisa menambahkan lowongan targetmu sendiri.',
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
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        Text(
          'Masukkan lowongan temuan sendiri',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          'Catat lowongan yang ingin kamu tuju agar tetap terlacak dan tes kompetensi dapat menyesuaikan syaratnya.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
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
            hintText: 'Syarat lowongan atau ringkasan tangkapan layar...',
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
                  track: widget.appState.selectedTrack ?? CareerTrack.frontend,
                  appliedAtLabel: 'Hari ini',
                  status: ApplicationStatus.waiting,
                  requirementsSummary: _reqController.text.trim().isEmpty
                      ? 'Lowongan temuan pengguna.'
                      : _reqController.text.trim(),
                  isFromAiRecommendation: false,
                ),
              );
              _companyController.clear();
              _positionController.clear();
              _reqController.clear();
              setState(() => _subTab = 2);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Lowongan disimpan ke Riwayat Lamaran.'),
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
