import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'hardware_fingerprint_service.dart';
import 'lead_telemetry_service.dart';
import 'license_verifier.dart';
import 'short_activation_code_codec.dart';

/// Encodes Mobile QR activation requests and compact chunked response codes
/// with CRC-32 typo protection (`RFC-SAC-008` §4.2).
abstract final class ActivationChallengeCodec {
  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Builds the `req` payload for both the Mobile QR URL and the support request code.
  /// When [profile] is available from onboarding, embeds compact keys (`on`, `em`, `ph`, `ed`)
  /// so the activation portal auto-fills organization details without retyping.
  static String encodeRequestPayload({
    required HardwareSnapshot hw,
    required String appVersion,
    TrialLeadProfile? profile,
  }) {
    final map = <String, dynamic>{
      'v': 1,
      'p': 'sclinic',
      'av': appVersion,
      'dc': hw.displayDeviceCode,
      'fp': hw.primaryFingerprint,
      'hw': hw.nonNullComponents,
      'ts': DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
    };
    if (profile != null) {
      if (profile.organizationName.trim().isNotEmpty) {
        map['on'] = profile.organizationName.trim();
      }
      if (profile.email.trim().isNotEmpty) {
        map['em'] = profile.email.trim();
      }
      if (profile.phone.trim().isNotEmpty) {
        map['ph'] = profile.phone.trim();
      }
      if (profile.expectedDevices > 0) {
        map['ed'] = profile.expectedDevices;
      }
    }
    final jsonBytes = utf8.encode(jsonEncode(map));
    return LicenseVerifier.encodeBase64UrlNoPad(jsonBytes);
  }

  static String buildMobileQrUrl({
    required String portalBaseUrl,
    required HardwareSnapshot hw,
    required String appVersion,
    TrialLeadProfile? profile,
  }) {
    final base = portalBaseUrl.endsWith('/')
        ? portalBaseUrl.substring(0, portalBaseUrl.length - 1)
        : portalBaseUrl;
    final req = encodeRequestPayload(
      hw: hw,
      appVersion: appVersion,
      profile: profile,
    );
    final uri = Uri.tryParse(base);
    final isDedicatedActivationHost =
        uri != null && uri.host.toLowerCase().startsWith('activation.');
    if (isDedicatedActivationHost) {
      return '$base/sclinic?req=$req';
    }
    return '$base/activate/sclinic?req=$req';
  }

  /// Builds a WhatsApp/phone-friendly request code (`SCLREQ1.<b64url>.<crc8hex>`).
  static String buildManualRequestCode({
    required HardwareSnapshot hw,
    required String appVersion,
    TrialLeadProfile? profile,
  }) {
    final req = encodeRequestPayload(
      hw: hw,
      appVersion: appVersion,
      profile: profile,
    );
    final crc = crc32Hex(utf8.encode(req));
    return 'SCLREQ1.$req.$crc';
  }

  /// Encodes a `SCL1.<payload>.<sig>` token into a case-insensitive, zlib-compressed,
  /// CRC32-protected chunked code (`SCLC1-XXXXX-XXXXX-...`) for offline phone->PC entry.
  static String encodeCompactActivationCode(String sac1Token) {
    final compressed = zlib.encode(utf8.encode(sac1Token.trim()));
    final b32 = _base32Encode(Uint8List.fromList(compressed));
    final crc = crc32Hex(compressed);
    final full = '$b32$crc';
    final chunks = <String>[];
    for (var i = 0; i < full.length; i += 5) {
      final end = (i + 5 < full.length) ? i + 5 : full.length;
      chunks.add(full.substring(i, end));
    }
    return 'SCLC1-${chunks.join('-')}';
  }

  /// Decodes a 25-char short manual code (`SXXXX-XXXXX-...`), a raw `SCL1.<payload>.<sig>`
  /// token (from `.lic` file), OR a chunked `SCLC1-...` offline code.
  static String decodeActivationInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (ShortActivationCodeCodec.looksLikeShortCode(trimmed)) {
      return ShortActivationCodeCodec.normalizeFormatted(trimmed);
    }
    if (trimmed.startsWith('${LicenseVerifier.tokenPrefix}.')) {
      return trimmed.replaceAll(RegExp(r'\s+'), '');
    }

    final normalized = trimmed.toUpperCase().replaceAll(RegExp(r'[\s\-]+'), '');
    if (!normalized.startsWith('SCLC1')) {
      throw const FormatException(
        'صيغة كود التفعيل غير معروفة. أدخل الكود القصير (25 حرفاً يبدأ بـ S) أو ملف .lic.',
      );
    }

    final body = normalized.substring(5);
    if (body.length < 10) {
      throw const FormatException('كود التفعيل قصير جداً أو غير مكتمل.');
    }

    final payloadB32 = body.substring(0, body.length - 8);
    final expectedCrc = body.substring(body.length - 8);
    final compressed = _base32Decode(payloadB32);
    final actualCrc = crc32Hex(compressed);
    if (actualCrc != expectedCrc) {
      throw const FormatException(
        'يوجد خطأ إملائي في كود التفعيل (فشل فحص CRC-32) — يرجى مراجعة الحروف والأرقام.',
      );
    }

    final decoded = utf8.decode(zlib.decode(compressed));
    if (!decoded.startsWith('${LicenseVerifier.tokenPrefix}.')) {
      throw const FormatException('محتوى كود التفعيل غير صالح.');
    }
    return decoded;
  }

  static String crc32Hex(List<int> data) {
    var crc = 0xFFFFFFFF;
    for (final byte in data) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        if ((crc & 1) != 0) {
          crc = (crc >> 1) ^ 0xEDB88320;
        } else {
          crc = crc >> 1;
        }
      }
    }
    return ((crc ^ 0xFFFFFFFF) & 0xFFFFFFFF)
        .toRadixString(16)
        .toUpperCase()
        .padLeft(8, '0');
  }

  static String _base32Encode(Uint8List bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        out.write(_base32Alphabet[(buffer >> (bitsLeft - 5)) & 0x1F]);
        bitsLeft -= 5;
      }
    }
    if (bitsLeft > 0) {
      out.write(_base32Alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
    }
    return out.toString();
  }

  static Uint8List _base32Decode(String input) {
    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < input.length; i++) {
      final idx = _base32Alphabet.indexOf(input[i]);
      if (idx < 0) {
        throw FormatException('حرف غير صالح في كود التفعيل: ${input[i]}');
      }
      buffer = (buffer << 5) | idx;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        out.add((buffer >> (bitsLeft - 8)) & 0xFF);
        bitsLeft -= 8;
      }
    }
    return Uint8List.fromList(out);
  }
}

