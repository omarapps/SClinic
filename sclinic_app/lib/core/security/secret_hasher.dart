import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Password & PIN hashing helper using PBKDF2-HMAC-SHA256 (`100000` rounds),
/// with backward-compatible verification for legacy `saltHex:digestHex` rows.
abstract final class SecretHasher {
  static final Random _random = Random.secure();
  static const int defaultIterations = 100000;
  static const String _scheme = 'pbkdf2_sha256';

  static String hashSecret(String raw, {int iterations = defaultIterations}) {
    final saltBytes = Uint8List.fromList(
      List<int>.generate(16, (_) => _random.nextInt(256)),
    );
    final derived = _pbkdf2Sha256(raw, saltBytes, iterations);
    return '$_scheme\$$iterations\$${_toHex(saltBytes)}\$${_toHex(derived)}';
  }

  static bool verifySecret(String raw, String storedHash) {
    if (storedHash.startsWith('$_scheme\$')) {
      final parts = storedHash.split('\$');
      if (parts.length != 4) return false;
      final iterations = int.tryParse(parts[1]);
      if (iterations == null || iterations < 1) return false;
      final saltBytes = _fromHex(parts[2]);
      final expectedBytes = _fromHex(parts[3]);
      if (saltBytes == null || expectedBytes == null || expectedBytes.isEmpty) {
        return false;
      }
      final actual = _pbkdf2Sha256(raw, saltBytes, iterations);
      return _constantTimeBytesEqual(actual, expectedBytes);
    }

    // Legacy salted SHA-256 fallback (`saltHex:digestHex`)
    final parts = storedHash.split(':');
    if (parts.length != 2) return false;
    final saltHex = parts[0];
    final expectedDigest = parts[1];
    final actualDigest = sha256.convert(utf8.encode('$saltHex:$raw')).toString();
    return _constantTimeBytesEqual(
      utf8.encode(actualDigest),
      utf8.encode(expectedDigest),
    );
  }

  static Uint8List _pbkdf2Sha256(
    String password,
    List<int> salt,
    int iterations,
  ) {
    final hmac = Hmac(sha256, utf8.encode(password));
    final block = Uint8List(salt.length + 4);
    block.setAll(0, salt);
    block[salt.length + 3] = 1;

    var u = hmac.convert(block).bytes;
    final out = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  static bool _constantTimeBytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List? _fromHex(String hex) {
    if (hex.isEmpty || hex.length.isOdd) return null;
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final parsed = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (parsed == null) return null;
      out[i] = parsed;
    }
    return out;
  }
}
