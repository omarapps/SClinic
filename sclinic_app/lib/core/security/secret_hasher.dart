import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Salted SHA-256 hashing & verification helper (`saltHex:digestHex`).
abstract final class SecretHasher {
  static final Random _random = Random.secure();

  static String hashSecret(String raw) {
    final saltBytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final saltHex =
        saltBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final digest = sha256.convert(utf8.encode('$saltHex:$raw')).toString();
    return '$saltHex:$digest';
  }

  static bool verifySecret(String raw, String storedHash) {
    final parts = storedHash.split(':');
    if (parts.length != 2) return false;
    final saltHex = parts[0];
    final expectedDigest = parts[1];
    final actualDigest = sha256.convert(utf8.encode('$saltHex:$raw')).toString();
    return actualDigest == expectedDigest;
  }
}
