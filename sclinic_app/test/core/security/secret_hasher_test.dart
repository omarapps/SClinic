import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/secret_hasher.dart';

void main() {
  test('hashes secrets with PBKDF2-HMAC-SHA256 (100000 rounds) and unique salts', () {
    final h1 = SecretHasher.hashSecret('Clinic!Pin#987');
    final h2 = SecretHasher.hashSecret('Clinic!Pin#987');

    expect(h1, startsWith('pbkdf2_sha256\$100000\$'));
    expect(h2, startsWith('pbkdf2_sha256\$100000\$'));
    expect(h1, isNot(equals(h2)));

    expect(SecretHasher.verifySecret('Clinic!Pin#987', h1), isTrue);
    expect(SecretHasher.verifySecret('0000', h1), isFalse);
  });

  test('remains backward-compatible with legacy saltHex:sha256 hashes', () {
    const salt = 'fedcba9876543210fedcba9876543210';
    final legacyDigest = sha256.convert(utf8.encode('$salt:2468')).toString();
    final legacyStored = '$salt:$legacyDigest';

    expect(SecretHasher.verifySecret('2468', legacyStored), isTrue);
    expect(SecretHasher.verifySecret('1111', legacyStored), isFalse);
  });
}
