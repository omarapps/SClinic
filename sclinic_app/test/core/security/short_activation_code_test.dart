import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/activation_challenge_codec.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/lead_telemetry_service.dart';
import 'package:sclinic_app/core/security/license_models.dart';
import 'package:sclinic_app/core/security/license_verifier.dart';
import 'package:sclinic_app/core/security/short_activation_code_codec.dart';

String _testEncodeShortCode({
  required String secret,
  required String canonicalMbId,
  required LicenseEdition edition,
  required int maxLanNodes,
  required DateTime issuedAtUtc,
  DateTime? expiresAtUtc,
  required bool allowCloudSync,
  int? offlineGraceDays,
}) {
  const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  final epochUtc = DateTime.utc(2026, 1, 1);
  const editionToCode = {
    LicenseEdition.trial: 0,
    LicenseEdition.singleLocal: 1,
    LicenseEdition.multiLocal: 2,
    LicenseEdition.cloud: 3,
    LicenseEdition.limited: 4,
    LicenseEdition.readOnly: 5,
    LicenseEdition.standard: 6,
    LicenseEdition.pro: 7,
    LicenseEdition.enterprise: 8,
  };
  int toEpochDay(DateTime dt) {
    final diffSec =
        (dt.toUtc().millisecondsSinceEpoch - epochUtc.millisecondsSinceEpoch) ~/
            1000;
    return (diffSec / 86400).floor().clamp(0, 65535);
  }

  final mb = canonicalMbId.trim().toLowerCase();
  final editionCode = editionToCode[edition] ?? 1;
  final issuedDay = toEpochDay(issuedAtUtc);
  final expiryDay =
      expiresAtUtc != null ? toEpochDay(expiresAtUtc).clamp(1, 65535) : 0;
  final grace = offlineGraceDays != null ? offlineGraceDays.clamp(1, 127) : 0;
  final flagsByte = (allowCloudSync ? 0x80 : 0x00) | grace;

  final header = Uint8List(7);
  header[0] = (1 << 4) | (editionCode & 0x0F);
  header[1] = maxLanNodes.clamp(0, 255);
  header[2] = (issuedDay >> 8) & 0xFF;
  header[3] = issuedDay & 0xFF;
  header[4] = (expiryDay >> 8) & 0xFF;
  header[5] = expiryDay & 0xFF;
  header[6] = flagsByte;

  final prefix = utf8.encode('SAC-SHORT-V1|$mb|');
  final msg = Uint8List(prefix.length + header.length)
    ..setRange(0, prefix.length, prefix)
    ..setRange(prefix.length, prefix.length + header.length, header);
  final mac8 = Hmac(sha256, utf8.encode(secret)).convert(msg).bytes.sublist(0, 8);
  final raw15 = Uint8List(15)
    ..setRange(0, 7, header)
    ..setRange(7, 15, mac8);

  final out = StringBuffer();
  var buffer = 0;
  var bitsLeft = 0;
  for (final b in raw15) {
    buffer = (buffer << 8) | b;
    bitsLeft += 8;
    while (bitsLeft >= 5) {
      bitsLeft -= 5;
      out.write(alphabet[(buffer >> bitsLeft) & 0x1F]);
    }
  }
  if (bitsLeft > 0) {
    out.write(alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
  }
  return ShortActivationCodeCodec.normalizeFormatted('S${out.toString()}');
}

void main() {
  const testSecret = 'test-short-secret-key-32-bytes!!';
  final mbA = List.filled(64, 'a').join();
  final mbB = List.filled(64, '9').join();

  final hwA = HardwareSnapshot(
    components: {'mb_uuid': mbA},
    primaryFingerprint: mbA,
    displayDeviceCode: 'AAAA-AAAA',
  );
  final hwB = HardwareSnapshot(
    components: {'mb_uuid': mbB},
    primaryFingerprint: mbB,
    displayDeviceCode: '9999-9999',
  );

  test('ShortActivationCodeCodec round-trips 25-char code, matches PHP golden vector, normalizes typos, and enforces motherboard binding', () async {
    final codec = ShortActivationCodeCodec(secret: testSecret);

    final code = _testEncodeShortCode(
      secret: testSecret,
      canonicalMbId: mbA,
      edition: LicenseEdition.multiLocal,
      maxLanNodes: 5,
      issuedAtUtc: DateTime.utc(2026, 11, 26),
      expiresAtUtc: DateTime.utc(2027, 11, 26),
      allowCloudSync: false,
      offlineGraceDays: 30,
    );

    // Must match PHP ShortActivationCodeService byte-for-byte
    expect(code, equals('S282G-2J82P-RFF0X-KQHMP-KWRG5'));
    expect(code.length, equals(29)); // 25 chars + 4 hyphens
    expect(ShortActivationCodeCodec.looksLikeShortCode(code), isTrue);
    expect(ActivationChallengeCodec.decodeActivationInput(code.toLowerCase().replaceAll('-', ' ')), equals(code));

    // Crockford typo alias check (0->o, 1->i/l)
    final typoVariant = code
        .toLowerCase()
        .replaceAll('-', '')
        .replaceFirst('0', 'o')
        .replaceFirst('1', 'l');
    final verified = codec.verifyAndDecode(
      code: typoVariant,
      currentHardware: hwA,
      customerNameFallback: 'سنتر النور',
    );
    expect(verified, isNotNull);
    expect(verified!.edition, equals(LicenseEdition.multiLocal));
    expect(verified.maxLanNodes, equals(5));
    expect(verified.allowCloudSync, isFalse);
    expect(verified.offlineGraceDays, equals(30));
    expect(verified.customerName, equals('سنتر النور'));

    // Wrong motherboard MUST fail verification
    expect(
      codec.verifyAndDecode(code: code, currentHardware: hwB),
      isNull,
    );

    // Tampered character MUST fail verification
    final tamperedChar = code[code.length - 1] == 'A' ? 'B' : 'A';
    final tampered = code.substring(0, code.length - 1) + tamperedChar;
    expect(
      codec.verifyAndDecode(code: tampered, currentHardware: hwA),
      isNull,
    );

    // Full LicenseVerifier integration
    final verifier = LicenseVerifier(shortCodeCodec: codec);
    final eval = await verifier.verify(
      token: code,
      currentHardware: hwA,
      nowUtc: DateTime.utc(2026, 12, 1),
      customerNameFallback: 'سنتر النور',
    );
    expect(eval.status, equals(LicenseStatus.valid));
    expect(eval.payload?.edition, equals(LicenseEdition.multiLocal));
    expect(eval.payload?.maxLanNodes, equals(5));

    // Expired short code transitions to subscriptionExpired
    final expiredEval = await verifier.verify(
      token: code,
      currentHardware: hwA,
      nowUtc: DateTime.utc(2028, 1, 1),
    );
    expect(expiredEval.status, equals(LicenseStatus.subscriptionExpired));
  });

  test('buildMobileQrUrl embeds onboarding organization, email, phone and expected devices', () {
    const profile = TrialLeadProfile(
      organizationName: 'سنتر النور التعليمي',
      email: 'owner@alnoor.test',
      phone: '01001234567',
      expectedDevices: 3,
      synced: true,
    );
    final url = ActivationChallengeCodec.buildMobileQrUrl(
      portalBaseUrl: 'https://activation.suezat.com',
      hw: hwA,
      appVersion: '1.0.0',
      profile: profile,
    );
    final uri = Uri.parse(url);
    expect(uri.host, equals('activation.suezat.com'));
    expect(uri.path, equals('/sclinic'));
    final reqParam = uri.queryParameters['req']!;
    final decoded = jsonDecode(
      utf8.decode(LicenseVerifier.decodeBase64UrlNoPad(reqParam)),
    ) as Map<String, dynamic>;
    expect(decoded['on'], equals('سنتر النور التعليمي'));
    expect(decoded['em'], equals('owner@alnoor.test'));
    expect(decoded['ph'], equals('01001234567'));
    expect(decoded['ed'], equals(3));
  });
}

