import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/activation_challenge_codec.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/license_models.dart';
import 'package:sclinic_app/core/security/license_verifier.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';

void main() {
  test('Ed25519 LicenseVerifier validates genuine tokens, rejects tampering, expiry, and copies; round-trips SCLC1', () async {
    final ed25519 = Ed25519();
    final keyPair = await ed25519.newKeyPair();
    final pubKey = await keyPair.extractPublicKey();
    final pubB64 = base64Encode(pubKey.bytes);

    final bridge = InMemoryNativeSecurityBridge();
    final hwSvc = HardwareFingerprintService(bridge: bridge);
    final hw = await hwSvc.collect();

    final verifier = LicenseVerifier(
      fingerprintService: hwSvc,
      publicKeysBase64: {1: pubB64},
    );

    final now = DateTime.utc(2026, 11, 24, 12, 0);
    final payload = LicensePayload(
      licenseId: 'lic-test-1',
      product: 'sclinic',
      edition: LicenseEdition.pro,
      customerName: 'سنتر النور',
      licenseKeyPrefix: 'SAC-TEST',
      hwComponents: hw.nonNullComponents,
      minHwMatch: 3,
      minPhysicalMatch: 2,
      issuedAtUtc: now,
      expiresAtUtc: now.add(const Duration(days: 30)),
      offlineGraceDays: 14,
      leaseRefreshedAtUtc: now,
      tenantId: 'tenant-123',
      tenantDomain: 'alnoor.business.suezat.com',
      tenantName: 'سنتر النور',
      allowCloudSync: true,
      trialCloudOnly: false,
      maxLanNodes: 2,
    );

    final token = await LicenseVerifier.signPayload(
      payload: payload,
      keyPair: keyPair,
    );

    // 1. Valid signature & matching hardware
    final okEval = await verifier.verify(
      token: token,
      currentHardware: hw,
      nowUtc: now.add(const Duration(days: 2)),
    );
    expect(okEval.status, LicenseStatus.valid);
    expect(okEval.daysRemaining, 28);
    expect(okEval.payload?.tenantId, 'tenant-123');
    expect(okEval.payload?.tenantDomain, 'alnoor.business.suezat.com');
    expect(okEval.payload?.allowCloudSync, isTrue);
    expect(okEval.payload?.trialCloudOnly, isFalse);

    // 2. Round-trip via SCLC1 compact Base32+zlib+CRC32 code (Mobile QR -> PC)
    final compactCode = ActivationChallengeCodec.encodeCompactActivationCode(token);
    expect(compactCode, startsWith('SCLC1-'));
    expect(ActivationChallengeCodec.decodeActivationInput(compactCode), token);

    // Corrupting 1 character in SCLC1 must fail CRC-32 check
    final brokenCode = '${compactCode.substring(0, compactCode.length - 1)}Z';
    expect(
      () => ActivationChallengeCodec.decodeActivationInput(brokenCode),
      throwsA(isA<FormatException>()),
    );

    // 3. Tampering payload rejects signature
    final parts = token.split('.');
    final tamperedPayloadJson = utf8.encode(
      jsonEncode({
        ...payload.toJson(),
        'expires_at': now.add(const Duration(days: 3650)).toIso8601String(),
      }),
    );
    final tamperedToken =
        '${parts[0]}.${LicenseVerifier.encodeBase64UrlNoPad(tamperedPayloadJson)}.${parts[2]}';
    final tamperedEval = await verifier.verify(
      token: tamperedToken,
      currentHardware: hw,
      nowUtc: now,
    );
    expect(tamperedEval.status, LicenseStatus.invalidSignature);

    // 4. Offline lease expiry after offlineGraceDays
    final leaseExpired = await verifier.verify(
      token: token,
      currentHardware: hw,
      nowUtc: now.add(const Duration(days: 15)),
    );
    expect(leaseExpired.status, LicenseStatus.offlineLeaseExpired);

    // 5. Subscription expiry
    final subExpired = await verifier.verify(
      token: token,
      currentHardware: hw,
      nowUtc: now.add(const Duration(days: 31)),
    );
    expect(subExpired.status, LicenseStatus.subscriptionExpired);

    // 6. Different PC hardware mismatch
    bridge.setSignals({
      'mb_uuid': 'OTHER-MB',
      'board_serial': 'OTHER-BOARD',
      'cpu_id': 'OTHER-CPU',
      'disk_serial': 'OTHER-DISK',
      'win_guid': 'OTHER-GUID',
    });
    final otherHw = await hwSvc.collect();
    final copyEval = await verifier.verify(
      token: token,
      currentHardware: otherHw,
      nowUtc: now,
    );
    expect(copyEval.status, LicenseStatus.hardwareMismatch);

    // 7. Read-Only edition resolves to readOnlyMode (isReadOnlyExpired = true, isOperational = false)
    bridge.setSignals({
      'mb_uuid': 'MB-1',
      'board_serial': 'BOARD-1',
      'cpu_id': 'CPU-1',
      'disk_serial': 'DISK-1',
      'win_guid': 'GUID-1',
    });
    final roHw = await hwSvc.collect();
    final roToken = await LicenseVerifier.signPayload(
      payload: LicensePayload(
        licenseId: 'lic-ro',
        product: 'sclinic',
        edition: LicenseEdition.readOnly,
        customerName: 'Archive Center',
        licenseKeyPrefix: 'SAC-RO01',
        hwComponents: roHw.nonNullComponents,
        minHwMatch: 3,
        minPhysicalMatch: 2,
        issuedAtUtc: now,
        leaseRefreshedAtUtc: now,
        readOnly: true,
      ),
      keyPair: keyPair,
    );
    final roEval = await verifier.verify(
      token: roToken,
      currentHardware: roHw,
      nowUtc: now,
    );
    expect(roEval.status, LicenseStatus.readOnlyMode);
    expect(roEval.isReadOnlyExpired, isTrue);
    expect(roEval.isOperational, isFalse);
  });
}

