import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Snapshot draft jawaban yang belum terkonfirmasi server, disimpan persisten di perangkat
/// agar tidak hilang saat aplikasi force close atau koneksi terputus.
class PendingDraftItem {
  const PendingDraftItem({
    required this.sessionId,
    required this.questionId,
    required this.questionIndex,
    required this.answer,
    required this.revision,
    required this.updatedAtMs,
  });

  final String sessionId;
  final String questionId;
  final int questionIndex;
  final String answer;
  final int revision;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'questionId': questionId,
        'questionIndex': questionIndex,
        'answer': answer,
        'revision': revision,
        'updatedAtMs': updatedAtMs,
      };

  factory PendingDraftItem.fromJson(Map<String, dynamic> json) {
    return PendingDraftItem(
      sessionId: (json['sessionId'] as String?) ?? '',
      questionId: (json['questionId'] as String?) ?? '',
      questionIndex: (json['questionIndex'] as num?)?.toInt() ?? 0,
      answer: (json['answer'] as String?) ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Insiden proctoring CBT yang belum terkonfirmasi server, disimpan persisten di perangkat.
class PendingIncidentItem {
  const PendingIncidentItem({
    required this.sessionId,
    required this.incidentId,
    required this.reason,
    required this.durationMs,
  });

  final String sessionId;
  final String incidentId;
  final String reason;
  final int durationMs;

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'incidentId': incidentId,
        'reason': reason,
        'durationMs': durationMs,
      };

  factory PendingIncidentItem.fromJson(Map<String, dynamic> json) {
    return PendingIncidentItem(
      sessionId: (json['sessionId'] as String?) ?? '',
      incidentId: (json['incidentId'] as String?) ?? '',
      reason: (json['reason'] as String?) ?? '',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 3001,
    );
  }
}

/// P2-01 / SEC-015: Penyimpanan persisten terenkripsi AES-256-GCM untuk antrean
/// pending autosave & pending proctoring incidents per (UID, sessionId),
/// dengan kunci acak 256-bit terpisah domain di Android Keystore / iOS Keychain.
/// Di Flutter Web, tidak menyimpan data sensitif plaintext ke penyimpanan persisten.
class PendingSyncStorage {
  const PendingSyncStorage({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage;

  final FlutterSecureStorage? _secureStorage;

  static const String _dirName = 'veruji_pending_sync';
  static const int _envelopeVersion = 2;
  static const String _purpose = 'pending_sync';

  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Map<String, List<int>> _fallbackTestKeys = <String, List<int>>{};

  FlutterSecureStorage get _keyStore =>
      _secureStorage ?? const FlutterSecureStorage();

  String _scopeUid(String? uid) {
    final cleaned = (uid ?? '').trim();
    return cleaned.isEmpty ? 'default' : cleaned;
  }

  String _keyStorageName(String scopeUid) =>
      'veruji_pending_aes256_key_$scopeUid';

  Future<SecretKey> _getOrCreateKey(String scopeUid) async {
    final keyName = _keyStorageName(scopeUid);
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

  String _aad(String scopeUid, String sessionId) =>
      'veruji:$_purpose:$scopeUid:$sessionId:v$_envelopeVersion';

  /// Enkripsi terautentikasi AES-256-GCM terikat (UID, sessionId, purpose, version).
  Future<String> encryptRecord({
    required String plaintext,
    required String sessionId,
    String? uid,
  }) async {
    final scopeUid = _scopeUid(uid);
    final secretKey = await _getOrCreateKey(scopeUid);
    final nonce = _aesGcm.newNonce();
    final secretBox = await _aesGcm.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
      nonce: nonce,
      aad: utf8.encode(_aad(scopeUid, sessionId)),
    );
    return jsonEncode({
      'v': _envelopeVersion,
      'alg': 'AES-256-GCM',
      'purpose': _purpose,
      'uid': scopeUid,
      'sessionId': sessionId,
      'nonce': base64Url.encode(secretBox.nonce),
      'ct': base64Url.encode(secretBox.cipherText),
      'mac': base64Url.encode(secretBox.mac.bytes),
    });
  }

  /// Dekripsi & verifikasi integritas AES-256-GCM.
  /// Menolak ciphertext yang dimodifikasi, UID berbeda, atau sessionId berbeda.
  Future<String?> decryptRecord({
    required String encoded,
    required String sessionId,
    String? uid,
  }) async {
    try {
      final scopeUid = _scopeUid(uid);
      final parsed = jsonDecode(encoded) as Map<String, dynamic>;
      if (parsed['v'] != _envelopeVersion ||
          parsed['alg'] != 'AES-256-GCM' ||
          parsed['purpose'] != _purpose ||
          parsed['uid'] != scopeUid ||
          parsed['sessionId'] != sessionId) {
        return null;
      }
      final secretKey = await _getOrCreateKey(scopeUid);
      final secretBox = SecretBox(
        base64Url.decode(parsed['ct'] as String),
        nonce: base64Url.decode(parsed['nonce'] as String),
        mac: Mac(base64Url.decode(parsed['mac'] as String)),
      );
      final plainBytes = await _aesGcm.decrypt(
        secretBox,
        secretKey: secretKey,
        aad: utf8.encode(_aad(scopeUid, sessionId)),
      );
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _resolveDir() async {
    if (kIsWeb) return null;
    try {
      final candidate = (Platform.isAndroid || Platform.isIOS)
          ? Directory(
              '${Directory.systemTemp.parent.path}${Platform.pathSeparator}$_dirName',
            )
          : Directory(
              '${Directory.systemTemp.path}${Platform.pathSeparator}$_dirName',
            );
      if (!await candidate.exists()) {
        await candidate.create(recursive: true);
      }
      return candidate;
    } catch (_) {
      return null;
    }
  }

  String _encryptedFileName(String sessionId, String? uid) {
    final safeUid = _scopeUid(uid).replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeSid = sessionId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'sync_${safeUid}_$safeSid.gcm';
  }

  String _legacyPlaintextFileName(String sessionId) {
    final cleaned = sessionId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'sync_$cleaned.json';
  }

  Future<({List<PendingDraftItem> drafts, List<PendingIncidentItem> incidents})>
      loadForSession(String sessionId, {String? uid}) async {
    final dir = await _resolveDir();
    if (dir == null || sessionId.isEmpty) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }

    final encFile = File(
      '${dir.path}${Platform.pathSeparator}${_encryptedFileName(sessionId, uid)}',
    );
    if (await encFile.exists()) {
      try {
        final raw = await encFile.readAsString();
        final plain = await decryptRecord(
          encoded: raw,
          sessionId: sessionId,
          uid: uid,
        );
        if (plain == null) {
          return (
            drafts: const <PendingDraftItem>[],
            incidents: const <PendingIncidentItem>[],
          );
        }
        return _parsePayload(plain);
      } catch (_) {
        return (
          drafts: const <PendingDraftItem>[],
          incidents: const <PendingIncidentItem>[],
        );
      }
    }

    // Migrasi aman & idempoten dari format plaintext legacy (.json) ke AES-256-GCM (.gcm).
    // Hanya hapus berkas plaintext SETELAH penulisan terenkripsi berhasil!
    final legacyFile = File(
      '${dir.path}${Platform.pathSeparator}${_legacyPlaintextFileName(sessionId)}',
    );
    if (!await legacyFile.exists()) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }
    try {
      final legacyRaw = await legacyFile.readAsString();
      final parsed = _parsePayload(legacyRaw);
      final encrypted = await encryptRecord(
        plaintext: legacyRaw,
        sessionId: sessionId,
        uid: uid,
      );
      await encFile.writeAsString(encrypted, flush: true);
      await legacyFile.delete();
      return parsed;
    } catch (_) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }
  }

  ({List<PendingDraftItem> drafts, List<PendingIncidentItem> incidents})
      _parsePayload(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final drafts = (decoded['drafts'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PendingDraftItem.fromJson)
        .toList(growable: false);
    final incidents = (decoded['incidents'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PendingIncidentItem.fromJson)
        .toList(growable: false);
    return (drafts: drafts, incidents: incidents);
  }

  Future<void> saveForSession({
    required String sessionId,
    required List<PendingDraftItem> drafts,
    required List<PendingIncidentItem> incidents,
    String? uid,
  }) async {
    final dir = await _resolveDir();
    if (dir == null || sessionId.isEmpty) return;
    final encFile = File(
      '${dir.path}${Platform.pathSeparator}${_encryptedFileName(sessionId, uid)}',
    );
    final legacyFile = File(
      '${dir.path}${Platform.pathSeparator}${_legacyPlaintextFileName(sessionId)}',
    );
    try {
      if (drafts.isEmpty && incidents.isEmpty) {
        if (await encFile.exists()) await encFile.delete();
        if (await legacyFile.exists()) await legacyFile.delete();
        return;
      }
      final payload = jsonEncode({
        'drafts': drafts.map((d) => d.toJson()).toList(),
        'incidents': incidents.map((i) => i.toJson()).toList(),
      });
      final encrypted = await encryptRecord(
        plaintext: payload,
        sessionId: sessionId,
        uid: uid,
      );
      await encFile.writeAsString(encrypted, flush: true);
      if (await legacyFile.exists()) {
        await legacyFile.delete();
      }
    } catch (_) {
      // Abaikan jika filesystem read-only pada lingkungan uji.
    }
  }

  Future<void> clearForSession(String sessionId, {String? uid}) async {
    await saveForSession(
      sessionId: sessionId,
      drafts: const <PendingDraftItem>[],
      incidents: const <PendingIncidentItem>[],
      uid: uid,
    );
  }

  /// Menghapus kunci enkripsi dan seluruh berkas pending milik UID saat logout/hapus akun.
  Future<void> clearAllForUser(String? uid) async {
    final scopeUid = _scopeUid(uid);
    try {
      await _keyStore.delete(key: _keyStorageName(scopeUid));
    } catch (_) {}
    _fallbackTestKeys.remove(_keyStorageName(scopeUid));
    final dir = await _resolveDir();
    if (dir == null) return;
    final safeUid = scopeUid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    try {
      await for (final entity in dir.list()) {
        if (entity is File &&
            entity.path.contains('sync_${safeUid}_')) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }
}
