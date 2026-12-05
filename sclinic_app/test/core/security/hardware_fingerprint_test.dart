import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';

void main() {
  test('Single motherboard matcher ignores disk/CPU/Windows changes & OEM placeholders, rejects copied PC', () async {
    final bridge = InMemoryNativeSecurityBridge();
    final service = HardwareFingerprintService(bridge: bridge);
    final original = await service.collect();

    expect(original.nonNullComponents.length, 1);
    expect(original.nonNullComponents.containsKey(HardwareSlot.mbUuid), isTrue);
    expect(original.nonNullComponents.containsKey('disk_serial'), isFalse);
    expect(original.nonNullComponents.containsKey('win_guid'), isFalse);
    expect(original.displayDeviceCode, startsWith('SAC-'));

    // 1. Windows reinstall + SSD/CPU swap on SAME motherboard -> 1/1 match!
    bridge.setSignals({
      'mb_uuid': '11223344-5566-7788-99AA-BBCCDDEEFF00',
      'board_serial': 'CHANGED-BOARD-SERIAL',
      'cpu_id': 'AMD-RYZEN-UPGRADE',
      'disk_serial': 'SAMSUNG-990-PRO-NEW',
      'win_guid': 'NEW-WINDOWS-INSTALL-GUID',
    });
    final afterDiskAndOs = await service.collect();
    expect(afterDiskAndOs.primaryFingerprint, original.primaryFingerprint);
    final resDiskAndOs = service.match(
      licensedComponents: original.nonNullComponents,
      current: afterDiskAndOs,
    );
    expect(resDiskAndOs.isMatch, isTrue);
    expect(resDiskAndOs.totalMatched, 1);
    expect(resDiskAndOs.physicalMatched, 1);

    // 2. OEM placeholder mb_uuid -> falls back to board_serial cleanly
    bridge.setSignals({
      'mb_uuid': '03000200-0400-0500-0006-000700080009',
      'board_serial': 'REAL-BOARD-SERIAL-7788',
      'cpu_id': 'GenuineIntel|00090672',
    });
    final fallbackSnapshot = await service.collect();
    expect(fallbackSnapshot.nonNullComponents[HardwareSlot.mbUuid], isNotNull);

    // 3. Copied to a different motherboard -> FAIL
    bridge.setSignals({
      'mb_uuid': '99999999-5566-7788-99AA-BBCCDDEEFF99',
      'board_serial': 'GIGABYTE|B660|GB-112233',
      'cpu_id': 'GenuineIntel|00090672:00100800|Core i7',
    });
    final otherPc = await service.collect();
    final resOther = service.match(
      licensedComponents: original.nonNullComponents,
      current: otherPc,
    );
    expect(resOther.isMatch, isFalse);
    expect(resOther.totalMatched, 0);
  });
}

