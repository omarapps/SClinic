// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'hardware_fingerprint_service.dart';
import 'native_security_bridge.dart';

class DatabaseLockedDifferentHardwareException implements Exception {
  const DatabaseLockedDifferentHardwareException(this.message);
  final String message;

  @override
  String toString() => 'DatabaseLockedDifferentHardwareException: $message';
}

class InvalidRecoveryKeyException implements Exception {
  const InvalidRecoveryKeyException(this.message);
  final String message;

  @override
  String toString() => 'InvalidRecoveryKeyException: $message';
}

class VaultInitializationResult {
  const VaultInitializationResult({
    required this.dekBytes,
    required this.dekHex,
    required this.recoveryKey,
    required this.vaultId,
  });

  final Uint8List dekBytes;
  final String dekHex;
  final String recoveryKey;
  final String vaultId;
}

/// Manages Dual-Wrapped SQLCipher Data Encryption Keys (`DEK`) (`RFC-SAC-008` §3.1).
///
/// Three envelopes live in `<dataDir>/sclinic.keystore.json`:
/// 1. `dpapi_envelope` — Fast silent daily unlock on the same PC + Windows install.
/// 2. `hw_license_envelope` — AES-256-GCM bound to physical hardware + licenseId
///    (survives formatting `C:` / reinstalling Windows on the SAME machine).
/// 3. `recovery_envelope` — AES-256-GCM + PBKDF2-HMAC-SHA256 (600k iterations)
///    under the Owner's 24-char Emergency Recovery Key (`SCL-REC-...`), enabling
///    disaster recovery onto a licensed replacement PC.
class DatabaseKeyVault {
  DatabaseKeyVault({
    NativeSecurityBridge? bridge,
    HardwareFingerprintService? fingerprintService,
    int pbkdf2Iterations = 600000,
    Uuid? uuid,
  })  : _bridge = bridge ?? MethodChannelNativeSecurityBridge(),
        _fingerprintService = fingerprintService ??
            HardwareFingerprintService(bridge: bridge),
        _pbkdf2Iterations = pbkdf2Iterations,
        _uuid = uuid ?? const Uuid();

  static const String keystoreFileName = 'sclinic.keystore.json';
  static const String _dpapiEntropyLabel = 'sclinic:vault:dpapi:v1';
  static const String _crockfordAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

  final NativeSecurityBridge _bridge;
  final HardwareFingerprintService _fingerprintService;
  final int _pbkdf2Iterations;
  final Uuid _uuid;

  final AesGcm _aesGcm = AesGcm.with256bits();

  File keystoreFileIn(String dataDirPath) =>
      File(p.join(dataDirPath, keystoreFileName));

  Future<bool> hasVault(String dataDirPath) =>
      keystoreFileIn(dataDirPath).exists();

  /// Generates a fresh 256-bit DEK and Emergency Recovery Key, wraps them in all
  /// available envelopes, and persists `sclinic.keystore.json`.
  Future<VaultInitializationResult> initializeNewVault({
    required String dataDirPath,
    required HardwareSnapshot hw,
    String? activeLicenseId,
  }) async {
    final rng = Random.secure();
    final dekBytes =
        Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
    final recoveryKey = _generateRecoveryKey(rng);
    final vaultId = _uuid.v4();

    final dpapiEnvelope = await _wrapWithDpapi(dekBytes, hw);
    final hwEnvelope = (activeLicenseId != null && activeLicenseId.isNotEmpty)
        ? await _wrapWithHardware(dekBytes, hw, activeLicenseId)
        : null;
    final recoveryEnvelope = await _wrapWithRecoveryKey(dekBytes, recoveryKey);

    final jsonMap = <String, dynamic>{
      'version': 1,
      'vault_id': vaultId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'dpapi_envelope': dpapiEnvelope,
      'hw_license_envelope': ?hwEnvelope,
      'recovery_envelope': recoveryEnvelope,
    };

    await _writeKeystore(keystoreFileIn(dataDirPath), jsonMap);

    return VaultInitializationResult(
      dekBytes: dekBytes,
      dekHex: bytesToHex(dekBytes),
      recoveryKey: recoveryKey,
      vaultId: vaultId,
    );
  }

  /// Attempts silent daily unlock via `dpapi_envelope`, falling back to
  /// `hw_license_envelope` if Windows was reinstalled on the same physical PC.
  Future<Uint8List> unlockDek({
    required String dataDirPath,
    required HardwareSnapshot hw,
    String? activeLicenseId,
  }) async {
    final file = keystoreFileIn(dataDirPath);
    if (!await file.exists()) {
      throw StateError('Keystore file missing at ${file.path}');
    }
    final map =
        Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map);

    // 1. Try DPAPI envelope
    final dpapiEnv = map['dpapi_envelope']?.toString();
    if (dpapiEnv != null && dpapiEnv.isNotEmpty) {
      try {
        return await _unwrapWithDpapi(dpapiEnv, hw);
      } catch (_) {
        // Fall through to hardware envelope (e.g., Windows C: was formatted).
      }
    }

    // 2. Try same-PC hardware+license envelope
    final hwEnvRaw = map['hw_license_envelope'];
    if (hwEnvRaw is Map &&
        activeLicenseId != null &&
        activeLicenseId.isNotEmpty) {
      final hwEnv = Map<String, dynamic>.from(hwEnvRaw);
      final boundLic = hwEnv['bound_license_id']?.toString();
      if (boundLic == activeLicenseId) {
        try {
          final dek = await _unwrapWithHardware(hwEnv, hw, activeLicenseId);
          // Re-seal dpapi_envelope for fast subsequent boots.
          map['dpapi_envelope'] = await _wrapWithDpapi(dek, hw);
          await _writeKeystore(file, map);
          return dek;
        } catch (_) {
          // Hardware differs — requires Owner's Recovery Key.
        }
      }
    }

    throw const DatabaseLockedDifferentHardwareException(
      'تم نقل قاعدة البيانات إلى جهاز مختلف أو تغيرت بيئة الويندوز — يلزم إدخال مفتاح الاسترداد (Recovery Key) لفتح البيانات.',
    );
  }

  /// Unlocks the vault using the Owner's 24-char Emergency Recovery Key and
  /// re-seals `dpapi_envelope` + `hw_license_envelope` for this authorized device.
  Future<Uint8List> unlockWithRecoveryKey({
    required String dataDirPath,
    required String recoveryKey,
    required HardwareSnapshot hw,
    String? activeLicenseId,
  }) async {
    final file = keystoreFileIn(dataDirPath);
    final map =
        Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map);
    final recRaw = map['recovery_envelope'];
    if (recRaw is! Map) {
      throw const InvalidRecoveryKeyException(
        'ملف المفاتيح لا يحتوي على غلاف استرداد صالح.',
      );
    }

    final dek = await _unwrapWithRecoveryKey(
      Map<String, dynamic>.from(recRaw),
      recoveryKey,
    );

    map['dpapi_envelope'] = await _wrapWithDpapi(dek, hw);
    if (activeLicenseId != null && activeLicenseId.isNotEmpty) {
      map['hw_license_envelope'] =
          await _wrapWithHardware(dek, hw, activeLicenseId);
    }
    await _writeKeystore(file, map);
    return dek;
  }

  /// Unwraps a backup's external `.keystore.json` without mutating it.
  Future<Uint8List> unlockExternalKeystoreWithRecoveryKey({
    required String externalKeystorePath,
    required String recoveryKey,
  }) async {
    final file = File(externalKeystorePath);
    if (!await file.exists()) {
      throw const InvalidRecoveryKeyException(
        'ملف المفاتيح المرافق للنسخة الاحتياطية غير موجود.',
      );
    }
    final map =
        Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map);
    final recRaw = map['recovery_envelope'];
    if (recRaw is! Map) {
      throw const InvalidRecoveryKeyException(
        'ملف المفاتيح لا يحتوي على غلاف استرداد صالح.',
      );
    }
    return _unwrapWithRecoveryKey(
      Map<String, dynamic>.from(recRaw),
      recoveryKey,
    );
  }

  /// Binds or refreshes `hw_license_envelope` when a license is activated/renewed.
  Future<void> rebindLicenseEnvelope({
    required String dataDirPath,
    required Uint8List dek,
    required HardwareSnapshot hw,
    required String licenseId,
  }) async {
    final file = keystoreFileIn(dataDirPath);
    if (!await file.exists()) return;
    final map =
        Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map);
    map['hw_license_envelope'] = await _wrapWithHardware(dek, hw, licenseId);
    await _writeKeystore(file, map);
  }

  /// Returns the serialized `recovery_envelope` JSON for SBS Key Escrow.
  Future<String?> exportRecoveryEnvelopeJson(String dataDirPath) async {
    final file = keystoreFileIn(dataDirPath);
    if (!await file.exists()) return null;
    final map =
        Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map);
    final rec = map['recovery_envelope'];
    if (rec is! Map) return null;
    return jsonEncode(rec);
  }

  static String bytesToHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List hexToBytes(String hex) {
    final clean = hex.trim();
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  Future<String> _wrapWithDpapi(Uint8List dek, HardwareSnapshot hw) {
    final entropy = _dpapiEntropy(hw);
    return _bridge.dpapiProtect(data: dek, entropy: entropy);
  }

  Future<Uint8List> _unwrapWithDpapi(String dpapiB64, HardwareSnapshot hw) {
    final entropy = _dpapiEntropy(hw);
    return _bridge.dpapiUnprotect(protectedBase64: dpapiB64, entropy: entropy);
  }

  Uint8List _dpapiEntropy(HardwareSnapshot hw) {
    // Bind DPAPI entropy to physical CPU+MB slots (not win_guid) so minor OS
    // updates keep working while copied files fail.
    final phys =
        '$_dpapiEntropyLabel|${hw.components[HardwareSlot.mbUuid] ?? ''}|${hw.components[HardwareSlot.cpuId] ?? ''}';
    return Uint8List.fromList(utf8.encode(phys));
  }

  Future<Map<String, dynamic>> _wrapWithHardware(
    Uint8List dek,
    HardwareSnapshot hw,
    String licenseId,
  ) async {
    final keyBytes = await _fingerprintService.deriveHardwareSecret(
      snapshot: hw,
      licenseId: licenseId,
    );
    final secretBox = await _aesGcm.encrypt(
      dek,
      secretKey: SecretKey(keyBytes),
    );
    return {
      'nonce': base64Encode(secretBox.nonce),
      'ciphertext': base64Encode(secretBox.cipherText),
      'mac': base64Encode(secretBox.mac.bytes),
      'kdf': 'hkdf-sha256-v1',
      'bound_license_id': licenseId,
    };
  }

  Future<Uint8List> _unwrapWithHardware(
    Map<String, dynamic> env,
    HardwareSnapshot hw,
    String licenseId,
  ) async {
    final keyBytes = await _fingerprintService.deriveHardwareSecret(
      snapshot: hw,
      licenseId: licenseId,
    );
    final box = SecretBox(
      base64Decode(env['ciphertext'] as String),
      nonce: base64Decode(env['nonce'] as String),
      mac: Mac(base64Decode(env['mac'] as String)),
    );
    final plain = await _aesGcm.decrypt(box, secretKey: SecretKey(keyBytes));
    return Uint8List.fromList(plain);
  }

  Future<Map<String, dynamic>> _wrapWithRecoveryKey(
    Uint8List dek,
    String recoveryKey,
  ) async {
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final key = await _deriveRecoveryAesKey(
      recoveryKey: recoveryKey,
      salt: salt,
      iterations: _pbkdf2Iterations,
    );
    final box = await _aesGcm.encrypt(dek, secretKey: key);
    return {
      'salt': base64Encode(salt),
      'iterations': _pbkdf2Iterations,
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  Future<Uint8List> _unwrapWithRecoveryKey(
    Map<String, dynamic> env,
    String recoveryKey,
  ) async {
    final normalized = _normalizeRecoveryKey(recoveryKey);
    if (normalized.length < 20) {
      throw const InvalidRecoveryKeyException('مفتاح الاسترداد غير مكتمل.');
    }
    final salt = base64Decode(env['salt'] as String);
    final iterations = (env['iterations'] as num).toInt();
    final key = await _deriveRecoveryAesKey(
      recoveryKey: normalized,
      salt: salt,
      iterations: iterations,
    );
    final box = SecretBox(
      base64Decode(env['ciphertext'] as String),
      nonce: base64Decode(env['nonce'] as String),
      mac: Mac(base64Decode(env['mac'] as String)),
    );
    try {
      final plain = await _aesGcm.decrypt(box, secretKey: key);
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      throw const InvalidRecoveryKeyException(
        'مفتاح الاسترداد غير صحيح — تعذر فك تشفير قاعدة البيانات.',
      );
    }
  }

  Future<SecretKey> _deriveRecoveryAesKey({
    required String recoveryKey,
    required List<int> salt,
    required int iterations,
  }) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(_normalizeRecoveryKey(recoveryKey))),
      nonce: salt,
    );
  }

  String _generateRecoveryKey(Random rng) {
    final chars = List<String>.generate(
      16,
      (_) => _crockfordAlphabet[rng.nextInt(_crockfordAlphabet.length)],
    ).join();
    return 'SCL-REC-${chars.substring(0, 4)}-${chars.substring(4, 8)}-${chars.substring(8, 12)}-${chars.substring(12, 16)}';
  }

  String _normalizeRecoveryKey(String raw) =>
      raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

  Future<void> _writeKeystore(File file, Map<String, dynamic> map) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(map));
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }
}

