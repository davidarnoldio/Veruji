import 'package:flutter/material.dart';

/// Transisi halaman halus Veruji (fade + geser tipis yang tenang).
/// Otomatis nonaktif saat preferensi "Kurangi gerakan" aktif (`disableAnimations`).
class VerujiPageTransitionsBuilder extends PageTransitionsBuilder {
  const VerujiPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.of(context).disableAnimations) {
      return child;
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final slideIn = Tween<Offset>(
      begin: const Offset(0.04, 0),
      end: Offset.zero,
    ).animate(curved);

    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
    );
    final slideOut = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.025, 0),
    ).animate(secondaryCurved);

    return SlideTransition(
      position: slideOut,
      child: FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: slideIn,
          child: child,
        ),
      ),
    );
  }
}
