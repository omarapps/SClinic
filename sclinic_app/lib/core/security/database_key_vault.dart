import 'dart:typed_data';

import 'package:sbs_erp_security/sbs_erp_security.dart' as shared;

import 'hardware_fingerprint_service.dart';
import 'native_security_bridge.dart';

export 'package:sbs_erp_security/sbs_erp_security.dart'
    show
        DatabaseLockedDifferentHardwareException,
        InvalidRecoveryKeyException,
        VaultInitializationResult;

/// Dual-wrapped SQLCipher DEK vault configured for SClinic (`sclinic.keystore.json`).
class DatabaseKeyVault extends shared.DatabaseKeyVault {
  DatabaseKeyVault({
    shared.NativeSecurityBridge? bridge,
    shared.HardwareFingerprintService? fingerprintService,
    super.pbkdf2Iterations = 600000,
    super.uuid,
  }) : super(
          config: defaultConfig,
          bridge: bridge ?? MethodChannelNativeSecurityBridge(),
          fingerprintService:
              fingerprintService ?? HardwareFingerprintService(bridge: bridge),
        );

  static const String keystoreFileName = 'sclinic.keystore.json';

  static const shared.DatabaseKeyVaultConfig defaultConfig =
      shared.DatabaseKeyVaultConfig(
    keystoreFileName: keystoreFileName,
    dpapiEntropyLabel: 'sclinic:vault:dpapi:v1',
    recoveryKeyPrefix: 'SCL-REC',
  );

  static String bytesToHex(List<int> bytes) =>
      shared.DatabaseKeyVault.bytesToHex(bytes);

  static Uint8List hexToBytes(String hex) =>
      shared.DatabaseKeyVault.hexToBytes(hex);
}
