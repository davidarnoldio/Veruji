import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/veruji_logo_mark.dart';

/// Host global untuk motion **Brand Curtain Reveal**:
/// Lapisan warna brand VERUJI menutupi layar sesaat dari bawah ke atas,
/// menukar halaman di titik tengah (`onMidpoint`), lalu menyibak ke atas
/// untuk membuka halaman baru secara halus.
class BrandCurtainHost extends StatefulWidget {
  const BrandCurtainHost({
    super.key,
    required this.child,
  });

  final Widget child;

  static BrandCurtainHostState? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<BrandCurtainHostState>();
  }

  /// Memicu Brand Curtain Reveal dari mana saja di dalam aplikasi.
  static Future<void> reveal(
    BuildContext context, {
    required VoidCallback onMidpoint,
    String? subtitle,
    bool showCheckmark = false,
  }) async {
    final host = maybeOf(context);
    if (host == null || MediaQuery.of(context).disableAnimations) {
      onMidpoint();
      return;
    }
    await host.play(
      onMidpoint: onMidpoint,
      subtitle: subtitle,
      showCheckmark: showCheckmark,
    );
  }

  @override
  State<BrandCurtainHost> createState() => BrandCurtainHostState();
}

class BrandCurtainHostState extends State<BrandCurtainHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  VoidCallback? _pendingMidpoint;
  bool _midpointFired = false;
  bool _isVisible = false;
  String? _subtitle;
  bool _showCheckmark = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    )..addListener(_onTick);
  }

  void _onTick() {
    if (!_midpointFired && _controller.value >= 0.48) {
      _midpointFired = true;
      _pendingMidpoint?.call();
      _pendingMidpoint = null;
    }
  }

  Future<void> play({
    required VoidCallback onMidpoint,
    String? subtitle,
    bool showCheckmark = false,
  }) async {
    if (!mounted) return;
    if (MediaQuery.of(context).disableAnimations) {
      onMidpoint();
      return;
    }
    if (_controller.isAnimating) {
      _pendingMidpoint?.call();
      _pendingMidpoint = null;
      _controller.stop();
    }

    setState(() {
      _isVisible = true;
      _midpointFired = false;
      _pendingMidpoint = onMidpoint;
      _subtitle = subtitle;
      _showCheckmark = showCheckmark;
    });

    await _controller.forward(from: 0.0);
    if (!_midpointFired) {
      _midpointFired = true;
      _pendingMidpoint?.call();
      _pendingMidpoint = null;
    }
    if (mounted) {
      setState(() => _isVisible = false);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Hoist konten statis tirai di luar AnimatedBuilder agar tidak direkonstruksi
    // tiap frame (120Hz) dan cukup digeser oleh compositor GPU via RepaintBoundary.
    final curtainContent = _isVisible
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_showCheckmark)
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.check_rounded,
                    size: 36,
                    color: AppColors.primaryInk,
                  ),
                )
              else
                const VerujiLogoMark(
                  size: 72,
                  showContainer: true,
                ),
              const SizedBox(height: 16),
              Text(
                'VERUJI',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: AppColors.textPrimary,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "Built for What's Next",
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.2,
                  color: AppColors.primaryInk.withValues(alpha: 0.88),
                  decoration: TextDecoration.none,
                ),
              ),
              if (_subtitle != null && _subtitle!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _subtitle!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ],
          )
        : null;

    return Stack(
      children: [
        widget.child,
        if (_isVisible)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  child: curtainContent,
                  builder: (context, staticContent) {
                    final v = _controller.value;

                    // Phase 1 (0.00..0.36): tirai brand naik menutup layar (1.0 -> 0.0)
                    // Phase 2 (0.36..0.64): tahan lebih tenang agar tagline & status terbaca
                    // Phase 3 (0.64..1.00): tirai brand naik membuka halaman baru (0.0 -> -1.0)
                    final double dy;
                    if (v <= 0.36) {
                      final t = EditorialMotion.enterCurve.transform(v / 0.36);
                      dy = 1.0 - t;
                    } else if (v <= 0.64) {
                      dy = 0.0;
                    } else {
                      final t = EditorialMotion.enterCurve
                          .transform(((v - 0.64) / 0.36).clamp(0.0, 1.0));
                      dy = -t;
                    }

                    final double contentOpacity;
                    if (v < 0.16) {
                      contentOpacity = 0.0;
                    } else if (v <= 0.34) {
                      contentOpacity = ((v - 0.16) / 0.18).clamp(0.0, 1.0);
                    } else if (v <= 0.68) {
                      contentOpacity = 1.0;
                    } else {
                      contentOpacity =
                          (1.0 - ((v - 0.68) / 0.18)).clamp(0.0, 1.0);
                    }

                    return FractionalTranslation(
                      translation: Offset(0, dy),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFA9BF52),
                              Color(0xFFCDE07C),
                              Color(0xFFEAF5A1),
                            ],
                          ),
                        ),
                        child: Center(
                          child: FadeTransition(
                            opacity: AlwaysStoppedAnimation<double>(
                              contentOpacity,
                            ),
                            child: staticContent,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}
