import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/license_api_client.dart';
import 'package:sclinic_app/core/security/license_manager.dart';
import 'package:sclinic_app/core/security/license_models.dart';
import 'package:sclinic_app/core/security/license_policy_guard.dart';
import 'package:sclinic_app/core/security/license_verifier.dart';
import 'package:sclinic_app/core/security/monotonic_clock_guard.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';

void main() {
  test('LicensePolicyGuard enforces Dual-Cap trial patient limit and LAN node limit', () async {
    final tempDir = await Directory.systemTemp.createTemp('sclinic_guard_test_');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      await DatabaseSeeder(db).seedIfEmpty();

      final keyPair = await Ed25519().newKeyPair();
      final pubB64 = base64Encode((await keyPair.extractPublicKey()).bytes);

      final bridge = InMemoryNativeSecurityBridge();
      final hwSvc = HardwareFingerprintService(bridge: bridge);
      final hw = await hwSvc.collect();

      final manager = LicenseManager(
        fingerprintService: hwSvc,
        verifier: LicenseVerifier(
          fingerprintService: hwSvc,
          publicKeysBase64: {1: pubB64},
        ),
        clockGuard: MonotonicClockGuard(
          bridge: bridge,
          externalAnchorPath: p.join(tempDir.path, '.scl_anchor.dat'),
        ),
        apiClient: LicenseApiClient(),
        dataDirPath: tempDir.path,
        backupLicensePath: p.join(tempDir.path, 'backup.lic'),
      );

      final now = DateTime.now().toUtc();
      final token = await LicenseVerifier.signPayload(
        keyPair: keyPair,
        payload: LicensePayload(
          licenseId: 'trial-1',
          product: 'sclinic',
          edition: LicenseEdition.trial,
          customerName: 'Trial Center',
          licenseKeyPrefix: 'TRIAL',
          hwComponents: hw.nonNullComponents,
          minHwMatch: 3,
          minPhysicalMatch: 2,
          issuedAtUtc: now,
          expiresAtUtc: now.add(const Duration(days: 14)),
          offlineGraceDays: 14,
          leaseRefreshedAtUtc: now,
          maxPatients: 2,
          maxAppointments: 5,
          maxTransactions: 5,
          maxLanNodes: 0,
        ),
      );
      await manager.activateFromTokenOrCode(input: token, db: db, syncDao: db.syncDao);

      final guard = LicensePolicyGuard(manager: manager, db: db);

      // Within quota -> allowed
      await guard.assertCanWrite(action: LicenseAction.patient);

      // LAN node pairing in trial (maxLanNodes: 0) -> blocked
      await expectLater(
        () => guard.assertCanPairLanNode(0),
        throwsA(isA<LicenseRestrictedException>()),
      );

      // Insert 2 patients to reach Dual-Cap patient limit (2)
      for (var i = 1; i <= 2; i++) {
        await db.into(db.patients).insert(
              PatientsCompanion.insert(
                uuid: 'pat-$i',
                patientCode: 'PAT-$i',
                nameAr: 'مريض $i',
                phone: '0100000000$i',
              ),
            );
      }

      // Next write -> blocked with LicenseRestrictedException(quotaExceeded)
      await expectLater(
        () => guard.assertCanWrite(action: LicenseAction.patient),
        throwsA(
          isA<LicenseRestrictedException>().having(
            (e) => e.status,
            'status',
            LicenseStatus.quotaExceeded,
          ),
        ),
      );
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });
}

