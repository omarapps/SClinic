import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/monotonic_clock_guard.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';
import 'package:sclinic_app/data/local/database.dart';

void main() {
  test('MonotonicClockGuard detects clock rollback across 3 anchors & recovers on trusted server time', () async {
    final tempDir = await Directory.systemTemp.createTemp('sacademy_clock_test_');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final bridge = InMemoryNativeSecurityBridge();
      final hw = await HardwareFingerprintService(bridge: bridge).collect();
      final extAnchor = p.join(tempDir.path, '.scl_anchor.dat');
      final guard = MonotonicClockGuard(
        bridge: bridge,
        externalAnchorPath: extAnchor,
      );

      final t0 = DateTime.utc(2026, 11, 24, 12, 0);
      final r0 = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: t0,
      );
      expect(r0.isValid, isTrue);
      expect(File(extAnchor).existsSync(), isTrue);
      final writtenJson =
          jsonDecode(File(extAnchor).readAsStringSync()) as Map<String, dynamic>;
      expect(writtenJson['v'], equals(2));
      expect((writtenJson['sealed'] as String?)?.isNotEmpty, isTrue);

      // Clock set back 2 hours -> TAMPERED!
      final rBack = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: t0.subtract(const Duration(hours: 2)),
      );
      expect(rBack.isValid, isFalse);
      expect(rBack.rollbackMinutes, greaterThanOrEqualTo(120));

      // Tampering v2 sealed external anchor -> TAMPERED!
      await File(extAnchor).writeAsString('{"v":2,"sealed":"tampered=="}');
      final rTamperV2 = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: t0.add(const Duration(minutes: 5)),
      );
      expect(rTamperV2.isValid, isFalse);

      // Tampering legacy v1 external anchor MAC -> TAMPERED!
      await File(extAnchor).writeAsString('{"v":1,"ts":100,"mac":"bad"}');
      final rTamper = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: t0.add(const Duration(minutes: 5)),
      );
      expect(rTamper.isValid, isFalse);

      // Valid legacy v1 anchor still reads cleanly and advances/upgrades to v2.
      final legacyTs = t0.add(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000;
      final legacyMac = Hmac(
        sha256,
        utf8.encode('${hw.primaryFingerprint}|suezat:sclinic:clock:v1:5a2d8e91'),
      ).convert(utf8.encode('v1:$legacyTs')).toString();
      await File(extAnchor).writeAsString(jsonEncode({'v': 1, 'ts': legacyTs, 'mac': legacyMac}));
      final rLegacyUpgrade = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: t0.add(const Duration(minutes: 15)),
      );
      expect(rLegacyUpgrade.isValid, isTrue);
      final upgradedJson =
          jsonDecode(File(extAnchor).readAsStringSync()) as Map<String, dynamic>;
      expect(upgradedJson['v'], equals(2));

      // Trusted server timestamp heals & advances all anchors
      final tServer = t0.add(const Duration(hours: 1));
      final rHealed = await guard.checkAndAdvance(
        hw: hw,
        syncDao: db.syncDao,
        nowOverrideUtc: tServer,
        trustedServerUtc: tServer,
      );
      expect(rHealed.isValid, isTrue);
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });
}

