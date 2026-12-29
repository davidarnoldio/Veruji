import 'dart:async';

import 'package:flutter/material.dart';

/// Konstanta Editorial Stagger Motion (skala kecepatan 1x) untuk seluruh VERUJI.
/// - Kurva deselerasi editorial: `Cubic(0.22, 1.0, 0.36, 1.0)` (halus, tegas, tanpa pantulan berlebih).
/// - Menghormati aksesibilitas `MediaQuery.of(context).disableAnimations` ("Kurangi gerakan").
abstract final class EditorialMotion {
  static const double speedScale = 1.0;

  static const Curve enterCurve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve exitCurve = Cubic(0.4, 0.0, 1.0, 1.0);

  static const Duration pageDuration = Duration(milliseconds: 420);
  static const Duration reversePageDuration = Duration(milliseconds: 320);
  static const Duration tabDuration = Duration(milliseconds: 360);

  static const Duration itemDuration = Duration(milliseconds: 420);
  static const Duration staggerStep = Duration(milliseconds: 55);
  static const int maxStaggerIndex = 9;
  static const double slideOffsetY = 16.0;

  static Duration delayFor(int index) {
    final clamped = index.clamp(0, maxStaggerIndex);
    return Duration(milliseconds: staggerStep.inMilliseconds * clamped);
  }
}

/// Membungkus satu elemen agar masuk dengan animasi Editorial Stagger 1x
/// (fade-in + geser halus ke atas dengan jeda berurutan sesuai [index]).
class EditorialStaggerItem extends StatefulWidget {
  const EditorialStaggerItem({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = EditorialMotion.slideOffsetY,
    this.duration = EditorialMotion.itemDuration,
  });

  final int index;
  final Widget child;
  final double offsetY;
  final Duration duration;

  @override
  State<EditorialStaggerItem> createState() => _EditorialStaggerItemState();
}

class _EditorialStaggerItemState extends State<EditorialStaggerItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _translateY;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: EditorialMotion.enterCurve,
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _translateY = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    if (MediaQuery.of(context).disableAnimations) {
      _controller.value = 1.0;
      return;
    }

    final delay = EditorialMotion.delayFor(widget.index);
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return widget.child;
    }
    // Gunakan FadeTransition (RenderAnimatedOpacity tanpa saveLayer berulang)
    // + RepaintBoundary + AnimatedBuilder dengan static child agar tetap < 8.33ms @120 FPS.
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _opacity,
        child: AnimatedBuilder(
          animation: _translateY,
          child: widget.child,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(0, _translateY.value),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

/// Helper untuk langsung membungkus daftar widget dengan Editorial Stagger 1x.
List<Widget> buildEditorialStaggerChildren(
  List<Widget> children, {
  int startIndex = 0,
}) {
  var order = startIndex;
  return children.map((child) {
    // Lewati spacer kosong agar ritme stagger tetap terasa rapat & alami.
    if (child is SizedBox && child.child == null) {
      return child;
    }
    final current = order++;
    return EditorialStaggerItem(
      index: current,
      child: child,
    );
  }).toList(growable: false);
}
