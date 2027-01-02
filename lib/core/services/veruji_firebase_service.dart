import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:langkah_karier/firebase_options.dart';

enum FirebaseSignInStatus {
  success,
  accountNotFound,
  wrongPassword,
  error,
}

class FirebaseSignInResult {
  const FirebaseSignInResult({
    required this.status,
    this.message,
  });

  final FirebaseSignInStatus status;
  final String? message;

  bool get isSuccess => status == FirebaseSignInStatus.success;
}

/// Layanan Firebase (Authentication + Cloud Firestore) untuk menyimpan seluruh
/// data akun, biometrik wajah, progres 10 level, dan pelacak lamaran VERUJI.
class VerujiFirebaseService {
  VerujiFirebaseService();

  static const String _googleServerClientId =
      '1066034671346-9813bemaiat713a15a4d87cddb03aqld.apps.googleusercontent.com';
  static const String _googleIosClientId =
      '1066034671346-2icqc9dj3lfk9j0ds0kpok7ed1k1sca8.apps.googleusercontent.com';

  static String emailRegistryKey(String email) {
    return base64Url.encode(utf8.encode(email.trim().toLowerCase()));
  }

  bool _initialized = false;
  bool _googleSignInInitialized = false;
  String? _lastInitError;

  bool get isReady => _initialized;
  String? get lastInitError => _lastInitError;

  FirebaseAuth? get _auth => _initialized ? FirebaseAuth.instance : null;
  FirebaseFirestore? get _db =>
      _initialized ? FirebaseFirestore.instance : null;

  User? get currentUser => _auth?.currentUser;
  String? get currentUid => currentUser?.uid;
  Stream<User?> get authStateChanges =>
      _auth?.authStateChanges() ?? const Stream<User?>.empty();

  /// Mengambil Firebase ID Token aktual untuk header `Authorization: Bearer <token>`.
  Future<String?> getIdToken({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return null;
    try {
      return await user.getIdToken(forceRefresh);
    } catch (_) {
      return null;
    }
  }

  /// Mengambil Firebase App Check Token untuk header `X-Firebase-AppCheck`.
  /// Mengembalikan `null` dengan aman apabila provider App Check belum diaktifkan di Console.
  Future<String?> getAppCheckToken({bool forceRefresh = false}) async {
    if (!_initialized) return null;
    try {
      return await FirebaseAppCheck.instance.getToken(forceRefresh);
    } catch (_) {
      return null;
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _initialized = true;
      _lastInitError = null;
    } on FirebaseException catch (e) {
      if (e.code == 'duplicate-app' || Firebase.apps.isNotEmpty) {
        _initialized = true;
        _lastInitError = null;
      } else {
        _initialized = false;
        _lastInitError = e.code;
        debugPrint('[VerujiFirebase] initialize failed: ${e.code}');
        return;
      }
    } catch (e) {
      if (Firebase.apps.isNotEmpty) {
        _initialized = true;
        _lastInitError = null;
      } else {
        _initialized = false;
        _lastInitError = e.runtimeType.toString();
        debugPrint('[VerujiFirebase] initialize error: ${e.runtimeType}');
        return;
      }
    }

    // SEC-012 / App Check: Aktivasi provider resmi secara aman (non-fatal jika belum di-enroll di Console).
    try {
      const recaptchaSiteKey = String.fromEnvironment(
        'VERUJI_RECAPTCHA_SITE_KEY',
        defaultValue: '',
      );
      if (kIsWeb) {
        if (recaptchaSiteKey.isNotEmpty) {
          await FirebaseAppCheck.instance.activate(
            webProvider: ReCaptchaEnterpriseProvider(recaptchaSiteKey),
          );
        }
      } else {
        await FirebaseAppCheck.instance.activate(
          androidProvider: kReleaseMode
              ? AndroidProvider.playIntegrity
              : AndroidProvider.debug,
          appleProvider: kReleaseMode
              ? AppleProvider.appAttestWithDeviceCheckFallback
              : AppleProvider.debug,
        );
      }
    } catch (_) {}

    if (kIsWeb) {
      // Pastikan sesi persisten Web (IndexedDB / localStorage) aktif.
      // Di iOS Safari Private Mode, IndexedDB bisa gagal — fallback ke SESSION/NONE
      // agar autentikasi tetap bisa berjalan.
      try {
        await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
      } catch (_) {
        try {
          await FirebaseAuth.instance.setPersistence(Persistence.SESSION);
        } catch (_) {}
      }
    }

    // Tunggu emisi authStateChanges pertama (termasuk pemulihan IndexedDB Web / Keychain iOS).
    try {
      await FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  /// Autentikasi Google:
  /// - Web: `signInWithPopup(GoogleAuthProvider())`
  /// - Android/iOS: native `GoogleSignIn` bottom sheet (tanpa redirect browser / tanpa error sessionStorage)
  /// OTP tambahan tetap dikirim oleh sistem VERUJI ke email terverifikasi.
  Future<({String? email, String? displayName, String? error})>
      signInWithGoogleOAuth() async {
    final auth = _auth;
    if (auth == null) {
      return (
        email: null,
        displayName: null,
        error: 'Layanan autentikasi belum siap. Muat ulang aplikasi.',
      );
    }
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider();
        provider.setCustomParameters({'prompt': 'select_account'});
        final cred = await auth.signInWithPopup(provider);
        return (
          email: cred.user?.email,
          displayName: cred.user?.displayName,
          error: null,
        );
      }

      if (!_googleSignInInitialized) {
        await GoogleSignIn.instance.initialize(
          clientId: Platform.isIOS ? _googleIosClientId : null,
          serverClientId: _googleServerClientId,
        );
        _googleSignInInitialized = true;
      }

      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null || idToken.isEmpty) {
        return (
          email: null,
          displayName: null,
          error: 'Token akun Google tidak ditemukan. Coba pilih akun lagi.',
        );
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final cred = await auth.signInWithCredential(credential);
      return (
        email: cred.user?.email ?? googleUser.email,
        displayName: cred.user?.displayName ?? googleUser.displayName,
        error: null,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return (
          email: null,
          displayName: null,
          error: 'Pemilihan akun Google dibatalkan.',
        );
      }
      return (
        email: null,
        displayName: null,
        error: 'Gagal masuk dengan Google (${e.code.name}). Pastikan akun Google aktif di perangkat.',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'canceled' ||
          e.code == 'web-context-canceled') {
        return (
          email: null,
          displayName: null,
          error: 'Pemilihan akun Google dibatalkan.',
        );
      }
      if (e.code == 'popup-blocked') {
        return (
          email: null,
          displayName: null,
          error: 'Popup Google diblokir browser. Izinkan popup lalu coba lagi.',
        );
      }
      return (
        email: null,
        displayName: null,
        error: _friendlyAuthError(e),
      );
    } catch (_) {
      return (
        email: null,
        displayName: null,
        error: 'Gagal membuka pemilihan akun Google. Pastikan akun Google sudah login di perangkat.',
      );
    }
  }

  /// SEC-009: Lookup `email_registry` tanpa autentikasi dihapus untuk mencegah
  /// enumerasi email publik. Validasi duplikat/keberadaan akun ditangani langsung
  /// oleh Firebase Authentication saat registrasi/masuk.
  Future<bool> isEmailRegistered(String email) async {
    return false;
  }

  /// P1-05 / SEC-009: `email_registry` kini dikelola eksklusif oleh backend Admin SDK
  /// (`upsertEmailRegistryAdmin` & `deleteAllUserDataAdmin`) untuk mencegah manipulasi klien.
  Future<void> registerEmailInRegistry(String uid, String email) async {
    return;
  }

  /// Menyimpan tanda tangan rasio wajah (tanpa foto/PII) di `face_registry/{uid}`
  /// untuk menegakkan aturan "1 wajah hanya untuk 1 akun" lintas pengguna.
  Future<void> saveFaceSignatureToRegistry(
    String uid,
    Map<String, dynamic> signatureJson,
  ) async {
    final db = _db;
    if (db == null || uid.isEmpty) return;
    try {
      await db.collection('face_registry').doc(uid).set(
        {
          'uid': uid,
          'signature': signatureJson,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  /// Mengambil daftar tanda tangan wajah akun lain (bukan milik [excludeUid])
  /// untuk mendeteksi percobaan pendaftaran akun ganda dengan wajah yang sama.
  Future<List<Map<String, dynamic>>> fetchOtherFaceSignatures(
    String? excludeUid,
  ) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final snap = await db.collection('face_registry').limit(200).get();
      final results = <Map<String, dynamic>>[];
      for (final doc in snap.docs) {
        if (excludeUid != null && doc.id == excludeUid) continue;
        final data = doc.data();
        final sig = data['signature'];
        if (sig is Map<String, dynamic>) {
          results.add(sig);
        }
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  /// Memeriksa apakah akun Google yang baru dipilih sudah pernah menyelesaikan
  /// pendaftaran VERUJI (sudah memiliki kata sandi atau dokumen profil Firestore).
  Future<bool> isCurrentAccountAlreadyRegistered() async {
    final user = _auth?.currentUser;
    if (user == null) return false;
    final hasPasswordProvider = user.providerData.any(
      (p) => p.providerId == EmailAuthProvider.PROVIDER_ID,
    );
    if (hasPasswordProvider) return true;
    final doc = await fetchUserDocument(user.uid);
    if (doc != null) return true;
    final email = user.email;
    if (email != null && email.isNotEmpty) {
      return isEmailRegistered(email);
    }
    return false;
  }

  /// Masuk dengan Firebase Auth Email/Password dengan status rinci
  /// (`accountNotFound` vs `wrongPassword` vs `success`).
  Future<FirebaseSignInResult> signInWithEmailDetailed({
    required String email,
    required String password,
  }) async {
    if (!_initialized) {
      await initialize();
    }
    final auth = _auth;
    if (auth == null) {
      return FirebaseSignInResult(
        status: FirebaseSignInStatus.error,
        message: _lastInitError != null
            ? 'Layanan autentikasi belum siap ($_lastInitError). Muat ulang halaman atau nonaktifkan pemblokir konten.'
            : 'Layanan autentikasi belum siap. Periksa koneksi internet Anda.',
      );
    }
    final normalized = email.trim().toLowerCase();
    try {
      final cred = await auth.signInWithEmailAndPassword(
        email: normalized,
        password: password,
      );
      final uid = cred.user?.uid;
      if (uid != null) {
        await registerEmailInRegistry(uid, normalized);
      }
      return const FirebaseSignInResult(status: FirebaseSignInStatus.success);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        return const FirebaseSignInResult(
          status: FirebaseSignInStatus.accountNotFound,
          message: 'Akun tidak ditemukan. Silakan daftarkan terlebih dahulu.',
        );
      }
      if (e.code == 'wrong-password') {
        return const FirebaseSignInResult(
          status: FirebaseSignInStatus.wrongPassword,
          message: 'Kata sandi yang Anda masukkan salah.',
        );
      }
      if (e.code == 'invalid-credential') {
        final exists = await isEmailRegistered(normalized);
        if (!exists) {
          return const FirebaseSignInResult(
            status: FirebaseSignInStatus.accountNotFound,
            message: 'Akun tidak ditemukan. Silakan daftarkan terlebih dahulu.',
          );
        }
        return const FirebaseSignInResult(
          status: FirebaseSignInStatus.wrongPassword,
          message: 'Kata sandi yang Anda masukkan salah.',
        );
      }
      return FirebaseSignInResult(
        status: FirebaseSignInStatus.error,
        message: _friendlyAuthError(e),
      );
    } catch (_) {
      return const FirebaseSignInResult(
        status: FirebaseSignInStatus.error,
        message: 'Gagal masuk. Periksa koneksi internet Anda lalu coba lagi.',
      );
    }
  }

  /// Masuk dengan Firebase Auth Email/Password.
  /// Mengembalikan pesan galat ramah pengguna jika gagal, atau `null` jika berhasil.
  Future<String?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final res = await signInWithEmailDetailed(email: email, password: password);
    return res.isSuccess ? null : res.message;
  }

  /// Mendaftar akun baru dengan Firebase Auth Email/Password.
  Future<String?> registerWithEmail({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return null;
    final normalized = email.trim().toLowerCase();
    try {
      final cred = await auth.createUserWithEmailAndPassword(
        email: normalized,
        password: password,
      );
      if (name.trim().isNotEmpty) {
        await cred.user?.updateDisplayName(name.trim());
      }
      final uid = cred.user?.uid;
      if (uid != null) {
        await registerEmailInRegistry(uid, normalized);
      }
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (_) {
      return 'Gagal mendaftar. Periksa koneksi internet Anda lalu coba lagi.';
    }
  }

  /// Menyiapkan atau menautkan kata sandi akun pada tahap Lengkapi Profil:
  /// - Jika pengguna sudah masuk via Google, tautkan kredensial Email/Password
  ///   agar akun juga memiliki kata sandi sendiri.
  /// - Jika pengguna mendaftar via WhatsApp (belum punya sesi Auth), buat akun
  ///   Firebase Auth baru dengan kata sandi tersebut.
  Future<String?> setupAccountPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return null;

    final current = auth.currentUser;
    if (current != null) {
      try {
        if (name.trim().isNotEmpty) {
          await current.updateDisplayName(name.trim());
        }
        final targetEmail =
            (current.email != null && current.email!.trim().isNotEmpty)
                ? current.email!.trim()
                : email.trim();
        final hasPasswordProvider = current.providerData.any(
          (p) => p.providerId == EmailAuthProvider.PROVIDER_ID,
        );
        if (hasPasswordProvider) {
          await current.updatePassword(password);
        } else {
          final cred = EmailAuthProvider.credential(
            email: targetEmail,
            password: password,
          );
          await current.linkWithCredential(cred);
        }
        await registerEmailInRegistry(current.uid, targetEmail);
        return null;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'provider-already-linked' ||
            e.code == 'credential-already-in-use') {
          try {
            await current.updatePassword(password);
            return null;
          } on FirebaseAuthException catch (inner) {
            return _friendlyAuthError(inner);
          }
        }
        return _friendlyAuthError(e);
      } catch (_) {
        return 'Gagal menyimpan kata sandi. Periksa koneksi internet Anda lalu coba lagi.';
      }
    }

    return registerWithEmail(
      name: name,
      email: email,
      password: password,
    );
  }

  Future<String?> sendPasswordResetEmail(String email) async {
    final auth = _auth;
    if (auth == null) return null;
    try {
      await auth.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (_) {
      return 'Gagal mengirim tautan reset kata sandi.';
    }
  }

  Future<void> signOut() async {
    try {
      if (!kIsWeb && _googleSignInInitialized) {
        await GoogleSignIn.instance.signOut();
      }
      await _auth?.signOut();
    } catch (_) {}
  }

  /// Memuat dokumen profil & progres pengguna dari `users/{uid}`.
  Future<Map<String, dynamic>?> fetchUserDocument(String uid) async {
    final db = _db;
    if (db == null) return null;
    try {
      final snap = await db.collection('users').doc(uid).get();
      if (!snap.exists) return null;
      return snap.data();
    } catch (_) {
      return null;
    }
  }

  /// Menyimpan/memperbarui dokumen profil & progres pengguna di `users/{uid}`.
  Future<void> saveUserDocument(String uid, Map<String, dynamic> data) async {
    final db = _db;
    if (db == null) return;
    try {
      await db.collection('users').doc(uid).set(
        {
          ...data,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  /// Memuat riwayat pengerjaan tes & saran AI dari `users/{uid}/attempts`.
  Future<List<Map<String, dynamic>>> fetchAttempts(String uid) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final query = await db
          .collection('users')
          .doc(uid)
          .collection('attempts')
          .orderBy('completedAt', descending: true)
          .limit(30)
          .get();
      return query.docs
          .map((d) => <String, dynamic>{'id': d.id, ...d.data()})
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Menyimpan satu entri riwayat pengerjaan tes di `users/{uid}/attempts/{attemptId}`.
  /// Mengembalikan `true` hanya apabila penulisan Firestore berhasil dikonfirmasi.
  Future<bool> saveAttempt(
    String uid,
    String attemptId,
    Map<String, dynamic> data,
  ) async {
    final db = _db;
    if (db == null) return false;
    try {
      await db
          .collection('users')
          .doc(uid)
          .collection('attempts')
          .doc(attemptId)
          .set(
        {
          ...data,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Memuat seluruh evaluasi wawancara per lowongan dari `users/{uid}/interviews`.
  Future<List<Map<String, dynamic>>> fetchInterviews(String uid) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final query = await db
          .collection('users')
          .doc(uid)
          .collection('interviews')
          .get();
      return query.docs
          .map((d) => <String, dynamic>{'jobApplicationId': d.id, ...d.data()})
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Menyimpan evaluasi wawancara permanen terpisah per lowongan di `users/{uid}/interviews/{appId}`.
  Future<bool> saveInterviewEvaluation(
    String uid,
    String appId,
    Map<String, dynamic> data,
  ) async {
    final db = _db;
    if (db == null || appId.trim().isEmpty) return false;
    try {
      await db
          .collection('users')
          .doc(uid)
          .collection('interviews')
          .doc(appId)
          .set(
        {
          ...data,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Memuat daftar lamaran dari `users/{uid}/applications`.
  Future<List<Map<String, dynamic>>> fetchApplications(String uid) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final query = await db
          .collection('users')
          .doc(uid)
          .collection('applications')
          .get();
      return query.docs
          .map((d) => <String, dynamic>{'id': d.id, ...d.data()})
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Menyimpan satu entri lamaran di `users/{uid}/applications/{appId}`.
  Future<bool> saveApplication(
    String uid,
    String appId,
    Map<String, dynamic> data,
  ) async {
    final db = _db;
    if (db == null) return false;
    try {
      await db
          .collection('users')
          .doc(uid)
          .collection('applications')
          .doc(appId)
          .set(
        {
          ...data,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Menghapus satu entri lamaran dari `users/{uid}/applications/{appId}`.
  Future<bool> deleteApplication(String uid, String appId) async {
    final db = _db;
    if (db == null) return false;
    try {
      await db
          .collection('users')
          .doc(uid)
          .collection('applications')
          .doc(appId)
          .delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Menghapus seluruh dokumen pengguna, subkoleksi lamaran, dan akun Firebase Auth
  /// secara permanen (dengan re-autentikasi kata sandi agar akun benar-benar terhapus
  /// dan tidak dapat digunakan untuk login lagi).
  /// Mengembalikan `null` jika berhasil, atau pesan galat jika gagal.
  Future<String?> deleteUserDataAndAccount({
    required String uid,
    String? password,
  }) async {
    final user = _auth?.currentUser;
    if (user != null && password != null && password.isNotEmpty) {
      final email = user.email;
      if (email != null && email.isNotEmpty) {
        try {
          final cred = EmailAuthProvider.credential(
            email: email,
            password: password,
          );
          await user.reauthenticateWithCredential(cred);
        } on FirebaseAuthException catch (e) {
          return _friendlyAuthError(e);
        } catch (_) {
          return 'Gagal memverifikasi kata sandi. Coba lagi.';
        }
      }
    }

    // Hapus seluruh data Firestore terlebih dahulu selagi token Auth masih aktif.
    final db = _db;
    if (db != null) {
      try {
        final apps = await db
            .collection('users')
            .doc(uid)
            .collection('applications')
            .get();
        for (final doc in apps.docs) {
          await doc.reference.delete();
        }
        final attempts = await db
            .collection('users')
            .doc(uid)
            .collection('attempts')
            .get();
        for (final doc in attempts.docs) {
          await doc.reference.delete();
        }
        final interviews = await db
            .collection('users')
            .doc(uid)
            .collection('interviews')
            .get();
        for (final doc in interviews.docs) {
          await doc.reference.delete();
        }
        await db.collection('users').doc(uid).delete();
        await db.collection('face_registry').doc(uid).delete();
        final email = user?.email;
        if (email != null && email.contains('@')) {
          await db
              .collection('email_registry')
              .doc(emailRegistryKey(email))
              .delete();
        }
      } catch (_) {
        return 'Sebagian data cloud gagal dihapus. Periksa koneksi internet Anda lalu coba ulangi penghapusan.';
      }
    }

    // Hapus akun Firebase Auth secara permanen agar tidak bisa login kembali.
    if (user != null) {
      try {
        await user.delete();
      } on FirebaseAuthException catch (e) {
        if (e.code == 'requires-recent-login') {
          return 'Masukkan kata sandi akun Anda untuk menyelesaikan penghapusan permanen.';
        }
        return _friendlyAuthError(e);
      } catch (_) {
        return 'Gagal menghapus akun dari server autentikasi. Coba lagi.';
      }
    }
    return null;
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    return switch (e.code) {
      'user-not-found' || 'invalid-credential' =>
        'Email atau kata sandi tidak cocok.',
      'wrong-password' => 'Kata sandi yang dimasukkan salah.',
      'email-already-in-use' => 'Email ini sudah terdaftar. Silakan masuk.',
      'invalid-email' => 'Format email tidak valid.',
      'weak-password' => 'Kata sandi terlalu lemah (minimal 6 karakter).',
      'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi beberapa saat.',
      'network-request-failed' =>
        'Tidak ada koneksi internet. Periksa jaringan Anda.',
      _ => e.message ?? 'Terjadi kendala autentikasi (${e.code}).',
    };
  }
}
