import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:langkah_karier/firebase_options.dart';

/// Layanan Firebase (Authentication + Cloud Firestore) untuk menyimpan seluruh
/// data akun, biometrik wajah, progres 10 level, dan pelacak lamaran VERUJI.
class VerujiFirebaseService {
  VerujiFirebaseService();

  bool _initialized = false;

  bool get isReady => _initialized;

  FirebaseAuth? get _auth => _initialized ? FirebaseAuth.instance : null;
  FirebaseFirestore? get _db =>
      _initialized ? FirebaseFirestore.instance : null;

  User? get currentUser => _auth?.currentUser;
  String? get currentUid => currentUser?.uid;

  Future<void> initialize() async {
    if (_initialized) return;
    if (!kIsWeb && !Platform.isAndroid) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  /// Masuk dengan Firebase Auth Email/Password.
  /// Mengembalikan pesan galat ramah pengguna jika gagal, atau `null` jika berhasil.
  Future<String?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return null;
    try {
      await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (_) {
      return 'Gagal masuk. Periksa koneksi internet Anda lalu coba lagi.';
    }
  }

  /// Mendaftar akun baru dengan Firebase Auth Email/Password.
  Future<String?> registerWithEmail({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return null;
    try {
      final cred = await auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      if (name.trim().isNotEmpty) {
        await cred.user?.updateDisplayName(name.trim());
      }
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (_) {
      return 'Gagal mendaftar. Periksa koneksi internet Anda lalu coba lagi.';
    }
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
  Future<void> saveApplication(
    String uid,
    String appId,
    Map<String, dynamic> data,
  ) async {
    final db = _db;
    if (db == null) return;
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
    } catch (_) {}
  }

  /// Menghapus seluruh dokumen pengguna, subkoleksi lamaran, dan akun Auth.
  Future<void> deleteUserDataAndAccount(String uid) async {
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
        await db.collection('users').doc(uid).delete();
      } catch (_) {}
    }
    try {
      await _auth?.currentUser?.delete();
    } catch (_) {
      await signOut();
    }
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
