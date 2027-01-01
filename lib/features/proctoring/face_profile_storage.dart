import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Vektor rasio geometris landmark wajah (diperoleh on-device dari ML Kit)
/// untuk verifikasi kesesuaian identitas peserta saat ujian CBT.
class FaceBiometricSignature {
  const FaceBiometricSignature({
    required this.eyeDistToFaceWidth,
    required this.noseToEyesRatio,
    required this.mouthWidthToEyeDist,
    required this.faceAspectRatio,
    required this.mouthToNoseRatio,
  });

  final double eyeDistToFaceWidth;
  final double noseToEyesRatio;
  final double mouthWidthToEyeDist;
  final double faceAspectRatio;
  final double mouthToNoseRatio;

  /// Jarak Euclidean ternormalisasi antara dua profil wajah.
  /// Semakin kecil nilainya, semakin mirip proporsi wajahnya.
  double distanceTo(FaceBiometricSignature other) {
    final d1 = eyeDistToFaceWidth - other.eyeDistToFaceWidth;
    final d2 = noseToEyesRatio - other.noseToEyesRatio;
    final d3 = mouthWidthToEyeDist - other.mouthWidthToEyeDist;
    final d4 = faceAspectRatio - other.faceAspectRatio;
    final d5 = mouthToNoseRatio - other.mouthToNoseRatio;
    return math.sqrt(d1 * d1 + d2 * d2 + d3 * d3 + d4 * d4 + d5 * d5);
  }

  /// Ambang toleransi kemiripan wajah di kondisi pencahayaan/sudut berbeda.
  bool matches(FaceBiometricSignature other, {double threshold = 0.28}) {
    return distanceTo(other) <= threshold;
  }

  Map<String, dynamic> toJson() => {
        'eyeDistToFaceWidth': eyeDistToFaceWidth,
        'noseToEyesRatio': noseToEyesRatio,
        'mouthWidthToEyeDist': mouthWidthToEyeDist,
        'faceAspectRatio': faceAspectRatio,
        'mouthToNoseRatio': mouthToNoseRatio,
      };

  factory FaceBiometricSignature.fromJson(Map<String, dynamic> json) {
    return FaceBiometricSignature(
      eyeDistToFaceWidth:
          (json['eyeDistToFaceWidth'] as num?)?.toDouble() ?? 0.42,
      noseToEyesRatio: (json['noseToEyesRatio'] as num?)?.toDouble() ?? 0.32,
      mouthWidthToEyeDist:
          (json['mouthWidthToEyeDist'] as num?)?.toDouble() ?? 0.82,
      faceAspectRatio: (json['faceAspectRatio'] as num?)?.toDouble() ?? 0.85,
      mouthToNoseRatio: (json['mouthToNoseRatio'] as num?)?.toDouble() ?? 0.26,
    );
  }
}

/// Data profil wajah terdaftar yang disimpan permanen di perangkat lokal.
class RegisteredFaceProfile {
  const RegisteredFaceProfile({
    required this.ownerEmail,
    required this.registeredAt,
    required this.signature,
    this.photoPath,
  });

  final String ownerEmail;
  final DateTime registeredAt;
  final FaceBiometricSignature signature;
  final String? photoPath;

  Map<String, dynamic> toJson() => {
        'ownerEmail': ownerEmail,
        'registeredAt': registeredAt.toIso8601String(),
        'signature': signature.toJson(),
        'photoPath': photoPath,
      };

  factory RegisteredFaceProfile.fromJson(Map<String, dynamic> json) {
    return RegisteredFaceProfile(
      ownerEmail: (json['ownerEmail'] as String?) ?? '',
      registeredAt: DateTime.tryParse((json['registeredAt'] as String?) ?? '') ??
          DateTime.now(),
      signature: FaceBiometricSignature.fromJson(
        (json['signature'] as Map<String, dynamic>?) ?? const {},
      ),
      photoPath: json['photoPath'] as String?,
    );
  }
}

/// SEC-015: Penyimpanan permanen profil wajah terisolasi per UID dengan
/// enkripsi terautentikasi AES-256-GCM dan kunci acak 256-bit yang dilindungi
/// oleh Android Keystore / iOS Keychain (`FlutterSecureStorage`).
class FaceProfileStorage {
  const FaceProfileStorage({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage;

  final FlutterSecureStorage? _secureStorage;

  static const String _dirName = 'veruji_biometrics';
  static const String _profileFileName = 'registered_face.json';
  static const String _photoFileName = 'registered_face_ref.jpg';
  static const int _currentEnvelopeVersion = 2;

  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Map<String, List<int>> _fallbackTestKeys = <String, List<int>>{};

  FlutterSecureStorage get _keyStore =>
      _secureStorage ?? const FlutterSecureStorage();

  String _scopedFileName(String? uid) {
    if (uid == null || uid.trim().isEmpty) return _profileFileName;
    final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'face_$safeUid.gcm';
  }

  String _legacyV1FileName(String? uid) {
    if (uid == null || uid.trim().isEmpty) return _profileFileName;
    final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'face_$safeUid.enc';
  }

  String _keyStorageName(String scopeKey) => 'veruji_bio_aes256_key_$scopeKey';

  Future<SecretKey> _getOrCreateKey(String scopeKey) async {
    final keyName = _keyStorageName(scopeKey);
    try {
      final existingB64 = await _keyStore.read(key: keyName);
      if (existingB64 != null && existingB64.isNotEmpty) {
        final raw = base64Url.decode(existingB64);
        if (raw.length == 32) {
          return SecretKey(raw);
        }
      }
      final fresh = await _aesGcm.newSecretKey();
      final bytes = await fresh.extractBytes();
      await _keyStore.write(key: keyName, value: base64Url.encode(bytes));
      return fresh;
    } catch (_) {
      // Fallback khusus lingkungan unit test headless (tanpa plugin Keystore/Keychain).
      final cached = _fallbackTestKeys[keyName];
      if (cached != null && cached.length == 32) {
        return SecretKey(cached);
      }
      final fresh = await _aesGcm.newSecretKey();
      final bytes = await fresh.extractBytes();
      _fallbackTestKeys[keyName] = bytes;
      return fresh;
    }
  }

  /// Enkripsi terautentikasi AES-256-GCM dengan nonce acak 96-bit unik per enkripsi.
  Future<String> encryptEnvelope(String plaintext, String scopeKey) async {
    final secretKey = await _getOrCreateKey(scopeKey);
    final nonce = _aesGcm.newNonce();
    final secretBox = await _aesGcm.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
      nonce: nonce,
      aad: utf8.encode('veruji:face:$scopeKey:v$_currentEnvelopeVersion'),
    );
    return jsonEncode({
      'v': _currentEnvelopeVersion,
      'alg': 'AES-256-GCM',
      'uid': scopeKey,
      'nonce': base64Url.encode(secretBox.nonce),
      'ct': base64Url.encode(secretBox.cipherText),
      'mac': base64Url.encode(secretBox.mac.bytes),
    });
  }

  /// Dekripsi & verifikasi tag integritas AES-256-GCM.
  /// Mengembalikan `null` bila ciphertext dimodifikasi atau kunci/UID tidak cocok.
  Future<String?> decryptEnvelope(String encoded, String scopeKey) async {
    try {
      final parsed = jsonDecode(encoded) as Map<String, dynamic>;
      if (parsed['v'] != _currentEnvelopeVersion ||
          parsed['alg'] != 'AES-256-GCM' ||
          parsed['uid'] != scopeKey) {
        return null;
      }
      final secretKey = await _getOrCreateKey(scopeKey);
      final secretBox = SecretBox(
        base64Url.decode(parsed['ct'] as String),
        nonce: base64Url.decode(parsed['nonce'] as String),
        mac: Mac(base64Url.decode(parsed['mac'] as String)),
      );
      final plainBytes = await _aesGcm.decrypt(
        secretBox,
        secretKey: secretKey,
        aad: utf8.encode('veruji:face:$scopeKey:v$_currentEnvelopeVersion'),
      );
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }

  /// Dekoder baca-saja khusus migrasi satu arah dari format V1 ke AES-256-GCM V2.
  String _decodeLegacyV1(String encoded, String scopeKey) {
    final keyBytes = utf8.encode('veruji_at_rest_v1:$scopeKey');
    final dataBytes = base64Url.decode(encoded.trim());
    final out = Uint8List(dataBytes.length);
    for (var i = 0; i < dataBytes.length; i++) {
      out[i] = dataBytes[i] ^ keyBytes[i % keyBytes.length] ^ ((i * 31) & 0xFF);
    }
    return utf8.decode(out);
  }

  Future<Directory?> _resolveStorageDir() async {
    if (kIsWeb) return null;
    try {
      // Di Android/iOS, Directory.systemTemp berada di `<appData>/cache`,
      // sehingga `.parent` adalah direktori privat permanen aplikasi.
      final candidate = (Platform.isAndroid || Platform.isIOS)
          ? Directory('${Directory.systemTemp.parent.path}${Platform.pathSeparator}$_dirName')
          : Directory('${Directory.systemTemp.path}${Platform.pathSeparator}$_dirName');
      if (!await candidate.exists()) {
        await candidate.create(recursive: true);
      }
      return candidate;
    } catch (_) {
      try {
        final fallback = Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}$_dirName',
        );
        if (!await fallback.exists()) {
          await fallback.create(recursive: true);
        }
        return fallback;
      } catch (_) {
        return null;
      }
    }
  }

  Future<RegisteredFaceProfile?> load({
    String? uid,
    String? expectedOwnerEmail,
  }) async {
    final dir = await _resolveStorageDir();
    if (dir == null) return null;
    final scopeKey =
        (uid != null && uid.trim().isNotEmpty) ? uid.trim() : 'default';
    final gcmFile =
        File('${dir.path}${Platform.pathSeparator}${_scopedFileName(uid)}');
    if (await gcmFile.exists()) {
      try {
        final raw = await gcmFile.readAsString();
        final plain = await decryptEnvelope(raw, scopeKey);
        if (plain == null) return null;
        final decoded = jsonDecode(plain) as Map<String, dynamic>;
        final profile = RegisteredFaceProfile.fromJson(decoded);
        if (expectedOwnerEmail != null &&
            expectedOwnerEmail.trim().isNotEmpty &&
            profile.ownerEmail.isNotEmpty &&
            profile.ownerEmail.toLowerCase() !=
                expectedOwnerEmail.trim().toLowerCase()) {
          return null;
        }
        return profile;
      } catch (_) {
        return null;
      }
    }

    // Migrasi aman satu arah dari format V1 (.enc) ke AES-256-GCM (.gcm).
    final v1File =
        File('${dir.path}${Platform.pathSeparator}${_legacyV1FileName(uid)}');
    if (await v1File.exists()) {
      try {
        final raw = await v1File.readAsString();
        final plain = raw.trimLeft().startsWith('{')
            ? raw
            : _decodeLegacyV1(raw, scopeKey);
        final decoded = jsonDecode(plain) as Map<String, dynamic>;
        final profile = RegisteredFaceProfile.fromJson(decoded);
        if (expectedOwnerEmail != null &&
            expectedOwnerEmail.trim().isNotEmpty &&
            profile.ownerEmail.isNotEmpty &&
            profile.ownerEmail.toLowerCase() !=
                expectedOwnerEmail.trim().toLowerCase()) {
          return null;
        }
        final migrated = await encryptEnvelope(
          jsonEncode(profile.toJson()),
          scopeKey,
        );
        await gcmFile.writeAsString(migrated, flush: true);
        await v1File.delete();
        return profile;
      } catch (_) {
        return null;
      }
    }

    // Migrasi berkas legacy plaintext hanya jika kepemilikan email cocok (cegah asosiasi silang UID).
    final legacyFile =
        File('${dir.path}${Platform.pathSeparator}$_profileFileName');
    if (!await legacyFile.exists()) return null;
    try {
      final raw = await legacyFile.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final profile = RegisteredFaceProfile.fromJson(decoded);
      if (expectedOwnerEmail != null &&
          expectedOwnerEmail.trim().isNotEmpty &&
          profile.ownerEmail.toLowerCase() !=
              expectedOwnerEmail.trim().toLowerCase()) {
        return null;
      }
      if (uid != null && uid.trim().isNotEmpty) {
        final migrated = await encryptEnvelope(
          jsonEncode(profile.toJson()),
          scopeKey,
        );
        await gcmFile.writeAsString(migrated, flush: true);
        await legacyFile.delete();
      }
      return profile;
    } catch (_) {
      return null;
    }
  }

  Future<RegisteredFaceProfile> save({
    required String ownerEmail,
    required FaceBiometricSignature signature,
    String? tempPhotoPath,
    String? uid,
  }) async {
    final dir = await _resolveStorageDir();

    // SEC-015: Minimalkan retensi citra wajah mentah — jangan simpan foto JPG plaintext di disk.
    final profile = RegisteredFaceProfile(
      ownerEmail: ownerEmail,
      registeredAt: DateTime.now(),
      signature: signature,
      photoPath: null,
    );

    if (dir != null) {
      try {
        final scopeKey =
            (uid != null && uid.trim().isNotEmpty) ? uid.trim() : 'default';
        final file = File(
          '${dir.path}${Platform.pathSeparator}${_scopedFileName(uid)}',
        );
        final envelope = await encryptEnvelope(
          jsonEncode(profile.toJson()),
          scopeKey,
        );
        await file.writeAsString(envelope, flush: true);
        // Hapus sisa foto plaintext legacy jika ada.
        final legacyPhoto =
            File('${dir.path}${Platform.pathSeparator}$_photoFileName');
        if (await legacyPhoto.exists()) {
          await legacyPhoto.delete();
        }
      } catch (_) {
        // Abaikan jika penyimpanan read-only pada lingkungan uji.
      }
    }

    return profile;
  }

  Future<void> clear({String? uid}) async {
    final dir = await _resolveStorageDir();
    final scopeKey =
        (uid != null && uid.trim().isNotEmpty) ? uid.trim() : 'default';
    try {
      await _keyStore.delete(key: _keyStorageName(scopeKey));
    } catch (_) {}
    _fallbackTestKeys.remove(_keyStorageName(scopeKey));
    if (dir == null) return;
    try {
      final gcmFile =
          File('${dir.path}${Platform.pathSeparator}${_scopedFileName(uid)}');
      if (await gcmFile.exists()) await gcmFile.delete();
      final v1File =
          File('${dir.path}${Platform.pathSeparator}${_legacyV1FileName(uid)}');
      if (await v1File.exists()) await v1File.delete();
      final profileFile =
          File('${dir.path}${Platform.pathSeparator}$_profileFileName');
      if (await profileFile.exists()) await profileFile.delete();
      final photoFile =
          File('${dir.path}${Platform.pathSeparator}$_photoFileName');
      if (await photoFile.exists()) await photoFile.delete();
    } catch (_) {
      // Abaikan kegagalan hapus berkas lokal.
    }
  }
}
