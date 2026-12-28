import 'package:flutter/material.dart';
import 'package:langkah_karier/app/app.dart';
import 'package:langkah_karier/core/services/veruji_firebase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final firebaseService = VerujiFirebaseService();
  await firebaseService.initialize();
  runApp(LangkahKarierApp(firebaseService: firebaseService));
}
