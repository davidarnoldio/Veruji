import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_theme.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';
import 'package:langkah_karier/core/widgets/veruji_floating_nav.dart';
import 'package:langkah_karier/features/auth/presentation/welcome_screen.dart';
import 'package:langkah_karier/features/home/presentation/home_screen.dart';
import 'package:langkah_karier/features/job_tracker/presentation/job_tracker_screen.dart';
import 'package:langkah_karier/features/learn/presentation/learn_screen.dart';
import 'package:langkah_karier/features/level_map/presentation/level_map_screen.dart';
import 'package:langkah_karier/features/profile/presentation/profile_screen.dart';
import 'package:langkah_karier/features/splash/presentation/veruji_splash_screen.dart';

class LangkahKarierApp extends StatefulWidget {
  const LangkahKarierApp({
    super.key,
    this.showSplash = true,
    this.firebaseService,
  });

  final bool showSplash;
  final VerujiFirebaseService? firebaseService;

  @override
  State<LangkahKarierApp> createState() => _LangkahKarierAppState();
}

class _LangkahKarierAppState extends State<LangkahKarierApp> {
  late final AppState _appState;
  int _selectedTab = 0;
  late bool _showingSplash;

  @override
  void initState() {
    super.initState();
    _appState = AppState(firebaseService: widget.firebaseService);
    _showingSplash = widget.showSplash;
  }

  @override
  void dispose() {
    _appState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _appState,
      builder: (context, _) {
        final Widget homeWidget;
        if (_showingSplash) {
          homeWidget = VerujiSplashScreen(
            key: const ValueKey('veruji_splash'),
            reduceMotion: _appState.reduceMotion,
            onFinished: () {
              if (mounted) {
                setState(() => _showingSplash = false);
              }
            },
          );
        } else if (!_appState.isAuthenticated) {
          homeWidget = WelcomeScreen(
            key: const ValueKey('veruji_welcome'),
            appState: _appState,
          );
        } else {
          homeWidget = _MainShell(
            key: const ValueKey('veruji_main_shell'),
            appState: _appState,
            selectedTab: _selectedTab,
            onSelectTab: (index) => setState(() => _selectedTab = index),
          );
        }

        return MaterialApp(
          title: 'Veruji',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            return MediaQuery(
              data: mediaQuery.copyWith(
                disableAnimations: _appState.reduceMotion,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: AnimatedSwitcher(
            duration: _appState.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 360),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: homeWidget,
          ),
        );
      },
    );
  }
}

class _MainShell extends StatelessWidget {
  const _MainShell({
    super.key,
    required this.appState,
    required this.selectedTab,
    required this.onSelectTab,
  });

  final AppState appState;
  final int selectedTab;
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        key: const ValueKey('tab_beranda'),
        appState: appState,
        onOpenLearn: () => onSelectTab(1),
        onOpenLevelMap: () => onSelectTab(3),
      ),
      LearnScreen(
        key: const ValueKey('tab_belajar'),
        appState: appState,
        onOpenLevelMap: () => onSelectTab(3),
      ),
      JobTrackerScreen(
        key: const ValueKey('tab_lowongan'),
        appState: appState,
        onStartCompetencyTest: () => onSelectTab(3),
      ),
      LevelMapScreen(
        key: const ValueKey('tab_progres'),
        appState: appState,
      ),
      ProfileScreen(
        key: const ValueKey('tab_profil'),
        appState: appState,
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: AnimatedSwitcher(
        duration: appState.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          if (appState.reduceMotion) return child;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.015),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: pages[selectedTab],
      ),
      bottomNavigationBar: VerujiFloatingNavBar(
        selectedIndex: selectedTab,
        onSelect: onSelectTab,
      ),
    );
  }
}
