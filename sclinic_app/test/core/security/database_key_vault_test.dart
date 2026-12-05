import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/database_key_vault.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';

void main() {
  test('DatabaseKeyVault supports DPAPI unlock, Windows C: format survival, and new-PC recovery key', () async {
    final tempDir = await Directory.systemTemp.createTemp('sacademy_vault_test_');
    try {
      final bridge = InMemoryNativeSecurityBridge();
      final hwSvc = HardwareFingerprintService(bridge: bridge);
      final vault = DatabaseKeyVault(
        bridge: bridge,
        fingerprintService: hwSvc,
        pbkdf2Iterations: 1000, // Fast iterations in unit test
      );

      final hw1 = await hwSvc.collect();
      final init = await vault.initializeNewVault(
        dataDirPath: tempDir.path,
        hw: hw1,
        activeLicenseId: 'lic-uuid-1',
      );
      expect(init.recoveryKey, startsWith('SCL-REC-'));

      // 1. Normal daily DPAPI unlock
      final dek1 = await vault.unlockDek(
        dataDirPath: tempDir.path,
        hw: hw1,
        activeLicenseId: 'lic-uuid-1',
      );
      expect(DatabaseKeyVault.bytesToHex(dek1), init.dekHex);

      // 2. Simulate C: Windows format (DPAPI fails, win_guid changes, physical MB/CPU/disk same)
      bridge.rotateDpapiMachineSecret('fresh-windows-dpapi-key');
      bridge.setSignals({
        'mb_uuid': '11223344-5566-7788-99AA-BBCCDDEEFF00',
        'board_serial': 'ASUS|PRIME-Z690|BSN-99887766',
        'cpu_id': 'GenuineIntel|00090672:00100800|Core i7',
        'disk_serial': 'NVME-WD-BLACK-55443322',
        'win_guid': 'BRAND-NEW-WIN-GUID',
      });
      final hwAfterFormat = await hwSvc.collect();
      final dekAfterFormat = await vault.unlockDek(
        dataDirPath: tempDir.path,
        hw: hwAfterFormat,
        activeLicenseId: 'lic-uuid-1',
      );
      expect(DatabaseKeyVault.bytesToHex(dekAfterFormat), init.dekHex);

      // 3. Simulate copying folder to a completely different PC -> blocked without Recovery Key
      bridge.rotateDpapiMachineSecret('other-pc-dpapi-key');
      bridge.setSignals({
        'mb_uuid': 'OTHER-MB',
        'board_serial': 'OTHER-BOARD',
        'cpu_id': 'OTHER-CPU',
        'disk_serial': 'OTHER-DISK',
        'win_guid': 'OTHER-GUID',
      });
      final otherHw = await hwSvc.collect();
      await expectLater(
        () => vault.unlockDek(
          dataDirPath: tempDir.path,
          hw: otherHw,
          activeLicenseId: 'lic-uuid-1',
        ),
        throwsA(isA<DatabaseLockedDifferentHardwareException>()),
      );

      // 4. Wrong recovery key rejected
      await expectLater(
        () => vault.unlockWithRecoveryKey(
          dataDirPath: tempDir.path,
          recoveryKey: 'SCL-REC-AAAA-BBBB-CCCC-DDDD',
          hw: otherHw,
        ),
        throwsA(isA<InvalidRecoveryKeyException>()),
      );

      // 5. Correct recovery key unlocks & re-binds to the new authorized PC
      final recoveredDek = await vault.unlockWithRecoveryKey(
        dataDirPath: tempDir.path,
        recoveryKey: init.recoveryKey,
        hw: otherHw,
        activeLicenseId: 'lic-uuid-1',
      );
      expect(DatabaseKeyVault.bytesToHex(recoveredDek), init.dekHex);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}

