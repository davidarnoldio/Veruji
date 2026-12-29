import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';
import 'package:langkah_karier/core/widgets/veruji_stitch_widgets.dart';
import 'package:langkah_karier/features/auth/presentation/login_screen.dart';
import 'package:langkah_karier/features/auth/presentation/register_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Layar Selamat Datang sesuai desain Stitch (`07_selamat_datang`):
/// editorial warm-canvas, 3 pilar bernomor tanpa kartu berulang, dan tombol
/// primer gradien lime-horizon.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.appState,
    this.skipEntranceAnimation = false,
    this.revealProgress,
    this.logoTargetKey,
    this.ctaTargetKey,
  });

  final AppState appState;
  final bool skipEntranceAnimation;

  /// Progres (0.0..1.0) yang disinkronkan dari fase akhir `VerujiSplashScreen`
  /// agar judul, daftar 01/02/03, dan tombol sekunder muncul dengan fade stagger
  /// langsung di atas WelcomeScreen asli tanpa kedip atau pergeseran layout.
  final ValueListenable<double>? revealProgress;
  final GlobalKey? logoTargetKey;
  final GlobalKey? ctaTargetKey;

  double _window(double value, double start, double end) {
    if (value <= start) return 0.0;
    if (value >= end) return 1.0;
    return EditorialMotion.enterCurve
        .transform(((value - start) / (end - start)).clamp(0.0, 1.0));
  }

  Widget _maybeReveal({
    required int index,
    required double start,
    required double end,
    required Widget child,
    double slideY = 16.0,
  }) {
    final listenable = revealProgress;
    if (listenable != null) {
      return ValueListenableBuilder<double>(
        valueListenable: listenable,
        child: child,
        builder: (context, v, staticChild) {
          if (MediaQuery.of(context).disableAnimations) {
            return staticChild!;
          }
          final t = _window(v, start, end);
          return FadeTransition(
            opacity: AlwaysStoppedAnimation<double>(t),
            child: Transform.translate(
              offset: Offset(0, (1.0 - t) * slideY),
              child: staticChild,
            ),
          );
        },
      );
    }
    if (skipEntranceAnimation) return child;
    return EditorialStaggerItem(index: index, child: child);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _EditorialGeometryPainter(),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    key: const ValueKey('welcome_brand_header'),
                    children: [
                      KeyedSubtree(
                        key: logoTargetKey,
                        child: const VerujiLogoMark(
                          key: ValueKey('welcome_logo_mark'),
                          size: 40,
                          showContainer: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _maybeReveal(
                        index: 0,
                        start: 0.14,
                        end: 0.44,
                        slideY: 6.0,
                        child: Text(
                          'VERUJI',
                          style: AppTypography.brandWordmark(fontSize: 20),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(flex: 2),
                  _maybeReveal(
                    index: 1,
                    start: 0.0,
                    end: 0.40,
                    slideY: 20.0,
                    child: Text(
                      'Kenali potensi, asah kompetensi, dan siap melangkah.',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 34,
                        fontWeight: FontWeight.w600,
                        height: 40 / 34,
                        letterSpacing: -0.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: AppColors.border, width: 1),
                        bottom: BorderSide(color: AppColors.border, width: 1),
                      ),
                    ),
                    child: Column(
                      children: [
                        _maybeReveal(
                          index: 2,
                          start: 0.22,
                          end: 0.58,
                          child: const _JourneyPillarRow(
                            number: '01',
                            title: 'Pemetaan Arah & CV',
                            subtitle: 'Temukan bidang TI yang paling selaras.',
                            showTopBorder: false,
                          ),
                        ),
                        _maybeReveal(
                          index: 3,
                          start: 0.38,
                          end: 0.74,
                          child: const _JourneyPillarRow(
                            number: '02',
                            title: 'Belajar & Daily Quest',
                            subtitle: 'Latihan bertahap setiap hari.',
                            showTopBorder: true,
                          ),
                        ),
                        _maybeReveal(
                          index: 4,
                          start: 0.54,
                          end: 0.90,
                          child: const _JourneyPillarRow(
                            number: '03',
                            title: 'Uji Kompetensi & Wawancara',
                            subtitle:
                                'Evaluasi kesiapan nyata untuk lowongan pilihan.',
                            showTopBorder: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(flex: 2),
                  KeyedSubtree(
                    key: ctaTargetKey,
                    child: VerujiGradientButton(
                      label: 'Mulai Perjalanan Baru',
                      onPressed: () {
                        Navigator.of(context).push(
                          AuthPageTransition<void>(
                            builder: (_) =>
                                RegisterScreen(appState: appState),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  _maybeReveal(
                    index: 6,
                    start: 0.62,
                    end: 1.0,
                    slideY: 14.0,
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            AuthPageTransition<void>(
                              builder: (_) => LoginScreen(appState: appState),
                            ),
                          );
                        },
                        child: const Text('Sudah Punya Akun? Masuk'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _JourneyPillarRow extends StatelessWidget {
  const _JourneyPillarRow({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.showTopBorder,
  });

  final String number;
  final String title;
  final String subtitle;
  final bool showTopBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: showTopBorder
          ? const BoxDecoration(
              border: Border(
                top: BorderSide(color: AppColors.border, width: 1),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              number,
              style: AppTypography.pillarNumber(),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialGeometryPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final blobPaint = Paint()
      ..color = AppColors.surfaceSubtle.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.08),
      size.width * 0.30,
      blobPaint,
    );

    final arcPath = Path()
      ..moveTo(size.width * 0.54, size.height * 0.18)
      ..quadraticBezierTo(
        size.width * 0.74,
        size.height * 0.07,
        size.width * 1.04,
        size.height * 0.08,
      );

    final arcPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(arcPath, arcPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
