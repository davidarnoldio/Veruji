import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

@JS('VerujiWebProctor')
external _JsWebProctor? get _jsProctor;

extension type _JsWebProctor(JSObject _) implements JSObject {
  external JSPromise<JSString> start(JSBoolean enableAntiCheat);
  external JSObject getVideoElement();
  external JSString pollTelemetry();
  external void setAntiCheat(JSBoolean active);
  external void stop();
  external JSString startSpeech();
  external JSString stopSpeech();
  external JSString pollSpeech();
}

/// Jembatan Flutter Web <-> `window.VerujiWebProctor` (getUserMedia + MediaPipe FaceLandmarker).
class WebProctorBridge {
  static bool _viewRegistered = false;
  static const String _viewType = 'veruji-web-camera-preview';

  static void _ensureViewRegistered() {
    if (_viewRegistered) return;
    _viewRegistered = true;
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final proctor = _jsProctor;
      if (proctor != null) {
        return proctor.getVideoElement();
      }
      return JSObject();
    });
  }

  /// Mengaktifkan kamera depan browser + MediaPipe FaceLandmarker.
  /// Mengembalikan `null` jika berhasil, atau pesan galat jika gagal.
  static Future<String?> start({required bool enableAntiCheat}) async {
    final proctor = _jsProctor;
    if (proctor == null) {
      return 'Engine pengawasan kamera browser belum siap. Muat ulang halaman.';
    }
    _ensureViewRegistered();
    try {
      final raw = (await proctor.start(enableAntiCheat.toJS).toDart).toDart;
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      if (parsed['ok'] == true) return null;
      return (parsed['error'] as String?) ?? 'Kamera gagal diaktifkan.';
    } catch (_) {
      return 'Kamera browser gagal diinisialisasi. Pastikan izin kamera aktif.';
    }
  }

  static Map<String, dynamic>? pollTelemetry() {
    final proctor = _jsProctor;
    if (proctor == null) return null;
    try {
      final raw = proctor.pollTelemetry().toDart;
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static void setAntiCheat(bool active) {
    _jsProctor?.setAntiCheat(active.toJS);
  }

  static void stop() {
    _jsProctor?.stop();
  }

  static String? startSpeech() {
    final proctor = _jsProctor;
    if (proctor == null) return 'Speech browser belum siap.';
    try {
      final raw = proctor.startSpeech().toDart;
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      if (parsed['ok'] == true) return null;
      return (parsed['error'] as String?) ?? 'Gagal memulai mikrofon browser.';
    } catch (_) {
      return 'Gagal memulai pengenalan suara browser.';
    }
  }

  static void stopSpeech() {
    try {
      _jsProctor?.stopSpeech();
    } catch (_) {}
  }

  static Map<String, dynamic>? pollSpeech() {
    final proctor = _jsProctor;
    if (proctor == null) return null;
    try {
      final raw = proctor.pollSpeech().toDart;
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Widget buildPreviewWidget() {
    _ensureViewRegistered();
    return const HtmlElementView(viewType: _viewType);
  }
}
