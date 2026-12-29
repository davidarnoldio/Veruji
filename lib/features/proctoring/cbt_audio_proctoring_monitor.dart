import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Pemantau audio mikrofon real-time saat tes tulis CBT berlangsung.
/// Mendeteksi suara percakapan atau kebisingan tinggi berkelanjutan (>= 2,2 dtk)
/// tanpa memicu peringatan palsu dari suara ketukan singkat.
class CbtAudioProctoringMonitor extends ChangeNotifier {
  CbtAudioProctoringMonitor({
    this.onSuspiciousAudio,
  });

  final ValueChanged<String>? onSuspiciousAudio;

  final SpeechToText _speech = SpeechToText();

  bool _disposed = false;
  bool _isMonitoring = false;
  bool _isAvailable = false;
  bool _isSuspiciousNow = false;
  double _soundLevel = 0.0;

  DateTime? _loudStartedAt;
  DateTime? _lastTriggerAt;
  Timer? _restartTimer;

  static const double _loudThresholdDb = 6.5;
  static const int _sustainedLoudMs = 2200;
  static const Duration _cooldown = Duration(seconds: 10);

  bool get isMonitoring => _isMonitoring;
  bool get isAvailable => _isAvailable;
  bool get isSuspiciousNow => _isSuspiciousNow;
  double get soundLevel => _soundLevel;

  Future<void> start() async {
    if (_disposed || _isMonitoring) return;
    try {
      final ready = await _speech.initialize(
        onStatus: _handleStatus,
        onError: (_) => _scheduleRestart(),
      );
      if (_disposed) return;
      _isAvailable = ready;
      if (!ready) {
        notifyListeners();
        return;
      }
      _isMonitoring = true;
      notifyListeners();
      await _beginListening();
    } catch (_) {
      _isAvailable = false;
      _isMonitoring = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _beginListening() async {
    if (_disposed || !_isMonitoring || !_isAvailable) return;
    if (_speech.isListening) return;
    try {
      await _speech.listen(
        localeId: 'id_ID',
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 10),
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
        onSoundLevelChange: _handleSoundLevel,
        onResult: (result) {
          if (_disposed || !_isMonitoring) return;
          final words = result.recognizedWords
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          // Jika terdeteksi >= 3 kata ucapan saat tes tulis berlangsung -> suara mencurigakan.
          if (words.length >= 3) {
            _triggerViolation(
              'Terdeteksi suara percakapan di sekitar mikrofon saat tes berlangsung.',
            );
          }
        },
      );
    } catch (_) {
      _scheduleRestart();
    }
  }

  void _handleSoundLevel(double level) {
    if (_disposed || !_isMonitoring) return;
    _soundLevel = level;
    final now = DateTime.now();

    if (level >= _loudThresholdDb) {
      _loudStartedAt ??= now;
      final heldMs = now.difference(_loudStartedAt!).inMilliseconds;
      if (heldMs >= _sustainedLoudMs) {
        _loudStartedAt = null;
        _triggerViolation(
          'Terdeteksi kebisingan atau suara tinggi berkelanjutan di sekitar Anda.',
        );
      }
    } else {
      _loudStartedAt = null;
      if (_isSuspiciousNow &&
          (_lastTriggerAt == null ||
              now.difference(_lastTriggerAt!) > const Duration(seconds: 3))) {
        _isSuspiciousNow = false;
        notifyListeners();
      }
    }
  }

  void _triggerViolation(String reason) {
    if (_disposed || !_isMonitoring) return;
    final now = DateTime.now();
    if (_lastTriggerAt != null && now.difference(_lastTriggerAt!) < _cooldown) {
      return;
    }
    _lastTriggerAt = now;
    _isSuspiciousNow = true;
    notifyListeners();
    onSuspiciousAudio?.call(reason);
  }

  void _handleStatus(String status) {
    if (_disposed || !_isMonitoring) return;
    if (status == 'done' || status == 'notListening') {
      _scheduleRestart();
    }
  }

  void _scheduleRestart() {
    if (_disposed || !_isMonitoring) return;
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 900), () {
      if (!_disposed && _isMonitoring) {
        _beginListening();
      }
    });
  }

  Future<void> stop() async {
    _isMonitoring = false;
    _restartTimer?.cancel();
    _restartTimer = null;
    _loudStartedAt = null;
    _isSuspiciousNow = false;
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _isMonitoring = false;
    _restartTimer?.cancel();
    try {
      _speech.cancel();
    } catch (_) {}
    super.dispose();
  }
}
