// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../data/local/daos/sync_dao.dart';
import 'hardware_fingerprint_service.dart';
import 'native_security_bridge.dart';

class ClockCheckResult {
  const ClockCheckResult({
    required this.isValid,
    required this.highWaterUtc,
    this.rollbackMinutes = 0,
    this.tamperReason,
  });

  final bool isValid;
  final DateTime highWaterUtc;
  final int rollbackMinutes;
  final String? tamperReason;
}

/// 3-Anchor Monotonic Clock Guard (`RFC-SAC-008` §5.2):
/// Stores HMAC-SHA256-authenticated timestamps bound to [HardwareSnapshot] in:
/// 1. `SyncState` inside encrypted SQLite (`sclinic.db`)
/// 2. Windows HKCU Registry (`NativeSecurityBridge.writeRegistryAnchor`)
/// 3. External hidden anchor file (`%ProgramData%/SuezatCore/.scl_anchor.dat`)
class MonotonicClockGuard {
  MonotonicClockGuard({
    required NativeSecurityBridge bridge,
    String? externalAnchorPath,
    Duration rollbackTolerance = const Duration(minutes: 10),
  })  : _bridge = bridge,
        _externalAnchorPath = externalAnchorPath ?? _defaultExternalAnchorPath(),
        _rollbackTolerance = rollbackTolerance;

  static const String _syncStateKey = 'sec_clock_anchor_v1';
  static const String _registryValueName = 'ClockAnchorV1';
  static const String _macPepper = 'suezat:sclinic:clock:v1:5a2d8e91';

  final NativeSecurityBridge _bridge;
  final String _externalAnchorPath;
  final Duration _rollbackTolerance;

  static String _defaultExternalAnchorPath() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      return p.join(localAppData, 'SuezatCore', '.scl_anchor.dat');
    }
    return p.join(Directory.systemTemp.path, 'SuezatCore', '.scl_anchor.dat');
  }

  Future<ClockCheckResult> checkAndAdvance({
    required HardwareSnapshot hw,
    SyncDao? syncDao,
    DateTime? nowOverrideUtc,
    DateTime? latestDbRecordUtc,
    DateTime? trustedServerUtc,
  }) async {
    final nowUtc = (nowOverrideUtc ?? DateTime.now()).toUtc();
    final anchors = <String, _AnchorRecord?>{};
    final corruptedSources = <String>[];

    // 1. Read DB anchor if DB is already unlocked
    if (syncDao != null) {
      final rawDb = await syncDao.getSyncState(_syncStateKey);
      if (rawDb != null && rawDb.isNotEmpty) {
        final parsed = await _parseAndVerify(rawDb, hw);
        if (parsed == null) {
          corruptedSources.add('database');
        } else {
          anchors['database'] = parsed;
        }
      }
    }

    // 2. Read Registry anchor
    try {
      final rawReg = await _bridge.readRegistryAnchor(_registryValueName);
      if (rawReg != null && rawReg.isNotEmpty) {
        final parsed = await _parseAndVerify(rawReg, hw);
        if (parsed == null) {
          corruptedSources.add('registry');
        } else {
          anchors['registry'] = parsed;
        }
      }
    } catch (_) {
      // Non-fatal in restricted registry environments.
    }

    // 3. Read External %ProgramData% anchor
    final extFile = File(_externalAnchorPath);
    if (await extFile.exists()) {
      try {
        final rawExt = (await extFile.readAsString()).trim();
        if (rawExt.isNotEmpty) {
          final parsed = await _parseAndVerify(rawExt, hw);
          if (parsed == null) {
            corruptedSources.add('programdata');
          } else {
            anchors['programdata'] = parsed;
          }
        }
      } catch (_) {
        // Ignore unreadable external anchor in restricted sandboxes.
      }
    }

    if (corruptedSources.isNotEmpty && trustedServerUtc == null) {
      return ClockCheckResult(
        isValid: false,
        highWaterUtc: nowUtc,
        tamperReason:
            'تم رصد العبث بسجل التوقيت المحلي (${corruptedSources.join(', ')}) — يرجى التحقق عبر الإنترنت.',
      );
    }

    var highWaterEpoch = 0;
    for (final rec in anchors.values) {
      if (rec != null && rec.maxSeenUtcEpoch > highWaterEpoch) {
        highWaterEpoch = rec.maxSeenUtcEpoch;
      }
    }
    if (latestDbRecordUtc != null) {
      final dbEpoch = latestDbRecordUtc.toUtc().millisecondsSinceEpoch ~/ 1000;
      if (dbEpoch > highWaterEpoch) {
        highWaterEpoch = dbEpoch;
      }
    }

    if (trustedServerUtc != null) {
      final serverEpoch =
          trustedServerUtc.toUtc().millisecondsSinceEpoch ~/ 1000;
      if (serverEpoch > highWaterEpoch) {
        highWaterEpoch = serverEpoch;
      }
      // Server time is authoritative; advance anchors and allow.
      await _persistAll(
        hw: hw,
        syncDao: syncDao,
        maxSeenEpoch: serverEpoch,
      );
      return ClockCheckResult(
        isValid: true,
        highWaterUtc: DateTime.fromMillisecondsSinceEpoch(
          serverEpoch * 1000,
          isUtc: true,
        ),
      );
    }

    final nowEpoch = nowUtc.millisecondsSinceEpoch ~/ 1000;
    final toleranceSec = _rollbackTolerance.inSeconds;

    if (highWaterEpoch > 0 && nowEpoch + toleranceSec < highWaterEpoch) {
      final diffMin = ((highWaterEpoch - nowEpoch) / 60).ceil();
      return ClockCheckResult(
        isValid: false,
        highWaterUtc: DateTime.fromMillisecondsSinceEpoch(
          highWaterEpoch * 1000,
          isUtc: true,
        ),
        rollbackMinutes: diffMin,
        tamperReason:
            'تم رصد ترجيع ساعة الجهاز بمقدار $diffMin دقيقة تقريباً — يرجى ضبط تاريخ ووقت الجهاز الصحيح ثم المتابعة.',
      );
    }

    final nextHighWater = nowEpoch > highWaterEpoch ? nowEpoch : highWaterEpoch;
    await _persistAll(
      hw: hw,
      syncDao: syncDao,
      maxSeenEpoch: nextHighWater,
    );

    return ClockCheckResult(
      isValid: true,
      highWaterUtc: DateTime.fromMillisecondsSinceEpoch(
        nextHighWater * 1000,
        isUtc: true,
      ),
    );
  }

  Future<void> _persistAll({
    required HardwareSnapshot hw,
    SyncDao? syncDao,
    required int maxSeenEpoch,
  }) async {
    final encoded = await _encodeSigned(maxSeenEpoch, hw);
    if (syncDao != null) {
      await syncDao.setSyncState(_syncStateKey, encoded);
    }
    try {
      await _bridge.writeRegistryAnchor(_registryValueName, encoded);
    } catch (_) {
      // Non-fatal when HKCU registry writes are restricted by EDR/policy.
    }
    try {
      final file = File(_externalAnchorPath);
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(encoded);
    } catch (_) {
      // Non-fatal when ProgramData is read-only (e.g., restricted tests).
    }
  }

  Uint8List _anchorEntropy(HardwareSnapshot hw) =>
      Uint8List.fromList(utf8.encode('${hw.primaryFingerprint}|$_macPepper'));

  Future<String> _encodeSigned(int maxSeenEpoch, HardwareSnapshot hw) async {
    try {
      final payloadBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'v': 2,
            'ts': maxSeenEpoch,
            'hw': hw.primaryFingerprint,
          }),
        ),
      );
      final sealed = await _bridge.dpapiProtect(
        data: payloadBytes,
        entropy: _anchorEntropy(hw),
      );
      return jsonEncode({'v': 2, 'sealed': sealed});
    } catch (_) {
      final mac = _computeMac(maxSeenEpoch, hw);
      return jsonEncode({
        'v': 1,
        'ts': maxSeenEpoch,
        'mac': mac,
      });
    }
  }

  Future<_AnchorRecord?> _parseAndVerify(String raw, HardwareSnapshot hw) async {
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final version = (map['v'] as num?)?.toInt() ?? 1;
      if (version == 2) {
        final sealed = map['sealed']?.toString() ?? '';
        if (sealed.isEmpty) return null;
        final plainBytes = await _bridge.dpapiUnprotect(
          protectedBase64: sealed,
          entropy: _anchorEntropy(hw),
        );
        final inner = Map<String, dynamic>.from(
          jsonDecode(utf8.decode(plainBytes)) as Map,
        );
        if ((inner['v'] as num?)?.toInt() != 2) return null;
        if (inner['hw']?.toString() != hw.primaryFingerprint) return null;
        final ts = (inner['ts'] as num).toInt();
        return _AnchorRecord(maxSeenUtcEpoch: ts);
      }

      final ts = (map['ts'] as num).toInt();
      final mac = map['mac']?.toString() ?? '';
      final expected = _computeMac(ts, hw);
      if (!_constantTimeEquals(mac, expected)) {
        return null;
      }
      return _AnchorRecord(maxSeenUtcEpoch: ts);
    } catch (_) {
      return null;
    }
  }

  String _computeMac(int epochSec, HardwareSnapshot hw) {
    final key = utf8.encode('${hw.primaryFingerprint}|$_macPepper');
    return Hmac(sha256, key).convert(utf8.encode('v1:$epochSec')).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length || a.isEmpty) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

class _AnchorRecord {
  const _AnchorRecord({required this.maxSeenUtcEpoch});
  final int maxSeenUtcEpoch;
}

