import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_skeletons.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar Penilaian Karier & Analisis CV sesuai detail Stitch
/// (`node_16454906287458172091`):
/// - Zona unggah CV dengan border putus-putus + `file_picker` asli (PDF/JPG ≤ 5 MB)
/// - Banner galat dengan aksi cepat Coba Lagi & Pilih Bidang Manual
/// - Alur "Belum punya pengalaman IT?" (Tes Minat & Bakat berbasis ESAI 2 soal + Pilih Manual)
/// - Bottom sheet "Kendala Unggah & Analisis CV"
/// - Rekomendasi Bidang Utama & Alternatif + Konfirmasi Langkah 2 dari 2
/// - Panel lipat "Aturan pergantian bidang belajar"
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
  static const int _maxFileSizeBytes = 5 * 1024 * 1024; // 5 MB

  bool _isAnalyzingCv = false;
  bool _showNoItSection = false;
  bool _showEssayAptitude = false;
  bool _showManualList = false;
  bool _ruleExpanded = false;
  bool _fieldConfirmedBanner = false;

  String? _errorTitle;
  String? _errorDesc;
  String? _essayError;

  final TextEditingController _essayQ1Controller = TextEditingController();
  final TextEditingController _essayQ2Controller = TextEditingController();

  @override
  void dispose() {
    _essayQ1Controller.dispose();
    _essayQ2Controller.dispose();
    super.dispose();
  }

  Future<void> _pickAndAnalyzeCv() async {
    if (_isAnalyzingCv) return;
    setState(() {
      _errorTitle = null;
      _errorDesc = null;
      _fieldConfirmedBanner = false;
    });

    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Pilih Berkas CV (PDF atau JPG)',
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );

      if (picked == null) return;
      final ext = (picked.extension ?? '').toLowerCase();
      if (!{'pdf', 'jpg', 'jpeg', 'png'}.contains(ext)) {
        setState(() {
          _errorTitle = 'Format berkas tidak didukung';
          _errorDesc = 'Unggah CV dalam format PDF atau JPG.';
        });
        return;
      }

      final fileSize = await picked.length();
      if (fileSize != null && fileSize > _maxFileSizeBytes) {
        setState(() {
          _errorTitle = 'Ukuran berkas melebihi 5 MB';
          _errorDesc = 'Kompres berkas CV Anda hingga maksimal 5 MB lalu coba lagi.';
        });
        return;
      }

      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        setState(() {
          _errorTitle = 'Gagal membaca isi dokumen';
          _errorDesc = 'Berkas tampak kosong atau rusak. Coba pilih berkas lain.';
        });
        return;
      }
      if (bytes.length > _maxFileSizeBytes) {
        setState(() {
          _errorTitle = 'Ukuran berkas melebihi 5 MB';
          _errorDesc = 'Kompres berkas CV Anda hingga maksimal 5 MB lalu coba lagi.';
        });
        return;
      }

      setState(() {
        _isAnalyzingCv = true;
        _showNoItSection = false;
        _showEssayAptitude = false;
        _showManualList = false;
      });

      final mimeType = _mimeTypeForExtension(ext);
      final recommendation = await widget.appState.aiRepository.analyzeCvFile(
        fileName: picked.name,
        mimeType: mimeType,
        bytes: bytes,
      );

      if (!mounted) return;
      widget.appState.saveCareerRecommendation(
        recommendation,
        cvFileName: picked.name,
      );
      if (widget.appState.selectedTrack == null &&
          !widget.appState.isTrackLocked) {
        widget.appState.selectTrack(recommendation.primaryTrack);
      }
      setState(() => _isAnalyzingCv = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isAnalyzingCv = false;
        _errorTitle = 'Gagal memproses CV';
        _errorDesc =
            'Periksa format berkas dan izin penyimpanan perangkat lalu coba lagi.';
      });
    }
  }

  String _mimeTypeForExtension(String ext) {
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => 'application/pdf',
    };
  }

  void _submitEssayAptitude() {
    final q1 = _essayQ1Controller.text.trim();
    final q2 = _essayQ2Controller.text.trim();
    if (q1.length < 8 || q2.length < 8) {
      setState(() {
        _essayError = 'Lengkapi kedua jawaban esai terlebih dahulu.';
      });
      return;
    }

    final combined = '$q1 $q2'.toLowerCase();
    CareerTrack primary = CareerTrack.frontend;
    CareerTrack alternative = CareerTrack.uiux;
    var skills = const ['Minat Antarmuka Web', 'Struktur Masalah'];

    if (combined.contains('api') ||
        combined.contains('server') ||
        combined.contains('database') ||
        combined.contains('data') ||
        combined.contains('backend')) {
      primary = CareerTrack.backend;
      alternative = CareerTrack.frontend;
      skills = const ['Logika Sistem', 'Pengolahan Data'];
    } else if (combined.contains('android') ||
        combined.contains('ios') ||
        combined.contains('flutter') ||
        combined.contains('aplikasi hp') ||
        combined.contains('mobile')) {
      primary = CareerTrack.mobile;
      alternative = CareerTrack.frontend;
      skills = const ['Pengembangan Mobile', 'Alur Pengguna'];
    } else if (combined.contains('desain') ||
        combined.contains('figma') ||
        combined.contains('warna') ||
        combined.contains('ux') ||
        combined.contains('riset') ||
        combined.contains('prototipe')) {
      primary = CareerTrack.uiux;
      alternative = CareerTrack.frontend;
      skills = const ['Riset Pengguna', 'Tata Letak & Prototipe'];
    }

    final rec = CareerRecommendation(
      sourceLabel: 'Rekomendasi dari Tes Minat & Bakat (Esai)',
      primaryTrack: primary,
      alternativeTrack: alternative,
      summary:
          'Berdasarkan jawaban esai Anda, ${primary.fullName} menjadi jalur utama dengan ${alternative.fullName} sebagai alternatif selaras.',
      detectedSkills: skills,
    );

    widget.appState.saveCareerRecommendation(rec);
    if (!widget.appState.isTrackLocked) {
      widget.appState.selectTrack(primary);
    }

    setState(() {
      _essayError = null;
      _showNoItSection = false;
      _showEssayAptitude = false;
      _showManualList = false;
    });
  }

  Future<void> _showLockConfirmationSheet(CareerTrack track) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Konfirmasi Langkah 2 dari 2',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primaryInk,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Kunci Bidang Belajar?',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                Text(
                  'Anda memilih ${track.fullName}. Bidang ini hanya dapat diganti saat progres belajar masih 0% atau sudah 100% selesai.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('Pilih Ulang'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: VerujiGradientButton(
                        label: 'Kunci Bidang',
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed == true && mounted) {
      if (!widget.appState.isTrackLocked) {
        widget.appState.selectTrack(track);
      }
      setState(() => _fieldConfirmedBanner = true);
    }
  }

  Future<void> _showTroubleshootSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final cases = <(String, String, String, bool)>[
          (
            'Format berkas tidak didukung (bukan PDF/JPG)',
            'Format berkas tidak didukung',
            'Konversi CV Anda ke format PDF atau JPG lalu unggah ulang.',
            false,
          ),
          (
            'Ukuran berkas melebihi batas 5 MB',
            'Ukuran berkas melebihi 5 MB',
            'Kompres PDF atau gambar CV hingga di bawah 5 MB agar dapat diproses.',
            false,
          ),
          (
            'Unggah gagal karena koneksi terputus',
            'Koneksi terputus saat mengunggah',
            'Pastikan jaringan stabil lalu ketuk Coba Lagi atau pilih bidang secara manual.',
            false,
          ),
          (
            'Analisis CV gagal membaca isi dokumen',
            'Dokumen CV sulit terbaca',
            'Gunakan PDF berbasis teks atau foto CV yang terang dan tajam, atau ikuti Tes Minat & Bakat.',
            false,
          ),
          (
            'Informasi CV kurang lengkap / tanpa pengalaman IT',
            'Pengalaman IT belum terdeteksi',
            'Gunakan Tes Minat & Bakat berbasis esai atau pilih bidang karier IT secara manual.',
            true,
          ),
        ];

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Kendala Unggah & Analisis CV',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final item in cases) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        setState(() {
                          if (item.$4) {
                            _errorTitle = null;
                            _errorDesc = null;
                            _showNoItSection = true;
                          } else {
                            _errorTitle = item.$2;
                            _errorDesc = item.$3;
                          }
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      child: Text(
                        item.$1,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _selectTrack(CareerTrack track) {
    if (widget.appState.isTrackLocked) {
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final recommendation = widget.appState.latestRecommendation;
        final selectedTrack = widget.appState.selectedTrack;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            centerTitle: true,
            title: Text(
              'Penilaian Karier',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                  ),
            ),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              children: buildEditorialStaggerChildren([
                // 1. Single CV Upload Zone
                Text(
                  'Temukan arah karier IT Anda.',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Unggah satu CV untuk memetakan pendidikan, pengalaman, dan keterampilan Anda.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 18),

                _DashedBorderContainer(
                  color: AppColors.textMuted,
                  radius: 12,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.upload_file_outlined,
                                  size: 20,
                                  color: AppColors.primaryInk,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Unggah CV',
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            Flexible(
                              child: Text(
                                widget.appState.uploadedCvName ??
                                    'PDF atau JPG · Maks. 5 MB',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        VerujiGradientButton(
                          label: _isAnalyzingCv
                              ? 'Menganalisis CV...'
                              : 'Pilih Berkas CV',
                          icon: _isAnalyzingCv
                              ? Icons.hourglass_top_rounded
                              : Icons.attach_file_rounded,
                          onPressed: _isAnalyzingCv ? null : _pickAndAnalyzeCv,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _showNoItSection = true;
                                  _errorTitle = null;
                                  _errorDesc = null;
                                });
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                              ),
                              child: const Text(
                                'Belum punya pengalaman IT?',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: _showTroubleshootSheet,
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                              ),
                              child: const Text(
                                'Kendala unggah?',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // Error Banner
                if (_errorTitle != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 20,
                              color: AppColors.onDangerContainer,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _errorTitle!,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: AppColors.onDangerContainer,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                  if (_errorDesc != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _errorDesc!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: AppColors.onDangerContainer,
                                          ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(left: 30),
                          child: Wrap(
                            spacing: 16,
                            children: [
                              InkWell(
                                onTap: _pickAndAnalyzeCv,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Text(
                                    'Coba Lagi',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: AppColors.onDangerContainer,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.underline,
                                        ),
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _errorTitle = null;
                                    _errorDesc = null;
                                    _showNoItSection = true;
                                    _showManualList = true;
                                  });
                                },
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Text(
                                    'Pilih Bidang Manual',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: AppColors.onDangerContainer,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.underline,
                                        ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Loading State
                if (_isAnalyzingCv) ...[
                  const SizedBox(height: 24),
                  const CvRecommendationSkeleton(),
                ],

                // Result B: No IT Experience -> Essay Aptitude Test or Manual Pick
                if (!_isAnalyzingCv && _showNoItSection) ...[
                  const SizedBox(height: 28),
                  Text(
                    'Belum Punya Pengalaman IT',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: AppColors.primaryInk,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pengalaman IT belum terdeteksi',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih tes minat dan bakat berbasis esai atau tentukan bidang karier IT secara manual:',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  VerujiGradientButton(
                    label: 'Ikuti Tes Minat dan Bakat (Esai)',
                    onPressed: () {
                      setState(() {
                        _showEssayAptitude = true;
                        _showManualList = false;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _showManualList = true;
                          _showEssayAptitude = false;
                        });
                      },
                      child: const Text('Pilih Bidang Karier IT Manual'),
                    ),
                  ),

                  // Inline Essay Interest & Aptitude Test (2 questions, NO multiple choice)
                  if (_showEssayAptitude) ...[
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
                          Text(
                            'Tes Minat dan Bakat · Esai',
                            style:
                                Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: AppColors.primaryInk,
                                    ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Jawab dua pertanyaan singkat berikut untuk memetakan bidang IT yang paling sesuai.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            '1. Aktivitas atau produk digital apa yang paling menarik bagi Anda?',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _essayQ1Controller,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              hintText:
                                  'Contoh: Saya suka merapikan tampilan halaman web agar mudah dibaca...',
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            '2. Saat menghadapi masalah baru, cara kerja apa yang paling nyaman bagi Anda?',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _essayQ2Controller,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              hintText:
                                  'Contoh: Saya terbiasa memecah masalah menjadi langkah kecil...',
                            ),
                          ),
                          if (_essayError != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.dangerSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _essayError!,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: AppColors.onDangerContainer,
                                    ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          VerujiGradientButton(
                            label: 'Lihat Rekomendasi Bidang',
                            onPressed: _submitEssayAptitude,
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Manual Field Selection (Editorial Hairline List)
                  if (_showManualList) ...[
                    const SizedBox(height: 16),
                    Container(
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: AppColors.border),
                          bottom: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0;
                              i < CareerTrack.values.length;
                              i++) ...[
                            if (i > 0) const Divider(),
                            InkWell(
                              onTap: () {
                                _selectTrack(CareerTrack.values[i]);
                                _showLockConfirmationSheet(
                                  CareerTrack.values[i],
                                );
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        CareerTrack.values[i].fullName,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: AppColors.textSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],

                // Result A: Detailed CV Field Summary + Two Options (Main & Alternative Field)
                if (!_isAnalyzingCv &&
                    !_showNoItSection &&
                    recommendation != null) ...[
                  const SizedBox(height: 28),
                  Text(
                    recommendation.sourceLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: AppColors.primaryInk,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ringkasan Hasil Scan CV',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _CvDetailedSummaryCard(recommendation: recommendation),
                  const SizedBox(height: 22),
                  Text(
                    'Pilih satu bidang belajar',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    recommendation.summary,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  _TrackRecommendationCard(
                    label: 'Bidang Utama',
                    badge:
                        'Kecocokan ${recommendation.primaryMatchPercent}%',
                    isPrimaryOption: true,
                    track: recommendation.primaryTrack,
                    selected: selectedTrack == recommendation.primaryTrack,
                    onTap: () => _selectTrack(recommendation.primaryTrack),
                  ),
                  const SizedBox(height: 10),
                  _TrackRecommendationCard(
                    label: 'Bidang Alternatif',
                    badge:
                        'Alternatif ${recommendation.alternativeMatchPercent}%',
                    isPrimaryOption: false,
                    track: recommendation.alternativeTrack,
                    selected: selectedTrack == recommendation.alternativeTrack,
                    onTap: () => _selectTrack(recommendation.alternativeTrack),
                  ),
                  const SizedBox(height: 16),
                  VerujiGradientButton(
                    label: 'Lanjut Konfirmasi Bidang',
                    onPressed: selectedTrack == null
                        ? null
                        : () => _showLockConfirmationSheet(selectedTrack),
                  ),
                ],

                // Progressive Disclosure Rule Notice (<details>)
                const SizedBox(height: 28),
                Container(
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: AppColors.border),
                    ),
                  ),
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () =>
                            setState(() => _ruleExpanded = !_ruleExpanded),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Aturan pergantian bidang belajar',
                                  style:
                                      Theme.of(context).textTheme.labelMedium,
                                ),
                              ),
                              Icon(
                                _ruleExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 20,
                                color: AppColors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_ruleExpanded)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Bidang belajar hanya dapat diganti saat progres masih 0% atau setelah mencapai 100%. Selama modul berjalan, bidang terkunci hingga selesai.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),

                // Confirmation Feedback Banner
                if (_fieldConfirmedBanner && selectedTrack != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Bidang ${selectedTrack.fullName} dipilih.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(
                            'Lanjut ke Beranda',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: AppColors.primaryInk,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _CvDetailedSummaryCard extends StatelessWidget {
  const _CvDetailedSummaryCard({required this.recommendation});

  final CareerRecommendation recommendation;

  @override
  Widget build(BuildContext context) {
    final fieldSummary = recommendation.detectedFieldSummary ??
        'CV Anda mengarah pada bidang ${recommendation.primaryTrack.fullName} dengan alternatif ${recommendation.alternativeTrack.fullName}.';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Ringkasan Bidang Terdeteksi di CV
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: AppColors.primaryInk,
              ),
              const SizedBox(width: 6),
              Text(
                'Ringkasan Bidang di CV',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.primaryInk,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            fieldSummary,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textPrimary,
                ),
          ),

          if (recommendation.educationSummary != null ||
              recommendation.experienceSummary != null) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(),
            ),
            if (recommendation.educationSummary != null)
              _SummaryMetaRow(
                icon: Icons.school_outlined,
                label: 'Pendidikan',
                value: recommendation.educationSummary!,
              ),
            if (recommendation.educationSummary != null &&
                recommendation.experienceSummary != null)
              const SizedBox(height: 10),
            if (recommendation.experienceSummary != null)
              _SummaryMetaRow(
                icon: Icons.work_outline_rounded,
                label: 'Pengalaman & Proyek',
                value: recommendation.experienceSummary!,
              ),
          ],

          if (recommendation.detectedSkills.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(),
            ),
            Text(
              'Keterampilan Terdeteksi',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: recommendation.detectedSkills
                  .map(
                    (skill) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        skill,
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

          if (recommendation.strengths.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(),
            ),
            Text(
              'Keunggulan Utama',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.primaryInk,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 6),
            for (final item in recommendation.strengths)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_circle_outline_rounded,
                        size: 15,
                        color: AppColors.primaryInk,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        item,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
          ],

          if (recommendation.improvementAreas.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Area yang Perlu Diperkuat',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 6),
            for (final item in recommendation.improvementAreas)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.trending_up_rounded,
                        size: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        item,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SummaryMetaRow extends StatelessWidget {
  const _SummaryMetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: AppColors.primaryInk),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrackRecommendationCard extends StatelessWidget {
  const _TrackRecommendationCard({
    required this.label,
    required this.badge,
    required this.isPrimaryOption,
    required this.track,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String badge;
  final bool isPrimaryOption;
  final CareerTrack track;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? AppColors.surfaceSubtle : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: isPrimaryOption
                            ? AppColors.primaryInk
                            : AppColors.textSecondary,
                      ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isPrimaryOption
                        ? AppColors.surface
                        : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: isPrimaryOption
                        ? Border.all(color: AppColors.border)
                        : null,
                  ),
                  child: Text(
                    badge,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: isPrimaryOption
                              ? AppColors.primaryInk
                              : AppColors.textSecondary,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              track.fullName,
              style: Theme.of(context).textTheme.titleMedium,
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

/// Border putus-putus (`border-dashed`) khas zona unggah CV di Stitch.
class _DashedBorderContainer extends StatelessWidget {
  const _DashedBorderContainer({
    required this.child,
    required this.color,
    required this.radius,
  });

  final Widget child;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _DashedRectPainter(color: color, radius: radius),
      child: child,
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  const _DashedRectPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    const dashLen = 6.0;
    const gapLen = 4.5;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
