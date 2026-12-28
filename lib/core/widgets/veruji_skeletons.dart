import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Skeleton loading untuk Layar Tes & Tes Bab saat AI sedang menyusun soal.
class AssessmentQuestionSkeleton extends StatelessWidget {
  const AssessmentQuestionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      effect: const ShimmerEffect(
        baseColor: AppColors.surface,
        highlightColor: AppColors.navActivePill,
        duration: Duration(milliseconds: 1200),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        children: [
          const Text(
            'Lengkapi sintaks · Sedang · Topik Soal',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          const Text(
            'Menyusun pertanyaan adaptif sesuai materi modul dan tingkat kesulitan Anda saat ini.',
            style: TextStyle(fontSize: 18, height: 1.45),
          ),
          const SizedBox(height: 22),
          Container(
            height: 150,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Petunjuk pengerjaan soal akan tampil di sini.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 28),
          Container(
            height: 50,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ),
    );
  }
}

/// Skeleton loading untuk hasil analisis CV saat berkas PDF/JPG sedang dibaca AI.
class CvRecommendationSkeleton extends StatelessWidget {
  const CvRecommendationSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      effect: const ShimmerEffect(
        baseColor: AppColors.surface,
        highlightColor: AppColors.navActivePill,
        duration: Duration(milliseconds: 1200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Analisis CV AI · Berkas.pdf'),
          const SizedBox(height: 6),
          Text(
            'Pilih satu bidang belajar',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Membaca pendidikan, proyek, dan keterampilan pada berkas CV yang Anda unggah.',
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bidang Utama'),
                SizedBox(height: 8),
                Text('Frontend Development', style: TextStyle(fontSize: 18)),
                SizedBox(height: 6),
                Text('Menyelaraskan keterampilan utama dari CV Anda.'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bidang Alternatif'),
                SizedBox(height: 8),
                Text('Desain UI/UX', style: TextStyle(fontSize: 18)),
                SizedBox(height: 6),
                Text('Opsi jalur alternatif berdasarkan profil Anda.'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Skeleton loading untuk 4 aspek penilaian Wawancara Verbal AI.
class InterviewEvaluationSkeleton extends StatelessWidget {
  const InterviewEvaluationSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      effect: const ShimmerEffect(
        baseColor: AppColors.surface,
        highlightColor: AppColors.navActivePill,
        duration: Duration(milliseconds: 1200),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Isi jawaban · 88/100'),
            SizedBox(height: 12),
            Text('Kelancaran · 86/100'),
            SizedBox(height: 12),
            Text('Kepercayaan diri · 85/100'),
            SizedBox(height: 12),
            Text('Fokus pandangan ke kamera · 90/100'),
            SizedBox(height: 16),
            Text('Menyusun umpan balik konstruktif berdasarkan transkrip Anda.'),
          ],
        ),
      ),
    );
  }
}
