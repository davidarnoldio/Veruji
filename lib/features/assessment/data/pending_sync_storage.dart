import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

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

/// Penyimpanan persisten lokal untuk antrean pending autosave & pending proctoring incidents
/// per sesi (memakai direktori privat aplikasi seperti FaceProfileStorage, tanpa dependency baru).
class PendingSyncStorage {
  const PendingSyncStorage();

  static const String _dirName = 'veruji_pending_sync';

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

  String _safeFileName(String sessionId) {
    final cleaned = sessionId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'sync_$cleaned.json';
  }

  Future<({List<PendingDraftItem> drafts, List<PendingIncidentItem> incidents})>
      loadForSession(String sessionId) async {
    final dir = await _resolveDir();
    if (dir == null || sessionId.isEmpty) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(sessionId)}',
    );
    if (!await file.exists()) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }
    try {
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final drafts = (decoded['drafts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PendingDraftItem.fromJson)
          .toList(growable: false);
      final incidents = (decoded['incidents'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PendingIncidentItem.fromJson)
          .toList(growable: false);
      return (drafts: drafts, incidents: incidents);
    } catch (_) {
      return (
        drafts: const <PendingDraftItem>[],
        incidents: const <PendingIncidentItem>[],
      );
    }
  }

  Future<void> saveForSession({
    required String sessionId,
    required List<PendingDraftItem> drafts,
    required List<PendingIncidentItem> incidents,
  }) async {
    final dir = await _resolveDir();
    if (dir == null || sessionId.isEmpty) return;
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(sessionId)}',
    );
    try {
      if (drafts.isEmpty && incidents.isEmpty) {
        if (await file.exists()) await file.delete();
        return;
      }
      await file.writeAsString(
        jsonEncode({
          'drafts': drafts.map((d) => d.toJson()).toList(),
          'incidents': incidents.map((i) => i.toJson()).toList(),
        }),
        flush: true,
      );
    } catch (_) {
      // Abaikan jika filesystem read-only pada lingkungan uji.
    }
  }

  Future<void> clearForSession(String sessionId) async {
    await saveForSession(
      sessionId: sessionId,
      drafts: const <PendingDraftItem>[],
      incidents: const <PendingIncidentItem>[],
    );
  }
}
