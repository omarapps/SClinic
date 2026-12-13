import 'package:sbs_erp_security/sbs_erp_security.dart' as shared;

import 'native_security_bridge.dart';

export 'package:sbs_erp_security/sbs_erp_security.dart'
    show HardwareMatchResult, HardwareSlot, HardwareSnapshot;

/// Collects live Win32 hardware identifiers via [NativeSecurityBridge] using
/// SClinic's canonical hardware salts & domain separation labels.
class HardwareFingerprintService extends shared.HardwareFingerprintService {
  HardwareFingerprintService({
    shared.NativeSecurityBridge? bridge,
    super.deviceInfo,
  }) : super(
          config: defaultConfig,
          bridge: bridge ?? MethodChannelNativeSecurityBridge(),
        );

  static const shared.HardwareFingerprintConfig defaultConfig =
      shared.HardwareFingerprintConfig(
    pepper: 'suezat:sclinic:hw:pepper:v1:3a8c1f5e',
    hwEnvelopeNoncePrefix: 'sclinic:hw_envelope:v1:',
    hwEnvelopeInfo: 'SClinic-DEK-HW-Wrap',
    slotHashPrefix: 'sclinic:hw:v1:',
    displayCodePrefix: 'SAC',
  );
}
