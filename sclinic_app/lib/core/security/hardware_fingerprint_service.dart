import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypto_algo;
import 'package:device_info_plus/device_info_plus.dart';

import 'native_security_bridge.dart';

/// Canonical hardware component slot names shared between SClinic and SBS.
/// Excludes `disk_serial` and `win_guid` so SSD upgrades and Windows
/// reinstalls never disrupt activation stability.
abstract final class HardwareSlot {
  static const String mbUuid = 'mb_uuid';
  static const String boardSerial = 'board_serial';
  static const String cpuId = 'cpu_id';

  static const List<String> all = [
    mbUuid,
    boardSerial,
    cpuId,
  ];

  static const Set<String> physical = {
    mbUuid,
    boardSerial,
    cpuId,
  };
}

class HardwareSnapshot {
  const HardwareSnapshot({
    required this.components,
    required this.primaryFingerprint,
    required this.displayDeviceCode,
  });

  /// Per-slot HMAC-SHA256 hex digest (64 chars) or `null` if slot unreadable.
  final Map<String, String?> components;

  /// Combined deterministic SHA-256 fingerprint across all non-null slots.
  final String primaryFingerprint;

  /// Short human-readable device code (e.g. `SAC-A3F9-7B2E-110C`).
  final String displayDeviceCode;

  /// Returns only non-empty component hashes for transmission/signing.
  Map<String, String> get nonNullComponents => {
        for (final entry in components.entries)
          if (entry.value != null && entry.value!.isNotEmpty)
            entry.key: entry.value!,
      };

  int get availablePhysicalCount => HardwareSlot.physical
      .where((slot) => (components[slot] ?? '').isNotEmpty)
      .length;
}

class HardwareMatchResult {
  const HardwareMatchResult({
    required this.isMatch,
    required this.totalMatched,
    required this.physicalMatched,
    required this.requiredTotal,
    required this.requiredPhysical,
    required this.matchedSlots,
  });

  final bool isMatch;
  final int totalMatched;
  final int physicalMatched;
  final int requiredTotal;
  final int requiredPhysical;
  final List<String> matchedSlots;
}

/// Collects live Win32 hardware identifiers via [NativeSecurityBridge],
/// hashes each slot with HMAC-SHA256, and evaluates fuzzy 3-of-5 matching
/// (`RFC-SAC-008` §2).
class HardwareFingerprintService {
  HardwareFingerprintService({
    NativeSecurityBridge? bridge,
    DeviceInfoPlugin? deviceInfo,
  })  : _bridge = bridge ?? MethodChannelNativeSecurityBridge(),
        _deviceInfo = deviceInfo ?? DeviceInfoPlugin();

  static const String _pepper = 'suezat:sclinic:hw:pepper:v1:3a8c1f5e';
  static const Set<String> _placeholders = {
    '',
    'NONE',
    'NULL',
    'N/A',
    '0',
    '00000000',
    '00000000-0000-0000-0000-000000000000',
    'FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF',
    '03000200-0400-0500-0006-000700080009',
    '123456789',
    'DEFAULT STRING',
    'TO BE FILLED BY O.E.M.',
    'TO BE FILLED BY OEM',
    'NOT SPECIFIED',
    'NOT APPLICABLE',
    'SYSTEM SERIAL NUMBER',
  };

  final NativeSecurityBridge _bridge;
  final DeviceInfoPlugin _deviceInfo;

  Future<HardwareSnapshot> collect() async {
    final rawSignals = await _readSignalsWithFallback();
    // Simplified single-motherboard fingerprint:
    // Priority: SMBIOS System UUID -> BaseBoard Serial -> CPU ID (VM fallback)
    final primaryRaw = _normalizeSignal(rawSignals[HardwareSlot.mbUuid]) ??
        _normalizeSignal(rawSignals[HardwareSlot.boardSerial]) ??
        _normalizeSignal(rawSignals[HardwareSlot.cpuId]);

    final components = <String, String?>{
      HardwareSlot.mbUuid:
          primaryRaw == null ? null : _hashComponent(HardwareSlot.mbUuid, primaryRaw),
    };

    final mbHash = components[HardwareSlot.mbUuid] ?? '';
    final primaryFingerprint =
        sha256.convert(utf8.encode('${HardwareSlot.mbUuid}=$mbHash;')).toString();
    final upper = primaryFingerprint.toUpperCase();
    final displayDeviceCode =
        'SAC-${upper.substring(0, 4)}-${upper.substring(4, 8)}-${upper.substring(8, 12)}';

    return HardwareSnapshot(
      components: Map<String, String?>.unmodifiable(components),
      primaryFingerprint: primaryFingerprint,
      displayDeviceCode: displayDeviceCode,
    );
  }

  /// Single-motherboard match (1-of-1) with backward compatibility for older 3-slot certificates.
  HardwareMatchResult match({
    required Map<String, String> licensedComponents,
    required HardwareSnapshot current,
    int minTotal = 1,
    int minPhysical = 1,
  }) {
    final matchedSlots = <String>[];
    var physicalMatched = 0;

    for (final slot in HardwareSlot.all) {
      final expected = licensedComponents[slot];
      final actual = current.components[slot];
      if (expected != null &&
          expected.isNotEmpty &&
          actual != null &&
          actual.isNotEmpty &&
          _constantTimeEquals(expected.toLowerCase(), actual.toLowerCase())) {
        matchedSlots.add(slot);
        if (HardwareSlot.physical.contains(slot)) {
          physicalMatched++;
        }
      }
    }

    final licensedAvailable = HardwareSlot.all
        .where((slot) => (licensedComponents[slot] ?? '').isNotEmpty)
        .length;
    final licensedPhysicalAvailable = HardwareSlot.physical
        .where((slot) => (licensedComponents[slot] ?? '').isNotEmpty)
        .length;

    final effectiveMinTotal =
        licensedAvailable < minTotal ? licensedAvailable : minTotal;
    final effectiveMinPhysical =
        licensedPhysicalAvailable < minPhysical
            ? licensedPhysicalAvailable
            : minPhysical;

    final isMatch = effectiveMinTotal >= 1 &&
        matchedSlots.length >= effectiveMinTotal &&
        physicalMatched >= effectiveMinPhysical;

    return HardwareMatchResult(
      isMatch: isMatch,
      totalMatched: matchedSlots.length,
      physicalMatched: physicalMatched,
      requiredTotal: effectiveMinTotal,
      requiredPhysical: effectiveMinPhysical,
      matchedSlots: List<String>.unmodifiable(matchedSlots),
    );
  }

  /// Derives a 32-byte AES-256 key bound strictly to physical hardware + licenseId
  /// so Windows reinstallation on the SAME motherboard/CPU/disk unlocks the DEK.
  Future<List<int>> deriveHardwareSecret({
    required HardwareSnapshot snapshot,
    required String licenseId,
  }) async {
    final material = StringBuffer();
    for (final slot in HardwareSlot.physical) {
      material.write(slot);
      material.write(':');
      material.write(snapshot.components[slot] ?? '');
      material.write('|');
    }
    final ikm = crypto_algo.SecretKey(utf8.encode(material.toString()));
    final hkdf = crypto_algo.Hkdf(
      hmac: crypto_algo.Hmac.sha256(),
      outputLength: 32,
    );
    final derived = await hkdf.deriveKey(
      secretKey: ikm,
      nonce: utf8.encode('sclinic:hw_envelope:v1:$licenseId'),
      info: utf8.encode('SClinic-DEK-HW-Wrap'),
    );
    return derived.extractBytes();
  }

  Future<Map<String, String>> _readSignalsWithFallback() async {
    final native = await _bridge.getHardwareSignals();
    if (native.values.any((v) => _normalizeSignal(v) != null)) {
      return native;
    }
    // Non-Windows fallback (e.g., Linux/macOS dev environments)
    final fallback = <String, String>{};
    try {
      if (Platform.isWindows) {
        final info = await _deviceInfo.windowsInfo;
        fallback[HardwareSlot.mbUuid] = info.deviceId;
        fallback[HardwareSlot.cpuId] =
            '${info.numberOfCores}|${info.systemMemoryInMegabytes}';
      } else if (Platform.isLinux) {
        final info = await _deviceInfo.linuxInfo;
        fallback[HardwareSlot.mbUuid] = info.machineId ?? '';
      } else if (Platform.isMacOS) {
        final info = await _deviceInfo.macOsInfo;
        fallback[HardwareSlot.mbUuid] = info.systemGUID ?? '';
      } else if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        fallback[HardwareSlot.mbUuid] = info.id;
        fallback[HardwareSlot.boardSerial] = info.fingerprint;
      }
    } catch (_) {
      // Leave empty if platform info unavailable.
    }
    return fallback;
  }

  String? _normalizeSignal(String? raw) {
    if (raw == null) return null;
    final cleaned =
        raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), '').trim().toUpperCase();
    if (_placeholders.contains(cleaned)) return null;
    if (cleaned.replaceAll(RegExp(r'[0\-:]'), '').isEmpty) return null;
    return cleaned;
  }

  String _hashComponent(String slot, String normalizedValue) {
    final hmac = Hmac(sha256, utf8.encode(_pepper));
    return hmac
        .convert(utf8.encode('sclinic:hw:v1:$slot:$normalizedValue'))
        .toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

