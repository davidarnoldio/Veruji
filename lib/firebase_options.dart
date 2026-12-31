import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Konfigurasi Firebase proyek VERUJI (`veruji-gdgoc-app`) untuk Android, iOS, & Web.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions belum dikonfigurasi untuk platform ini.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBBhppCoEM2WTpsbd64y3ajPBNLPf7Idqs',
    appId: '1:1066034671346:web:255a74feabc108896a2a6b',
    messagingSenderId: '1066034671346',
    projectId: 'veruji-gdgoc-app',
    authDomain: 'veruji-gdgoc-app.firebaseapp.com',
    storageBucket: 'veruji-gdgoc-app.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAuPDLOhdrBEdcfb7r5wcJY_rgv2YD6Tz0',
    appId: '1:1066034671346:android:5cd262e4f97d40916a2a6b',
    messagingSenderId: '1066034671346',
    projectId: 'veruji-gdgoc-app',
    storageBucket: 'veruji-gdgoc-app.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAY1yPWM1XZNB7jhFBPFp310_yvhEd19iE',
    appId: '1:1066034671346:ios:0f0ccf8a440719e66a2a6b',
    messagingSenderId: '1066034671346',
    projectId: 'veruji-gdgoc-app',
    storageBucket: 'veruji-gdgoc-app.firebasestorage.app',
    iosClientId:
        '1066034671346-2icqc9dj3lfk9j0ds0kpok7ed1k1sca8.apps.googleusercontent.com',
    iosBundleId: 'com.langkahkarier.langkahKarier',
  );
}
