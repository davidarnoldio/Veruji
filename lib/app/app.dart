import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_theme.dart';
import 'package:langkah_karier/core/performance/veruji_performance_manager.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';
import 'package:langkah_karier/core/widgets/brand_curtain_reveal.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';
import 'package:langkah_karier/core/widgets/fade_through_tab_switcher.dart';
import 'package:langkah_karier/core/widgets/veruji_floating_nav.dart';
import 'package:langkah_karier/features/auth/presentation/face_registration_screen.dart';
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
  final GlobalKey<BrandCurtainHostState> _curtainKey =
      GlobalKey<BrandCurtainHostState>();
  final GlobalKey _welcomeLogoKey = GlobalKey();
  final GlobalKey _welcomeCtaKey = GlobalKey();
  final ValueNotifier<double> _welcomeRevealProgress =
      ValueNotifier<double>(0.0);
  late final AppState _appState;
  late final ThemeData _lightTheme;
  int _selectedTab = 0;
  late bool _showingSplash;
  bool _handedOffFromSplash = false;

  @override
  void initState() {
    super.initState();
    _appState = AppState(firebaseService: widget.firebaseService);
    _lightTheme = AppTheme.light();
    _showingSplash = widget.showSplash;
    if (!_showingSplash) {
      _welcomeRevealProgress.value = 1.0;
    }
    _appState.addListener(_syncPerformancePreferences);
  }

  void _syncPerformancePreferences() {
    VerujiPerformanceManager.instance.updateReduceMotion(_appState.reduceMotion);
  }

  @override
  void dispose() {
    _appState.removeListener(_syncPerformancePreferences);
    _welcomeRevealProgress.dispose();
    _appState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _appState,
      builder: (context, _) {
        final Widget homeWidget;
        if (!_appState.isAuthenticated) {
          // Render WelcomeScreen asli langsung di bawah overlay splash sehingga
          // tidak ada remount, tidak ada kedip, dan tidak ada pergeseran tata letak.
          homeWidget = Stack(
            key: const ValueKey('veruji_welcome_stage'),
            children: [
              WelcomeScreen(
                key: const ValueKey('veruji_welcome'),
                appState: _appState,
                skipEntranceAnimation: _showingSplash || _handedOffFromSplash,
                revealProgress: _showingSplash ? _welcomeRevealProgress : null,
                logoTargetKey: _welcomeLogoKey,
                ctaTargetKey: _welcomeCtaKey,
              ),
              if (_showingSplash)
                Positioned.fill(
                  child: VerujiSplashScreen(
                    key: const ValueKey('veruji_splash'),
                    reduceMotion: _appState.reduceMotion,
                    morphIntoWelcome: true,
                    welcomeLogoKey: _welcomeLogoKey,
                    welcomeCtaKey: _welcomeCtaKey,
                    welcomeRevealProgress: _welcomeRevealProgress,
                    onFinished: () {
                      if (!mounted) return;
                      setState(() {
                        _handedOffFromSplash = true;
                        _showingSplash = false;
                      });
                    },
                  ),
                ),
            ],
          );
        } else if (_showingSplash) {
          homeWidget = VerujiSplashScreen(
            key: const ValueKey('veruji_splash_auth'),
            reduceMotion: _appState.reduceMotion,
            morphIntoWelcome: false,
            onFinished: () {
              if (!mounted) return;
              final curtain = _curtainKey.currentState;
              if (curtain != null && !_appState.reduceMotion) {
                curtain.play(
                  onMidpoint: () {
                    if (mounted) setState(() => _showingSplash = false);
                  },
                );
              } else {
                setState(() => _showingSplash = false);
              }
            },
          );
        } else if (!_appState.faceRegistered) {
          // Gerbang keamanan wajib: pengguna yang belum menyelesaikan registrasi/verifikasi wajah
          // tidak boleh mengakses Beranda, upload CV, pilih bidang, progres, maupun Daily Quest.
          homeWidget = _appState.isHydrating
              ? const Scaffold(
                  body: Center(
                    child: CircularProgressIndicator(),
                  ),
                )
              : FaceRegistrationScreen(
                  key: const ValueKey('veruji_face_gate'),
                  appState: _appState,
                  pendingEmail: _appState.userEmail,
                  pendingName: _appState.userName,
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
          theme: _lightTheme,
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            return MediaQuery(
              data: mediaQuery.copyWith(
                disableAnimations: _appState.reduceMotion,
              ),
              child: BrandCurtainHost(
                key: _curtainKey,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: AnimatedSwitcher(
            duration: (_appState.reduceMotion || _handedOffFromSplash)
                ? Duration.zero
                : EditorialMotion.pageDuration,
            switchInCurve: EditorialMotion.enterCurve,
            switchOutCurve: EditorialMotion.exitCurve,
            transitionBuilder: (child, animation) {
              if (_appState.reduceMotion) return child;
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.025),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: homeWidget,
          ),
        );
      },
    );
  }
}

class _MainShell extends StatefulWidget {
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
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  final PageStorageBucket _bucket = PageStorageBucket();

  Widget _buildTab(BuildContext context, int index) {
    return switch (index) {
      0 => HomeScreen(
          key: const PageStorageKey<String>('tab_beranda'),
          appState: widget.appState,
          onOpenLearn: () => widget.onSelectTab(1),
          onOpenLevelMap: () => widget.onSelectTab(3),
        ),
      1 => LearnScreen(
          key: const PageStorageKey<String>('tab_belajar'),
          appState: widget.appState,
          onOpenLevelMap: () => widget.onSelectTab(3),
        ),
      2 => JobTrackerScreen(
          key: const PageStorageKey<String>('tab_lowongan'),
          appState: widget.appState,
          onStartCompetencyTest: () => widget.onSelectTab(3),
        ),
      3 => LevelMapScreen(
          key: const PageStorageKey<String>('tab_progres'),
          appState: widget.appState,
        ),
      _ => ProfileScreen(
          key: const PageStorageKey<String>('tab_profil'),
          appState: widget.appState,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: PageStorage(
        bucket: _bucket,
        child: FadeThroughTabSwitcher(
          currentIndex: widget.selectedTab,
          itemCount: 5,
          duration: const Duration(milliseconds: 280),
          itemBuilder: _buildTab,
        ),
      ),
      bottomNavigationBar: RepaintBoundary(
        child: VerujiFloatingNavBar(
          selectedIndex: widget.selectedTab,
          onSelect: widget.onSelectTab,
        ),
      ),
    );
  }
}
