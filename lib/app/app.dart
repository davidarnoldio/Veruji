import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_theme.dart';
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
  });

  final bool showSplash;

  @override
  State<LangkahKarierApp> createState() => _LangkahKarierAppState();
}

class _LangkahKarierAppState extends State<LangkahKarierApp> {
  final AppState _appState = AppState();
  int _selectedTab = 0;
  late bool _showingSplash;

  @override
  void initState() {
    super.initState();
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
    return Scaffold(
      body: IndexedStack(
        index: selectedTab,
        children: [
          HomeScreen(
            appState: appState,
            onOpenLearn: () => onSelectTab(1),
            onOpenLevelMap: () => onSelectTab(3),
          ),
          LearnScreen(
            appState: appState,
            onOpenLevelMap: () => onSelectTab(3),
          ),
          JobTrackerScreen(
            appState: appState,
            onStartCompetencyTest: () => onSelectTab(3),
          ),
          LevelMapScreen(appState: appState),
          ProfileScreen(appState: appState),
        ],
      ),
      bottomNavigationBar: VerujiFloatingNavBar(
        selectedIndex: selectedTab,
        onSelect: onSelectTab,
      ),
    );
  }
}
