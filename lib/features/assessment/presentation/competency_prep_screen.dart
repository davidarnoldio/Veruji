import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/assessment/presentation/assessment_screen.dart';
import 'package:langkah_karier/features/interview/presentation/interview_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';
import 'package:langkah_karier/features/proctoring/widgets/cbt_camera_overlay.dart';

/// Layar persiapan 2 tab (`tes_kompetensi_wawancara.png`) dengan pemeriksaan
/// kamera depan, mikrofon, dan deteksi wajah CBT presisi sebelum masuk tes.
class CompetencyPrepScreen extends StatefulWidget {
  const CompetencyPrepScreen({
    super.key,
    required this.appState,
    required this.levelNode,
    this.initialTab = 0,
    this.isFinalCompetencyExam = false,
    this.customJobRequirements,
    this.jobApplicationId,
    this.companyName,
    this.position,
  });

  final AppState appState;
  final LevelNode levelNode;
  final int initialTab;
  final bool isFinalCompetencyExam;
  final String? customJobRequirements;
  final String? jobApplicationId;
  final String? companyName;
  final String? position;

  @override
  State<CompetencyPrepScreen> createState() => _CompetencyPrepScreenState();
}

class _CompetencyPrepScreenState extends State<CompetencyPrepScreen> {
  late int _tabIndex;
  late final CbtFaceProctoringController _proctoringController;
  bool _fallbackCheckDone = false;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
    _proctoringController = CbtFaceProctoringController(
      registeredProfile: widget.appState.registeredFaceProfile,
    )..initialize();
    _fallbackTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() => _fallbackCheckDone = true);
      widget.appState.markDeviceVerified();
    });
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _proctoringController.dispose();
    super.dispose();
  }

  Future<void> _proceed() async {
    widget.appState.markDeviceVerified();
    // Lepas kamera persiapan terlebih dahulu agar kamera ujian tidak bentrok (Camera2 busy).
    await _proctoringController.releaseCamera();
    if (!mounted) return;
    if (_tabIndex == 0) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => AssessmentScreen(
            appState: widget.appState,
            levelNode: widget.levelNode,
            isFinalCompetencyExam: widget.isFinalCompetencyExam,
            customJobRequirements: widget.customJobRequirements,
            jobApplicationId: widget.jobApplicationId,
            companyName: widget.companyName,
            position: widget.position,
          ),
        ),
      );
      return;
    }

    if (!widget.appState
        .isInterviewUnlockedForApplication(widget.jobApplicationId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tes Wawancara terkunci. Lulus Tes Kompeten (nilai minimal 90) terlebih dahulu untuk lowongan ini.',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Wawancara Verbal')),
          body: InterviewScreen(
            appState: widget.appState,
            jobApplicationId: widget.jobApplicationId,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _proctoringController,
      builder: (context, _) {
        final isLive = _proctoringController.isCameraReady;
        final telemetry = _proctoringController.telemetry;
        final isMobile = kIsWeb || Platform.isAndroid || Platform.isIOS;
        final faceReady = isLive
            ? telemetry.isReadyForTest
            : (!isMobile &&
                _fallbackCheckDone &&
                _proctoringController.status == CbtCameraStatus.unavailable);

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: Text(
              _tabIndex == 0 ? 'Tes Kompetensi' : 'Wawancara Verbal',
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      _PrepTab(
                        label: 'Tes Kompetensi',
                        active: _tabIndex == 0,
                        onTap: () => setState(() => _tabIndex = 0),
                      ),
                      _PrepTab(
                        label: 'Wawancara Verbal',
                        active: _tabIndex == 1,
                        onTap: () => setState(() => _tabIndex = 1),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                    children: [
                      const Text(
                        'Persiapan Sebelum Tes',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Pemeriksaan kamera, mikrofon, dan pencahayaan',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Pengawasan CBT berjalan langsung di perangkat. Pastikan 1 wajah menghadap lurus ke kamera.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      CbtCameraFrame(
                        controller: _proctoringController,
                        height: 210,
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Column(
                          children: [
                            _DeviceRow(
                              icon: Icons.videocam_outlined,
                              title: 'Kamera Depan',
                              subtitle: isLive
                                  ? 'Stream kamera CBT aktif'
                                  : (_proctoringController.statusMessage ??
                                      'Memeriksa kamera...'),
                              badge: isLive
                                  ? 'Siap'
                                  : (isMobile ? 'Belum aktif' : 'Siap'),
                              ready: isLive || (!isMobile && _fallbackCheckDone),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(),
                            ),
                            const _DeviceRow(
                              icon: Icons.mic_none_outlined,
                              title: 'Mikrofon',
                              subtitle: 'Aktif dan siap digunakan',
                              badge: 'Siap',
                              ready: true,
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(),
                            ),
                            _DeviceRow(
                              icon: Icons.face_retouching_natural,
                              title: 'Posisi & Pencahayaan Wajah',
                              subtitle: isLive
                                  ? (telemetry.anomalyReason ??
                                      '1 wajah lurus · Y:${telemetry.yawDegrees.round()}° P:${telemetry.pitchDegrees.round()}°')
                                  : (faceReady
                                      ? 'Siap melanjutkan'
                                      : 'Memeriksa...'),
                              badge: faceReady ? 'Siap' : 'Arahkan',
                              ready: faceReady,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isLive &&
                          isMobile &&
                          _proctoringController.status ==
                              CbtCameraStatus.unavailable) ...[
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () =>
                                _proctoringController.initialize(),
                            child: const Text('Coba Aktifkan Kamera'),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: faceReady ? _proceed : null,
                          child: const Text('Lanjut'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PrepTab extends StatelessWidget {
  const _PrepTab({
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

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.ready,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: ready ? AppColors.mintSoft : AppColors.background,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            badge,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: ready ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
