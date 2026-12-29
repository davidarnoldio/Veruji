import 'package:flutter/material.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';

/// Transisi halaman autentikasi bergaya Editorial Stagger (duration 1x):
/// fade + lift vertikal halus + kurva deselerasi editorial (`420ms` maju, `320ms` mundur),
/// menghormati preferensi aksesibilitas `disableAnimations`.
class AuthPageTransition<T> extends PageRouteBuilder<T> {
  AuthPageTransition({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: EditorialMotion.pageDuration,
          reverseTransitionDuration: EditorialMotion.reversePageDuration,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.of(context).disableAnimations) {
              return child;
            }
            final curved = CurvedAnimation(
              parent: animation,
              curve: EditorialMotion.enterCurve,
              reverseCurve: EditorialMotion.exitCurve,
            );
            final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
              CurvedAnimation(
                parent: animation,
                curve: const Interval(0.0, 0.78, curve: Curves.easeOut),
                reverseCurve: EditorialMotion.exitCurve,
              ),
            );
            final slide = Tween<Offset>(
              begin: const Offset(0, 0.032),
              end: Offset.zero,
            ).animate(curved);
            final scale = Tween<double>(
              begin: 0.988,
              end: 1.0,
            ).animate(curved);

            return FadeTransition(
              opacity: fade,
              child: SlideTransition(
                position: slide,
                child: ScaleTransition(
                  scale: scale,
                  child: child,
                ),
              ),
            );
          },
        );
}
