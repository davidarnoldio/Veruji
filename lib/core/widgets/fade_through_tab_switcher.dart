import 'package:flutter/material.dart';

/// Transisi **Fade Through** (280ms, non-overlapping) khusus bottom navigation:
/// - Fase 1 (0%–35% / ~98ms): halaman keluar memudar `1.0 -> 0.0` sampai hilang total.
/// - Fase 2 (35%–100% / ~182ms): halaman masuk memudar `0.0 -> 1.0` + scale halus `0.985 -> 1.0`.
/// - Tidak pernah menampilkan dua halaman tumpang-tindih secara bersamaan (nol ghosting/teks ganda).
/// - Mempertahankan state & posisi scroll tiap tab (lazy mount + `Offstage` + `TickerMode` + `RepaintBoundary`).
/// - Menangani perpindahan tab cepat tanpa penumpukan animasi dan menghormati `disableAnimations`.
class FadeThroughTabSwitcher extends StatefulWidget {
  const FadeThroughTabSwitcher({
    super.key,
    required this.currentIndex,
    required this.itemCount,
    required this.itemBuilder,
    this.duration = const Duration(milliseconds: 280),
  });

  final int currentIndex;
  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final Duration duration;

  @override
  State<FadeThroughTabSwitcher> createState() => _FadeThroughTabSwitcherState();
}

class _FadeThroughTabSwitcherState extends State<FadeThroughTabSwitcher>
    with SingleTickerProviderStateMixin {
  static const double _splitPoint = 0.35;
  static const Curve _exitCurve = Curves.easeInCubic;
  static const Curve _enterCurve = Cubic(0.05, 0.7, 0.1, 1.0); // Emphasized decelerate

  late final AnimationController _controller;
  late final Animation<double> _exitOpacity;
  late final Animation<double> _enterOpacity;
  late final Animation<double> _enterScale;

  late int _displayedIndex;
  late int _targetIndex;
  late List<bool> _mountedTabs;
  bool _hasSwapped = true;

  @override
  void initState() {
    super.initState();
    _displayedIndex = widget.currentIndex;
    _targetIndex = widget.currentIndex;
    _mountedTabs = List<bool>.generate(
      widget.itemCount,
      (i) => i == widget.currentIndex,
    );

    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    )..addListener(_handleTick);

    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, _splitPoint, curve: _exitCurve),
      ),
    );
    _enterOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(_splitPoint, 1.0, curve: _enterCurve),
      ),
    );
    _enterScale = Tween<double>(begin: 0.985, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(_splitPoint, 1.0, curve: _enterCurve),
      ),
    );
  }

  void _handleTick() {
    if (!_hasSwapped && _controller.value >= _splitPoint) {
      setState(() {
        _displayedIndex = _targetIndex;
        _hasSwapped = true;
      });
    }
  }

  @override
  void didUpdateWidget(covariant FadeThroughTabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemCount != oldWidget.itemCount) {
      _mountedTabs = List<bool>.generate(
        widget.itemCount,
        (i) => i < _mountedTabs.length
            ? _mountedTabs[i]
            : i == widget.currentIndex,
      );
    }

    if (widget.currentIndex == _targetIndex) return;

    _targetIndex = widget.currentIndex;
    _mountedTabs[_targetIndex] = true;

    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion) {
      _controller.value = 1.0;
      _displayedIndex = _targetIndex;
      _hasSwapped = true;
      return;
    }

    // Jika sedang dalam fase fade-in (sudah melewati titik tukar) saat user
    // mengetuk tab lain dengan cepat, langsung tukar ke target baru dan fade-in bersih
    // tanpa penumpukan atau kedip.
    if (_controller.isAnimating && _controller.value >= _splitPoint) {
      _displayedIndex = _targetIndex;
      _hasSwapped = true;
      _controller.forward(from: _splitPoint);
    } else {
      _hasSwapped = false;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return Stack(
      fit: StackFit.expand,
      children: List<Widget>.generate(widget.itemCount, (index) {
        if (!_mountedTabs[index]) {
          return const SizedBox.shrink();
        }
        final isDisplayed = index == _displayedIndex;

        Widget tabChild = RepaintBoundary(
          child: widget.itemBuilder(context, index),
        );

        if (isDisplayed && !reduceMotion) {
          tabChild = AnimatedBuilder(
            animation: _controller,
            child: tabChild,
            builder: (context, staticChild) {
              final isExiting = !_hasSwapped;
              if (isExiting) {
                return FadeTransition(
                  opacity: _exitOpacity,
                  child: staticChild,
                );
              }
              return FadeTransition(
                opacity: _enterOpacity,
                child: ScaleTransition(
                  scale: _enterScale,
                  child: staticChild,
                ),
              );
            },
          );
        }

        return Offstage(
          offstage: !isDisplayed,
          child: TickerMode(
            enabled: isDisplayed,
            child: IgnorePointer(
              ignoring: !isDisplayed,
              child: tabChild,
            ),
          ),
        );
      }),
    );
  }
}
