import 'package:flutter/material.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';

/// Transisi halaman global VERUJI bergaya Editorial Stagger (duration 1x).
/// - Halaman masuk: fade + lift vertikal halus + scale ringan dengan kurva editorial.
/// - Halaman keluar: mundur lembut agar terasa berlapis dan tenang.
/// - Otomatis nonaktif saat preferensi "Kurangi gerakan" aktif (`disableAnimations`).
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

    final enterCurved = CurvedAnimation(
      parent: animation,
      curve: EditorialMotion.enterCurve,
      reverseCurve: EditorialMotion.exitCurve,
    );

    final enterFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.78, curve: Curves.easeOut),
        reverseCurve: EditorialMotion.exitCurve,
      ),
    );

    final slideIn = Tween<Offset>(
      begin: const Offset(0, 0.032),
      end: Offset.zero,
    ).animate(enterCurved);

    final scaleIn = Tween<double>(
      begin: 0.988,
      end: 1.0,
    ).animate(enterCurved);

    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: EditorialMotion.enterCurve,
    );

    final slideOut = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, -0.015),
    ).animate(secondaryCurved);

    final scaleOut = Tween<double>(
      begin: 1.0,
      end: 0.985,
    ).animate(secondaryCurved);

    return SlideTransition(
      position: slideOut,
      child: ScaleTransition(
        scale: scaleOut,
        child: FadeTransition(
          opacity: enterFade,
          child: SlideTransition(
            position: slideIn,
            child: ScaleTransition(
              scale: scaleIn,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
