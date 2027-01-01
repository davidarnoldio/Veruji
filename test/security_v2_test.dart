import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:langkah_karier/features/assessment/data/pending_sync_storage.dart';
import 'package:langkah_karier/features/proctoring/face_profile_storage.dart';

void main() {
  group('SEC-015: FaceProfileStorage AES-256-GCM authenticated encryption', () {
    const storage = FaceProfileStorage();

    test('round-trip encrypts with unique nonces, verifies MAC, and isolates UIDs', () async {
      const payload = '{"ownerEmail":"alice@example.com","score":1}';

      final env1 = await storage.encryptEnvelope(payload, 'uid_alice');
      final env2 = await storage.encryptEnvelope(payload, 'uid_alice');

      // Ciphertext must not contain plaintext and must use unique random nonces.
      expect(env1.contains('alice@example.com'), isFalse);
      expect(env1, isNot(equals(env2)));

      final decoded1 = jsonDecode(env1) as Map<String, dynamic>;
      expect(decoded1['v'], 2);
      expect(decoded1['alg'], 'AES-256-GCM');
      expect(decoded1['uid'], 'uid_alice');

      // Legitimate owner decrypts cleanly.
      final plain = await storage.decryptEnvelope(env1, 'uid_alice');
      expect(plain, equals(payload));

      // Different UID cannot decrypt Alice's ciphertext.
      final wrongUid = await storage.decryptEnvelope(env1, 'uid_bob');
      expect(wrongUid, isNull);

      // Tampered ciphertext fails GCM authentication tag check.
      final tamperedMap = Map<String, dynamic>.from(decoded1);
      final ctBytes = base64Url.decode(tamperedMap['ct'] as String);
      ctBytes[0] ^= 0xFF;
      tamperedMap['ct'] = base64Url.encode(ctBytes);
      final tamperedResult = await storage.decryptEnvelope(
        jsonEncode(tamperedMap),
        'uid_alice',
      );
      expect(tamperedResult, isNull);
    });
  });

  group('P2-01 / SEC-015: PendingSyncStorage AES-256-GCM authenticated encryption', () {
    const pendingStorage = PendingSyncStorage();

    test('binds ciphertext to (UID, sessionId, purpose) and rejects tampering or cross-session/UID replay', () async {
      const draftPayload = '{"drafts":[{"questionId":"q1","answer":"Secret exam answer"}]}';

      final enc1 = await pendingStorage.encryptRecord(
        plaintext: draftPayload,
        sessionId: 'sess_100',
        uid: 'uid_alice',
      );
      final enc2 = await pendingStorage.encryptRecord(
        plaintext: draftPayload,
        sessionId: 'sess_100',
        uid: 'uid_alice',
      );

      expect(enc1.contains('Secret exam answer'), isFalse);
      expect(enc1, isNot(equals(enc2)));

      // Legitimate owner + session decrypts cleanly.
      final plain = await pendingStorage.decryptRecord(
        encoded: enc1,
        sessionId: 'sess_100',
        uid: 'uid_alice',
      );
      expect(plain, equals(draftPayload));

      // Wrong UID rejected.
      final wrongUid = await pendingStorage.decryptRecord(
        encoded: enc1,
        sessionId: 'sess_100',
        uid: 'uid_bob',
      );
      expect(wrongUid, isNull);

      // Wrong sessionId rejected.
      final wrongSession = await pendingStorage.decryptRecord(
        encoded: enc1,
        sessionId: 'sess_999',
        uid: 'uid_alice',
      );
      expect(wrongSession, isNull);

      // Modified ciphertext rejected by GCM MAC.
      final map = jsonDecode(enc1) as Map<String, dynamic>;
      final ct = base64Url.decode(map['ct'] as String);
      ct[0] ^= 0x55;
      map['ct'] = base64Url.encode(ct);
      final tampered = await pendingStorage.decryptRecord(
        encoded: jsonEncode(map),
        sessionId: 'sess_100',
        uid: 'uid_alice',
      );
      expect(tampered, isNull);
    });
  });
}
