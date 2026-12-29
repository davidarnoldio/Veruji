import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:langkah_karier/app/app.dart';
import 'package:langkah_karier/core/performance/veruji_frame_diagnostics.dart';
import 'package:langkah_karier/core/performance/veruji_performance_manager.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Aktifkan high refresh rate adaptif (60/90/120/144Hz) secara non-blocking.
  unawaited(VerujiPerformanceManager.instance.initialize());
  if (!kReleaseMode) {
    VerujiFrameDiagnostics.instance.start();
  }

  final firebaseService = VerujiFirebaseService();
  await firebaseService.initialize();
  runApp(LangkahKarierApp(firebaseService: firebaseService));
}
