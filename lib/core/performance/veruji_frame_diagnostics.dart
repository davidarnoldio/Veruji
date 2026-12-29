import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:langkah_karier/core/performance/veruji_performance_manager.dart';

/// Ringkasan metrik FrameTiming aktual (khusus mode debug/profile).
class FrameMetricsSnapshot {
  const FrameMetricsSnapshot({
    required this.sampleCount,
    required this.displayRefreshRateHz,
    required this.effectiveRenderedFps,
    required this.frameBudgetMs,
    required this.avgTotalMs,
    required this.avgBuildMs,
    required this.avgRasterMs,
    required this.p95TotalMs,
    required this.p99TotalMs,
    required this.droppedFrames,
    required this.jankPercent,
  });

  final int sampleCount;
  final double displayRefreshRateHz;
  final double effectiveRenderedFps;
  final double frameBudgetMs;
  final double avgTotalMs;
  final double avgBuildMs;
  final double avgRasterMs;
  final double p95TotalMs;
  final double p99TotalMs;
  final int droppedFrames;
  final double jankPercent;

  String toLogLine() {
    return '[VERUJI Perf] Display=${displayRefreshRateHz.toStringAsFixed(0)}Hz '
        '(budget ${frameBudgetMs.toStringAsFixed(2)}ms) | '
        'Rendered~=${effectiveRenderedFps.toStringAsFixed(1)} FPS | '
        'Total avg=${avgTotalMs.toStringAsFixed(2)}ms '
        'P95=${p95TotalMs.toStringAsFixed(2)}ms '
        'P99=${p99TotalMs.toStringAsFixed(2)}ms | '
        'UI=${avgBuildMs.toStringAsFixed(2)}ms '
        'Raster=${avgRasterMs.toStringAsFixed(2)}ms | '
        'Dropped=$droppedFrames/$sampleCount (${jankPercent.toStringAsFixed(1)}% jank)';
  }
}

/// Diagnostik performa khusus development (`!kReleaseMode`).
/// Sepenuhnya nonaktif pada build production/release (`kReleaseMode == true`).
class VerujiFrameDiagnostics {
  VerujiFrameDiagnostics._();

  static final VerujiFrameDiagnostics instance = VerujiFrameDiagnostics._();

  static const int _windowSize = 120;

  final ListQueue<_FrameSample> _samples = ListQueue<_FrameSample>();
  bool _attached = false;
  int _framesSinceLastLog = 0;

  /// Mengaktifkan pemantauan `SchedulerBinding.addTimingsCallback` hanya pada
  /// mode debug/profile. Tidak melakukan apa-apa pada mode release.
  void start() {
    if (kReleaseMode || _attached) return;
    _attached = true;
    SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
  }

  void stop() {
    if (!_attached) return;
    _attached = false;
    SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
    _samples.clear();
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (kReleaseMode) return;
    for (final t in timings) {
      final buildMs = t.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = t.rasterDuration.inMicroseconds / 1000.0;
      final totalMs = t.totalSpan.inMicroseconds / 1000.0;

      if (_samples.length >= _windowSize) {
        _samples.removeFirst();
      }
      _samples.addLast(
        _FrameSample(
          buildMs: buildMs,
          rasterMs: rasterMs,
          totalMs: totalMs,
        ),
      );
      _framesSinceLastLog += 1;
    }

    if (_framesSinceLastLog >= _windowSize) {
      _framesSinceLastLog = 0;
      final snap = currentSnapshot();
      if (snap != null) {
        debugPrint(snap.toLogLine());
      }
    }
  }

  FrameMetricsSnapshot? currentSnapshot() {
    if (kReleaseMode || _samples.isEmpty) return null;

    final perf = VerujiPerformanceManager.instance;
    final budgetMs = perf.targetFrameBudgetMs;
    final list = _samples.toList(growable: false);
    final count = list.length;

    var sumBuild = 0.0;
    var sumRaster = 0.0;
    var sumTotal = 0.0;
    var dropped = 0;

    final totals = <double>[];
    for (final s in list) {
      sumBuild += s.buildMs;
      sumRaster += s.rasterMs;
      sumTotal += s.totalMs;
      totals.add(s.totalMs);
      if (s.totalMs > budgetMs) {
        dropped += 1;
      }
    }
    totals.sort();

    final avgTotal = sumTotal / count;
    final effectiveFps = avgTotal > 0
        ? (1000.0 / avgTotal).clamp(1.0, perf.activeRefreshRateHz)
        : perf.activeRefreshRateHz;

    return FrameMetricsSnapshot(
      sampleCount: count,
      displayRefreshRateHz: perf.activeRefreshRateHz,
      effectiveRenderedFps: effectiveFps,
      frameBudgetMs: budgetMs,
      avgTotalMs: avgTotal,
      avgBuildMs: sumBuild / count,
      avgRasterMs: sumRaster / count,
      p95TotalMs: _percentile(totals, 0.95),
      p99TotalMs: _percentile(totals, 0.99),
      droppedFrames: dropped,
      jankPercent: (dropped / count) * 100.0,
    );
  }

  double _percentile(List<double> sorted, double p) {
    if (sorted.isEmpty) return 0.0;
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }
}

class _FrameSample {
  const _FrameSample({
    required this.buildMs,
    required this.rasterMs,
    required this.totalMs,
  });

  final double buildMs;
  final double rasterMs;
  final double totalMs;
}
