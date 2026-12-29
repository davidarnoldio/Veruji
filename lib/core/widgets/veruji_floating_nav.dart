import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/core/performance/veruji_performance_manager.dart';

/// Floating translucent capsule bottom navigation bar sesuai desain Stitch:
/// kaca buram (`bg-surface/75 backdrop-blur-xl`), border `#E2E3DC`,
/// bayangan halus, dan pill aktif `#DCE8B5` dengan tinta charcoal `#20251E`.
class VerujiFloatingNavBar extends StatelessWidget {
  const VerujiFloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const List<_NavItemData> _items = [
    _NavItemData(
      label: 'Beranda',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    _NavItemData(
      label: 'Belajar',
      icon: Icons.menu_book_outlined,
      activeIcon: Icons.menu_book_rounded,
    ),
    _NavItemData(
      label: 'Lowongan',
      icon: Icons.work_outline_rounded,
      activeIcon: Icons.work_rounded,
    ),
    _NavItemData(
      label: 'Progres',
      icon: Icons.trending_up_rounded,
      activeIcon: Icons.trending_up_rounded,
    ),
    _NavItemData(
      label: 'Profil',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
    ),
  ];

  static const Duration _indicatorDuration = Duration(milliseconds: 280);
  static const Curve _indicatorCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final blurSigma = VerujiPerformanceManager.instance.backdropBlurSigma;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final animDuration = reduceMotion ? Duration.zero : _indicatorDuration;
    final clampedIndex = selectedIndex.clamp(0, _items.length - 1);
    final alignX = _items.length <= 1
        ? 0.0
        : -1.0 + (2.0 * clampedIndex / (_items.length - 1));

    final capsule = Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: blurSigma > 0 ? 0.82 : 0.96),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: SizedBox(
        height: 50,
        child: Stack(
          children: [
            // Indikator pil aktif yang meluncur mulus tersinkronisasi (280ms)
            // dengan transisi Fade Through konten sementara bar tetap diam.
            Positioned.fill(
              child: AnimatedAlign(
                duration: animDuration,
                curve: _indicatorCurve,
                alignment: Alignment(alignX, 0),
                child: FractionallySizedBox(
                  widthFactor: 1 / _items.length,
                  heightFactor: 1.0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.softGreen,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: List.generate(_items.length, (index) {
                final item = _items[index];
                final isSelected = index == clampedIndex;
                return Expanded(
                  child: InkWell(
                    onTap: () => onSelect(index),
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 50,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isSelected ? item.activeIcon : item.icon,
                            size: 20,
                            color: isSelected
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(height: 2),
                          AnimatedDefaultTextStyle(
                            duration: animDuration,
                            curve: _indicatorCurve,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              letterSpacing: -0.1,
                              color: isSelected
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                            ),
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.10),
                blurRadius: 20,
                offset: const Offset(0, 8),
                spreadRadius: -4,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: blurSigma > 0
                ? BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: capsule,
                  )
                : capsule,
          ),
        ),
      ),
    );
  }
}

class _NavItemData {
  const _NavItemData({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}
