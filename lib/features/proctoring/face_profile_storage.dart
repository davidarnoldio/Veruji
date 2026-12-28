import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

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

/// Penyimpanan permanen profil wajah di direktori privat aplikasi pada perangkat.
class FaceProfileStorage {
  const FaceProfileStorage();

  static const String _dirName = 'veruji_biometrics';
  static const String _profileFileName = 'registered_face.json';
  static const String _photoFileName = 'registered_face_ref.jpg';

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

  Future<RegisteredFaceProfile?> load() async {
    final dir = await _resolveStorageDir();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}$_profileFileName');
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return RegisteredFaceProfile.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<RegisteredFaceProfile> save({
    required String ownerEmail,
    required FaceBiometricSignature signature,
    String? tempPhotoPath,
  }) async {
    final dir = await _resolveStorageDir();
    String? persistedPhotoPath;

    if (dir != null && tempPhotoPath != null && tempPhotoPath.isNotEmpty) {
      try {
        final src = File(tempPhotoPath);
        if (await src.exists()) {
          final dest = File('${dir.path}${Platform.pathSeparator}$_photoFileName');
          await src.copy(dest.path);
          persistedPhotoPath = dest.path;
        }
      } catch (_) {
        // Tetap simpan tanda tangan biometrik meski salin foto gagal.
      }
    }

    final profile = RegisteredFaceProfile(
      ownerEmail: ownerEmail,
      registeredAt: DateTime.now(),
      signature: signature,
      photoPath: persistedPhotoPath,
    );

    if (dir != null) {
      try {
        final file =
            File('${dir.path}${Platform.pathSeparator}$_profileFileName');
        await file.writeAsString(jsonEncode(profile.toJson()), flush: true);
      } catch (_) {
        // Abaikan jika penyimpanan read-only pada lingkungan uji.
      }
    }

    return profile;
  }

  Future<void> clear() async {
    final dir = await _resolveStorageDir();
    if (dir == null) return;
    try {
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
