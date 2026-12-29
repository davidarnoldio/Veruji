import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';

enum AdaptiveVisualQuality {
  /// Kualitas visual penuh (blur penuh, bayangan standar) untuk perangkat 60–144Hz stabil.
  high,

  /// Kualitas visual adaptif ringan (blur lebih hemat raster) bila mode kurangi gerakan
  /// aktif atau terdeteksi jank raster berkelanjutan.
  balanced,
}

/// Pengelola performa & refresh rate adaptif terpusat untuk VERUJI.
/// - Android: meminta mode refresh rate tertinggi yang didukung (60/90/120/144Hz+)
///   pada resolusi layar aktif saat aplikasi berada di foreground, dan kembali ke
///   `DisplayMode.auto` saat aplikasi masuk background/idle demi efisiensi baterai.
/// - iOS: memanfaatkan ProMotion adaptif bawaan (`CADisableMinimumFrameDurationOnPhone`).
/// - Fallback aman ke 60Hz pada perangkat yang tidak mendukung refresh rate tinggi.
class VerujiPerformanceManager extends ChangeNotifier
    with WidgetsBindingObserver {
  VerujiPerformanceManager._();

  static final VerujiPerformanceManager instance = VerujiPerformanceManager._();

  bool _initialized = false;
  bool _reduceMotion = false;
  bool _isForeground = true;
  bool _highRefreshRateRequested = false;

  double _activeRefreshRateHz = 60.0;
  double _maxSupportedRefreshRateHz = 60.0;
  List<double> _supportedRefreshRatesHz = const <double>[60.0];
  AdaptiveVisualQuality _visualQuality = AdaptiveVisualQuality.high;

  double get activeRefreshRateHz => _activeRefreshRateHz;
  double get maxSupportedRefreshRateHz => _maxSupportedRefreshRateHz;
  List<double> get supportedRefreshRatesHz => _supportedRefreshRatesHz;
  bool get reduceMotion => _reduceMotion;
  bool get isHighRefreshRateActive => _activeRefreshRateHz >= 85.0;
  AdaptiveVisualQuality get visualQuality => _visualQuality;

  /// Anggaran waktu per frame (ms) berdasarkan refresh rate layar aktif:
  /// 60Hz -> 16.67ms, 90Hz -> 11.11ms, 120Hz -> 8.33ms, 144Hz -> 6.94ms.
  double get targetFrameBudgetMs =>
      _activeRefreshRateHz > 0 ? (1000.0 / _activeRefreshRateHz) : 16.67;

  /// Sigma blur adaptif untuk efek frosted glass (mis. floating navbar)
  /// agar raster thread tetap masuk frame budget 120 FPS (8.33ms).
  double get backdropBlurSigma =>
      _visualQuality == AdaptiveVisualQuality.high ? 14.0 : 0.0;

  Future<void> initialize({bool reduceMotion = false}) async {
    if (_initialized) {
      updateReduceMotion(reduceMotion);
      return;
    }
    _initialized = true;
    _reduceMotion = reduceMotion;
    _recomputeVisualQuality();

    WidgetsBinding.instance.addObserver(this);
    await _syncPlatformDisplayMode(preferHighRate: !_reduceMotion);
  }

  void updateReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    _recomputeVisualQuality();
    if (_initialized && _isForeground) {
      unawaited(_syncPlatformDisplayMode(preferHighRate: !_reduceMotion));
    }
    notifyListeners();
  }

  /// Dipanggil oleh diagnostik (atau guard adaptif) bila raster jank tinggi.
  void setAdaptiveQuality(AdaptiveVisualQuality quality) {
    if (_visualQuality == quality) return;
    _visualQuality = quality;
    notifyListeners();
  }

  void _recomputeVisualQuality() {
    _visualQuality = _reduceMotion
        ? AdaptiveVisualQuality.balanced
        : AdaptiveVisualQuality.high;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _isForeground = true;
        unawaited(_syncPlatformDisplayMode(preferHighRate: !_reduceMotion));
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _isForeground = false;
        // Kembalikan ke mode adaptif OS saat background/idle agar hemat baterai.
        unawaited(_restoreAdaptiveDisplayMode());
    }
  }

  Future<void> _syncPlatformDisplayMode({required bool preferHighRate}) async {
    if (kIsWeb) {
      _activeRefreshRateHz = 60.0;
      _maxSupportedRefreshRateHz = 60.0;
      _supportedRefreshRatesHz = const <double>[60.0];
      return;
    }

    if (Platform.isIOS) {
      // iOS ProMotion dikelola adaptif oleh CoreAnimation via
      // CADisableMinimumFrameDurationOnPhone=true di Info.plist.
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      final reported = view?.display.refreshRate;
      if (reported != null && reported >= 60.0) {
        _activeRefreshRateHz = reported;
        _maxSupportedRefreshRateHz = reported;
        _supportedRefreshRatesHz = <double>[60.0, if (reported > 65.0) reported];
      }
      notifyListeners();
      return;
    }

    if (!Platform.isAndroid) return;

    try {
      final supported = await FlutterDisplayMode.supported;
      final active = await FlutterDisplayMode.active;

      if (supported.isEmpty) {
        _activeRefreshRateHz = active.refreshRate > 0 ? active.refreshRate : 60.0;
        _maxSupportedRefreshRateHz = _activeRefreshRateHz;
        _supportedRefreshRatesHz = <double>[_activeRefreshRateHz];
        notifyListeners();
        return;
      }

      // Filter mode dengan resolusi identik dengan mode aktif agar tidak mengubah DPI/layout.
      final sameResolution = supported.where(
        (m) => m.width == active.width && m.height == active.height,
      ).toList(growable: false);
      final candidates = sameResolution.isNotEmpty ? sameResolution : supported;

      final rates = candidates
          .map((m) => m.refreshRate)
          .where((r) => r > 0)
          .toSet()
          .toList()
        ..sort();
      if (rates.isNotEmpty) {
        _supportedRefreshRatesHz = rates;
        _maxSupportedRefreshRateHz = rates.last;
      }

      if (preferHighRate && candidates.isNotEmpty) {
        candidates.sort((a, b) => b.refreshRate.compareTo(a.refreshRate));
        final best = candidates.first;
        if (best.refreshRate > active.refreshRate || !_highRefreshRateRequested) {
          await FlutterDisplayMode.setPreferredMode(best);
          _highRefreshRateRequested = true;
        }
      } else {
        await FlutterDisplayMode.setPreferredMode(DisplayMode.auto);
        _highRefreshRateRequested = false;
      }

      final updatedActive = await FlutterDisplayMode.active;
      _activeRefreshRateHz = updatedActive.refreshRate > 0
          ? updatedActive.refreshRate
          : _maxSupportedRefreshRateHz;
      notifyListeners();
    } catch (_) {
      // Fallback aman ke 60Hz tanpa mengganggu startup pada perangkat/emulator lama.
      _activeRefreshRateHz = 60.0;
    }
  }

  Future<void> _restoreAdaptiveDisplayMode() async {
    if (kIsWeb || !Platform.isAndroid || !_highRefreshRateRequested) return;
    try {
      await FlutterDisplayMode.setPreferredMode(DisplayMode.auto);
      _highRefreshRateRequested = false;
    } catch (_) {}
  }

  void disposeManager() {
    if (!_initialized) return;
    WidgetsBinding.instance.removeObserver(this);
    _initialized = false;
  }
}
