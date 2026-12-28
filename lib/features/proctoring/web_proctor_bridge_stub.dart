import 'package:flutter/material.dart';

/// Stub non-Web untuk jembatan proctoring browser.
class WebProctorBridge {
  static Future<String?> start({required bool enableAntiCheat}) async =>
      'Bukan platform Web.';

  static Map<String, dynamic>? pollTelemetry() => null;

  static void setAntiCheat(bool active) {}

  static void stop() {}

  static String? startSpeech() => 'Bukan platform Web.';

  static void stopSpeech() {}

  static Map<String, dynamic>? pollSpeech() => null;

  static Widget buildPreviewWidget() => const SizedBox.shrink();
}
