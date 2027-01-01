import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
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
}
