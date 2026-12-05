import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'hardware_fingerprint_service.dart';
import 'license_models.dart';

/// Encodes and verifies 25-character manual offline activation codes
/// (`SXXXX-XXXXX-XXXXX-XXXXX-XXXXX`) bound to the single canonical motherboard ID.
///
/// Byte-for-byte compatible with PHP `ShortActivationCodeService`.
class ShortActivationCodeCodec {
  ShortActivationCodeCodec({String? secret})
      : _secret = (secret ?? _envSecret).trim();

  static const int formatVersion = 1;
  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static final DateTime _epochUtc = DateTime.utc(2026, 1, 1);

  static const String _envSecret = String.fromEnvironment(
    'SCLINIC_SHORT_CODE_SECRET',
    defaultValue: '',
  );

  static const Map<int, LicenseEdition> _codeToEdition = {
    0: LicenseEdition.trial,
    1: LicenseEdition.singleLocal,
    2: LicenseEdition.multiLocal,
    3: LicenseEdition.cloud,
    4: LicenseEdition.limited,
    5: LicenseEdition.readOnly,
    6: LicenseEdition.standard,
    7: LicenseEdition.pro,
    8: LicenseEdition.enterprise,
  };

  static const Map<LicenseEdition, int> _editionToCode = {
    LicenseEdition.trial: 0,
    LicenseEdition.singleLocal: 1,
    LicenseEdition.multiLocal: 2,
    LicenseEdition.cloud: 3,
    LicenseEdition.limited: 4,
    LicenseEdition.readOnly: 5,
    LicenseEdition.standard: 6,
    LicenseEdition.pro: 7,
    LicenseEdition.enterprise: 8,
  };

  final String _secret;

  bool get isConfigured => _secret.isNotEmpty;

  static String resolveCanonicalMbId(HardwareSnapshot hw) {
    final comps = hw.nonNullComponents;
    final candidates = [
      comps['mb_uuid'],
      comps['board_serial'],
      comps['cpu_id'],
      hw.primaryFingerprint,
    ];
    for (final c in candidates) {
      if (c != null && c.trim().isNotEmpty) {
        return c.trim().toLowerCase();
      }
    }
    return hw.primaryFingerprint.trim().toLowerCase();
  }

  /// Returns true when [rawInput] looks like a 25-character short manual code
  /// (`SXXXX-XXXXX-XXXXX-XXXXX-XXXXX`), allowing optional hyphens/spaces and
  /// Crockford typo aliases (`O->0`, `I/L->1`).
  static bool looksLikeShortCode(String rawInput) {
    final norm = _normalizeRaw(rawInput);
    if (norm.length != 25 || !norm.startsWith('S')) {
      return false;
    }
    final body = norm.substring(1);
    for (var i = 0; i < body.length; i++) {
      if (!_alphabet.contains(body[i])) {
        return false;
      }
    }
    return true;
  }

  static String normalizeFormatted(String rawInput) {
    final norm = _normalizeRaw(rawInput);
    if (norm.length != 25) return norm;
    return '${norm.substring(0, 5)}-${norm.substring(5, 10)}-'
        '${norm.substring(10, 15)}-${norm.substring(15, 20)}-${norm.substring(20, 25)}';
  }

  /// Helper primarily for unit tests & cross-language vector verification.
  String encode({
    required String canonicalMbId,
    required LicenseEdition edition,
    required int maxLanNodes,
    required DateTime issuedAtUtc,
    DateTime? expiresAtUtc,
    required bool allowCloudSync,
    int? offlineGraceDays,
  }) {
    if (_secret.isEmpty) {
      throw StateError('SCLINIC_SHORT_CODE_SECRET is not configured.');
    }
    final mb = canonicalMbId.trim().toLowerCase();
    final editionCode = _editionToCode[edition] ?? 1;
    final lan = maxLanNodes.clamp(0, 255);
    final issuedDay = _toEpochDay(issuedAtUtc);
    final expiryDay =
        expiresAtUtc != null ? _toEpochDay(expiresAtUtc).clamp(1, 65535) : 0;
    final grace =
        offlineGraceDays != null ? offlineGraceDays.clamp(1, 127) : 0;
    final flagsByte = (allowCloudSync ? 0x80 : 0x00) | grace;

    final header = Uint8List(7);
    header[0] = ((formatVersion & 0x0F) << 4) | (editionCode & 0x0F);
    header[1] = lan;
    header[2] = (issuedDay >> 8) & 0xFF;
    header[3] = issuedDay & 0xFF;
    header[4] = (expiryDay >> 8) & 0xFF;
    header[5] = expiryDay & 0xFF;
    header[6] = flagsByte;

    final mac8 = _computeMac8(mb, header);
    final raw15 = Uint8List(15)
      ..setRange(0, 7, header)
      ..setRange(7, 15, mac8);

    final encoded24 = _encodeCrockfordBase32(raw15);
    return normalizeFormatted('S$encoded24');
  }

  /// Verifies the 8-byte HMAC-SHA256 against [currentHardware]'s canonical
  /// motherboard ID and unpacks a full [LicensePayload].
  LicensePayload? verifyAndDecode({
    required String code,
    required HardwareSnapshot currentHardware,
    String? customerNameFallback,
  }) {
    if (_secret.isEmpty) return null;

    final norm = _normalizeRaw(code);
    if (norm.length != 25 || !norm.startsWith('S')) return null;

    final raw15 = _decodeCrockfordBase32(norm.substring(1));
    if (raw15 == null || raw15.length != 15) return null;

    final header = Uint8List.sublistView(raw15, 0, 7);
    final mac8 = Uint8List.sublistView(raw15, 7, 15);
    final mb = resolveCanonicalMbId(currentHardware);
    final expectedMac8 = _computeMac8(mb, header);

    if (!_constantTimeEquals(expectedMac8, mac8)) {
      return null;
    }

    final version = (header[0] >> 4) & 0x0F;
    final editionCode = header[0] & 0x0F;
    final edition = _codeToEdition[editionCode];
    if (version != formatVersion || edition == null) {
      return null;
    }

    final maxLanNodes = header[1];
    final issuedDay = (header[2] << 8) | header[3];
    final expiryDay = (header[4] << 8) | header[5];
    final allowCloudSync = (header[6] & 0x80) != 0;
    final graceVal = header[6] & 0x7F;
    final offlineGraceDays = graceVal > 0 ? graceVal : null;

    final issuedAtUtc = _epochUtc.add(Duration(days: issuedDay));
    final DateTime? expiresAtUtc = expiryDay > 0
        ? _epochUtc.add(
            Duration(days: expiryDay, hours: 23, minutes: 59, seconds: 59),
          )
        : null;

    final cleanName =
        (customerNameFallback != null && customerNameFallback.trim().isNotEmpty)
            ? customerNameFallback.trim()
            : 'عميل سويزات مرخّص';

    final isTrial = edition == LicenseEdition.trial;

    return LicensePayload(
      licenseId: 'SHORT-${norm.substring(0, 10)}',
      product: 'sclinic',
      edition: edition,
      customerName: cleanName,
      licenseKeyPrefix: 'SHORT-V1',
      hwComponents: currentHardware.nonNullComponents,
      minHwMatch: 1,
      minPhysicalMatch: 1,
      issuedAtUtc: issuedAtUtc,
      expiresAtUtc: expiresAtUtc,
      offlineGraceDays: offlineGraceDays,
      leaseRefreshedAtUtc: issuedAtUtc,
      allowCloudSync: allowCloudSync,
      trialCloudOnly: isTrial,
      readOnly: edition == LicenseEdition.readOnly,
      maxPatients: isTrial ? 60 : null,
      maxAppointments: isTrial ? 250 : null,
      maxTransactions: isTrial ? 100 : null,
      maxLanNodes: maxLanNodes,
      keyVersion: formatVersion,
      revoked: false,
    );
  }

  Uint8List _computeMac8(String mbLower, Uint8List header) {
    final prefix = utf8.encode('SAC-SHORT-V1|$mbLower|');
    final msg = Uint8List(prefix.length + header.length)
      ..setRange(0, prefix.length, prefix)
      ..setRange(prefix.length, prefix.length + header.length, header);
    final hmac = Hmac(sha256, utf8.encode(_secret));
    final digest = hmac.convert(msg).bytes;
    return Uint8List.fromList(digest.sublist(0, 8));
  }

  static int _toEpochDay(DateTime dt) {
    final utc = dt.toUtc();
    final diffSeconds =
        (utc.millisecondsSinceEpoch - _epochUtc.millisecondsSinceEpoch) ~/ 1000;
    final days = (diffSeconds / 86400).floor();
    return days.clamp(0, 65535);
  }

  static String _normalizeRaw(String raw) {
    final stripped =
        raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-]+'), '');
    if (stripped.isEmpty) return '';
    final head = stripped[0];
    final tail = stripped
        .substring(1)
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    return '$head$tail';
  }

  static String _encodeCrockfordBase32(Uint8List bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        bitsLeft -= 5;
        out.write(_alphabet[(buffer >> bitsLeft) & 0x1F]);
      }
    }
    if (bitsLeft > 0) {
      out.write(_alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
    }
    return out.toString();
  }

  static Uint8List? _decodeCrockfordBase32(String encoded) {
    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < encoded.length; i++) {
      final idx = _alphabet.indexOf(encoded[i]);
      if (idx < 0) return null;
      buffer = (buffer << 5) | idx;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bitsLeft -= 8;
        out.add((buffer >> bitsLeft) & 0xFF);
      }
    }
    return Uint8List.fromList(out);
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

