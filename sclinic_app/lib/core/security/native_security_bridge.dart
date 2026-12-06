// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over the native Windows C++ `SecurityBridge` MethodChannel
/// (`com.suezat.sclinic/native_security`) so unit tests can inject
/// deterministic hardware & DPAPI behavior.
abstract class NativeSecurityBridge {
  Future<Map<String, String>> getHardwareSignals();

  Future<String> dpapiProtect({
    required Uint8List data,
    Uint8List? entropy,
  });

  Future<Uint8List> dpapiUnprotect({
    required String protectedBase64,
    Uint8List? entropy,
  });

  Future<void> writeRegistryAnchor(String valueName, String value);

  Future<String?> readRegistryAnchor(String valueName);

  Future<({bool debuggerPresent, bool remoteDebugger})> checkRuntimeIntegrity();

  Future<String?> pickLicenseFile();
}

/// Production native security bridge:
/// - On Windows: backed by `security_bridge.cpp` (Win32 DPAPI, Registry, SMBIOS/WMI).
/// - On macOS / Linux / Android: backed by OS Keychain/Keystore (`FlutterSecureStorage`)
///   + AES-256-GCM wrapping and `FilePicker`.
class MethodChannelNativeSecurityBridge implements NativeSecurityBridge {
  MethodChannelNativeSecurityBridge([
    MethodChannel? channel,
    FlutterSecureStorage? secureStorage,
  ])  : _channel = channel ?? const MethodChannel(_channelName),
        _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            );

  static const String _channelName = 'com.suezat.sclinic/native_security';
  static const String _keychainWrapKey = 'sclinic_os_wrap_key_v1';
  static const String _anchorKeyPrefix = 'sclinic_anchor_';

  final MethodChannel _channel;
  final FlutterSecureStorage _secureStorage;
  final AesGcm _aesGcm = AesGcm.with256bits();

  Future<Uint8List> _getOrCreateOsWrapKey() async {
    final existing = await _secureStorage.read(key: _keychainWrapKey);
    if (existing != null && existing.isNotEmpty) {
      return Uint8List.fromList(base64Decode(existing));
    }
    final rng = Random.secure();
    final key = Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
    await _secureStorage.write(key: _keychainWrapKey, value: base64Encode(key));
    return key;
  }

  List<int> _deriveOsAesKey(Uint8List masterKey, Uint8List? entropy) {
    final hmac = Hmac(sha256, masterKey);
    final label = entropy != null && entropy.isNotEmpty
        ? entropy
        : utf8.encode('sclinic:keychain:v1');
    return hmac.convert(label).bytes;
  }

  @override
  Future<Map<String, String>> getHardwareSignals() async {
    if (!Platform.isWindows) {
      return const {};
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getHardwareSignals',
      );
      if (raw == null) return const {};
      return raw.map(
        (key, value) => MapEntry(
          key?.toString() ?? '',
          value?.toString() ?? '',
        ),
      );
    } on MissingPluginException {
      return const {};
    }
  }

  @override
  Future<String> dpapiProtect({
    required Uint8List data,
    Uint8List? entropy,
  }) async {
    if (!Platform.isWindows) {
      final masterKey = await _getOrCreateOsWrapKey();
      final secretKey = SecretKey(_deriveOsAesKey(masterKey, entropy));
      final nonce = _aesGcm.newNonce();
      final box = await _aesGcm.encrypt(
        data,
        secretKey: secretKey,
        nonce: nonce,
      );
      final envelope = jsonEncode({
        'v': 1,
        'alg': 'keychain-aes256gcm',
        'nonce': base64Encode(box.nonce),
        'ct': base64Encode(box.cipherText),
        'mac': base64Encode(box.mac.bytes),
      });
      return base64Encode(utf8.encode(envelope));
    }
    final result = await _channel.invokeMethod<String>('dpapiProtect', {
      'data': base64Encode(data),
      if (entropy != null && entropy.isNotEmpty)
        'entropy': base64Encode(entropy),
    });
    if (result == null || result.isEmpty) {
      throw StateError('DPAPI protect returned an empty payload.');
    }
    return result;
  }

  @override
  Future<Uint8List> dpapiUnprotect({
    required String protectedBase64,
    Uint8List? entropy,
  }) async {
    if (!Platform.isWindows) {
      final rawMaster = await _secureStorage.read(key: _keychainWrapKey);
      if (rawMaster == null || rawMaster.isEmpty) {
        throw StateError('OS Keychain wrap key is missing.');
      }
      final masterKey = Uint8List.fromList(base64Decode(rawMaster));
      final decoded = jsonDecode(utf8.decode(base64Decode(protectedBase64)))
          as Map<String, dynamic>;
      final box = SecretBox(
        base64Decode(decoded['ct'] as String),
        nonce: base64Decode(decoded['nonce'] as String),
        mac: Mac(base64Decode(decoded['mac'] as String)),
      );
      final secretKey = SecretKey(_deriveOsAesKey(masterKey, entropy));
      final plain = await _aesGcm.decrypt(box, secretKey: secretKey);
      return Uint8List.fromList(plain);
    }
    final result = await _channel.invokeMethod<String>('dpapiUnprotect', {
      'data': protectedBase64,
      if (entropy != null && entropy.isNotEmpty)
        'entropy': base64Encode(entropy),
    });
    if (result == null) {
      throw StateError('DPAPI unprotect returned null.');
    }
    return Uint8List.fromList(base64Decode(result));
  }

  @override
  Future<void> writeRegistryAnchor(String valueName, String value) async {
    if (!Platform.isWindows) {
      try {
        await _secureStorage.write(
          key: '$_anchorKeyPrefix$valueName',
          value: value,
        );
      } catch (_) {
        // Ignore on headless/unsupported runners.
      }
      return;
    }
    try {
      await _channel.invokeMethod<bool>('writeRegistryAnchor', {
        'valueName': valueName,
        'value': value,
      });
    } on MissingPluginException {
      // Non-Windows / headless fallback.
    }
  }

  @override
  Future<String?> readRegistryAnchor(String valueName) async {
    if (!Platform.isWindows) {
      try {
        return await _secureStorage.read(key: '$_anchorKeyPrefix$valueName');
      } catch (_) {
        return null;
      }
    }
    try {
      return await _channel.invokeMethod<String>('readRegistryAnchor', {
        'valueName': valueName,
      });
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<({bool debuggerPresent, bool remoteDebugger})>
      checkRuntimeIntegrity() async {
    if (!Platform.isWindows) {
      return (debuggerPresent: false, remoteDebugger: false);
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'checkRuntimeIntegrity',
      );
      if (raw == null) {
        return (debuggerPresent: false, remoteDebugger: false);
      }
      return (
        debuggerPresent: raw['debugger_present'] == true,
        remoteDebugger: raw['remote_debugger'] == true,
      );
    } on MissingPluginException {
      return (debuggerPresent: false, remoteDebugger: false);
    }
  }

  @override
  Future<String?> pickLicenseFile() async {
    if (!Platform.isWindows) {
      try {
        final picked = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['slic', 'json', 'txt'],
        );
        return picked?.path;
      } catch (_) {
        return null;
      }
    }
    try {
      return await _channel.invokeMethod<String>('pickLicenseFile');
    } on MissingPluginException {
      return null;
    }
  }
}

/// Deterministic in-memory bridge for automated tests & non-Windows test runners.
class InMemoryNativeSecurityBridge implements NativeSecurityBridge {
  InMemoryNativeSecurityBridge({
    Map<String, String>? signals,
    bool simulateDpapiFailure = false,
    bool debuggerPresent = false,
    String machineDpapiSecret = 'test-machine-dpapi-secret',
  })  : _signals = Map<String, String>.from(
          signals ??
              const {
                'mb_uuid': '11223344-5566-7788-99AA-BBCCDDEEFF00',
                'board_serial': 'ASUS|PRIME-Z690|BSN-99887766',
                'cpu_id': 'GenuineIntel|00090672:00100800|Core i7',
                'disk_serial': 'NVME-WD-BLACK-55443322',
                'win_guid': 'A1B2C3D4-E5F6-4789-9012-3456789ABCDE',
              },
        ),
        _simulateDpapiFailure = simulateDpapiFailure,
        _debuggerPresent = debuggerPresent,
        _machineDpapiSecret = machineDpapiSecret;

  Map<String, String> _signals;
  bool _simulateDpapiFailure;
  final bool _debuggerPresent;
  String _machineDpapiSecret;
  final Map<String, String> _registry = {};

  void setSignals(Map<String, String> signals) {
    _signals = Map<String, String>.from(signals);
  }

  void setSimulateDpapiFailure(bool fail) {
    _simulateDpapiFailure = fail;
  }

  void rotateDpapiMachineSecret(String nextSecret) {
    _machineDpapiSecret = nextSecret;
  }

  @override
  Future<Map<String, String>> getHardwareSignals() async =>
      Map<String, String>.from(_signals);

  @override
  Future<String> dpapiProtect({
    required Uint8List data,
    Uint8List? entropy,
  }) async {
    final key = _deriveTestKey(entropy);
    final xored = Uint8List(data.length);
    for (var i = 0; i < data.length; i++) {
      xored[i] = data[i] ^ key[i % key.length];
    }
    final payload = {
      'k': sha256.convert(key).toString().substring(0, 16),
      'd': base64Encode(xored),
    };
    return base64Encode(utf8.encode(jsonEncode(payload)));
  }

  @override
  Future<Uint8List> dpapiUnprotect({
    required String protectedBase64,
    Uint8List? entropy,
  }) async {
    if (_simulateDpapiFailure) {
      throw PlatformException(
        code: 'DPAPI_FAILED',
        message: 'Simulated DPAPI failure',
      );
    }
    final decoded = jsonDecode(utf8.decode(base64Decode(protectedBase64)))
        as Map<String, dynamic>;
    final key = _deriveTestKey(entropy);
    final expectedTag = sha256.convert(key).toString().substring(0, 16);
    if (decoded['k'] != expectedTag) {
      throw PlatformException(
        code: 'DPAPI_FAILED',
        message: 'DPAPI machine key mismatch',
      );
    }
    final xored = base64Decode(decoded['d'] as String);
    final plain = Uint8List(xored.length);
    for (var i = 0; i < xored.length; i++) {
      plain[i] = xored[i] ^ key[i % key.length];
    }
    return plain;
  }

  List<int> _deriveTestKey(Uint8List? entropy) {
    final bytes = <int>[
      ...utf8.encode(_machineDpapiSecret),
      ...?entropy,
    ];
    return sha256.convert(bytes).bytes;
  }

  @override
  Future<void> writeRegistryAnchor(String valueName, String value) async {
    _registry[valueName] = value;
  }

  @override
  Future<String?> readRegistryAnchor(String valueName) async {
    return _registry[valueName];
  }

  @override
  Future<({bool debuggerPresent, bool remoteDebugger})>
      checkRuntimeIntegrity() async {
    return (debuggerPresent: _debuggerPresent, remoteDebugger: false);
  }

  @override
  Future<String?> pickLicenseFile() async => null;
}

