import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'hardware_fingerprint_service.dart';
import 'license_models.dart';
import 'short_activation_code_codec.dart';

/// Verifies `SCL1.<payloadB64Url>.<sigB64Url>` Ed25519 certificates (`RFC-SAC-008` §4)
/// as well as 25-character manual offline activation codes (`SXXXX-XXXXX-...`).
class LicenseVerifier {
  LicenseVerifier({
    HardwareFingerprintService? fingerprintService,
    Map<int, String>? publicKeysBase64,
    ShortActivationCodeCodec? shortCodeCodec,
  })  : _fingerprintService =
            fingerprintService ?? HardwareFingerprintService(),
        _publicKeysBase64 = publicKeysBase64 ?? defaultPublicKeysBase64,
        _shortCodeCodec = shortCodeCodec ?? ShortActivationCodeCodec();

  static const String tokenPrefix = 'SCL1';
  static const String _envPubKeyV1 = String.fromEnvironment(
    'SCLINIC_LICENSE_PUBKEY_V1',
    defaultValue: 'OTLqNxhPEN7WOQzlDsET4QIVEYP/cbRVKseC6MG9zac=',
  );

  static Map<int, String> get defaultPublicKeysBase64 => {
        1: _envPubKeyV1,
      };

  final HardwareFingerprintService _fingerprintService;
  final Map<int, String> _publicKeysBase64;
  final ShortActivationCodeCodec _shortCodeCodec;
  final Ed25519 _ed25519 = Ed25519();

  /// Verifies either an Ed25519 `SCL1.` certificate or a 25-char `SXXXX-...`
  /// manual activation code, checks hardware binding, expiry, offline grace
  /// lease, and optional Dual-Cap quotas.
  Future<LicenseEvaluation> verify({
    required String token,
    required HardwareSnapshot currentHardware,
    DateTime? nowUtc,
    UsageQuotaSnapshot? usage,
    String? customerNameFallback,
  }) async {
    final trimmed = token.trim();
    if (ShortActivationCodeCodec.looksLikeShortCode(trimmed)) {
      final shortPayload = _shortCodeCodec.verifyAndDecode(
        code: trimmed,
        currentHardware: currentHardware,
        customerNameFallback: customerNameFallback,
      );
      if (shortPayload == null) {
        return const LicenseEvaluation(
          status: LicenseStatus.invalidSignature,
          messageAr:
              'كود التفعيل القصير غير صحيح أو لا يطابق بصمة المازربورد لهذا الجهاز.',
        );
      }
      final hwMatch = _fingerprintService.match(
        licensedComponents: shortPayload.hwComponents,
        current: currentHardware,
        minTotal: shortPayload.minHwMatch,
        minPhysical: shortPayload.minPhysicalMatch,
      );
      return _evaluateVerifiedPayload(
        payload: shortPayload,
        hwMatch: hwMatch,
        nowUtc: nowUtc,
        usage: usage,
      );
    }

    final parts = trimmed.split('.');
    if (parts.length != 3 || parts[0] != tokenPrefix) {
      return const LicenseEvaluation(
        status: LicenseStatus.invalidSignature,
        messageAr: 'صيغة شهادة الترخيص غير صالحة.',
      );
    }

    final payloadB64 = parts[1];
    final sigB64 = parts[2];

    Map<String, dynamic> payloadMap;
    LicensePayload payload;
    Uint8List sigBytes;
    try {
      final payloadJson = utf8.decode(decodeBase64UrlNoPad(payloadB64));
      payloadMap =
          Map<String, dynamic>.from(jsonDecode(payloadJson) as Map);
      payload = LicensePayload.fromJson(payloadMap);
      sigBytes = Uint8List.fromList(decodeBase64UrlNoPad(sigB64));
    } catch (_) {
      return const LicenseEvaluation(
        status: LicenseStatus.invalidSignature,
        messageAr: 'تعذر قراءة بيانات شهادة الترخيص.',
      );
    }

    final pubB64 = _publicKeysBase64[payload.keyVersion];
    if (pubB64 == null || pubB64.isEmpty) {
      return LicenseEvaluation(
        status: LicenseStatus.invalidSignature,
        payload: payload,
        messageAr: 'إصدار مفتاح التوقيع غير معروف (v${payload.keyVersion}).',
      );
    }

    bool sigOk = false;
    try {
      final pubBytes = base64Decode(pubB64);
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      final messageBytes = utf8.encode('$tokenPrefix.$payloadB64');
      sigOk = await _ed25519.verify(
        messageBytes,
        signature: Signature(sigBytes, publicKey: publicKey),
      );
    } catch (_) {
      sigOk = false;
    }

    if (!sigOk) {
      return const LicenseEvaluation(
        status: LicenseStatus.invalidSignature,
        messageAr: 'توقيع شهادة الترخيص غير صحيح — ملف الترخيص مزور أو تالف.',
      );
    }

    if (payload.product.toLowerCase() != 'sclinic') {
      return LicenseEvaluation(
        status: LicenseStatus.invalidSignature,
        payload: payload,
        messageAr: 'هذه الشهادة مخصصة لمنتج آخر (${payload.product}).',
      );
    }

    if (payload.revoked) {
      return LicenseEvaluation(
        status: LicenseStatus.revoked,
        payload: payload,
        messageAr: 'تم إيقاف هذا الترخيص من قبل الإدارة.',
      );
    }

    // Hardware fuzzy 3-of-5 match
    final hwMatch = _fingerprintService.match(
      licensedComponents: payload.hwComponents,
      current: currentHardware,
      minTotal: payload.minHwMatch,
      minPhysical: payload.minPhysicalMatch,
    );
    if (!hwMatch.isMatch) {
      return LicenseEvaluation(
        status: LicenseStatus.hardwareMismatch,
        payload: payload,
        hardwareMatch: hwMatch,
        messageAr:
            'البرنامج منسوخ على جهاز غير مرخص (بصمة المازربورد غير مطابقة).',
      );
    }

    return _evaluateVerifiedPayload(
      payload: payload,
      hwMatch: hwMatch,
      nowUtc: nowUtc,
      usage: usage,
    );
  }

  LicenseEvaluation _evaluateVerifiedPayload({
    required LicensePayload payload,
    required HardwareMatchResult hwMatch,
    DateTime? nowUtc,
    UsageQuotaSnapshot? usage,
  }) {
    final now = (nowUtc ?? DateTime.now()).toUtc();

    // Expiration check
    int? daysRemaining;
    if (payload.expiresAtUtc != null) {
      final diff = payload.expiresAtUtc!.difference(now);
      if (diff.isNegative) {
        final isTrial = payload.edition == LicenseEdition.trial;
        return LicenseEvaluation(
          status: isTrial
              ? LicenseStatus.trialExpired
              : LicenseStatus.subscriptionExpired,
          payload: payload,
          daysRemaining: 0,
          hardwareMatch: hwMatch,
          usage: usage,
          messageAr: isTrial
              ? 'انتهت الفترة التجريبية — النظام في وضع القراءة فقط لحين التفعيل.'
              : 'انتهت صلاحية الاشتراك — يرجى التجديد لاستئناف العمل.',
        );
      }
      daysRemaining = (diff.inHours / 24).ceil();
    }

    // Offline lease grace check (for periodic/installment subscriptions)
    if (payload.offlineGraceDays != null) {
      final leaseDeadline = payload.leaseRefreshedAtUtc.add(
        Duration(days: payload.offlineGraceDays!),
      );
      if (now.isAfter(leaseDeadline)) {
        return LicenseEvaluation(
          status: LicenseStatus.offlineLeaseExpired,
          payload: payload,
          daysRemaining: daysRemaining,
          hardwareMatch: hwMatch,
          usage: usage,
          messageAr:
              'انتهت فترة العمل بدون تحقق (${payload.offlineGraceDays} يوماً) — يرجى تحديث الترخيص عبر الإنترنت أو QR الموبايل.',
        );
      }
    }

    // Explicit Read-Only / Archive edition
    if (payload.readOnly || payload.edition == LicenseEdition.readOnly) {
      return LicenseEvaluation(
        status: LicenseStatus.readOnlyMode,
        payload: payload,
        daysRemaining: daysRemaining,
        hardwareMatch: hwMatch,
        usage: usage,
        messageAr:
            'الترخيص في وضع العرض والقراءة فقط — يمكنك الاستعراض والنسخ الاحتياطي دون إضافة أو تعديل.',
      );
    }

    // Operational usage caps (Dual-Cap Trial / Limited edition)
    if (usage != null) {
      if (payload.maxPatients != null &&
          usage.patientsCount >= payload.maxPatients!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          hardwareMatch: hwMatch,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للمرضى في الباقة الحالية (${payload.maxPatients} مريضاً) — النظام في وضع القراءة فقط.',
        );
      }
      if (payload.maxAppointments != null &&
          usage.appointmentsCount >= payload.maxAppointments!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          hardwareMatch: hwMatch,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للمواعيد في الباقة الحالية (${payload.maxAppointments}) — النظام في وضع القراءة فقط.',
        );
      }
      if (payload.maxTransactions != null &&
          usage.transactionsCount >= payload.maxTransactions!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          hardwareMatch: hwMatch,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للحركات المالية في الباقة الحالية (${payload.maxTransactions}) — النظام في وضع القراءة فقط.',
        );
      }
    }

    final status = (daysRemaining != null && daysRemaining <= 14)
        ? LicenseStatus.expiringSoon
        : LicenseStatus.valid;

    return LicenseEvaluation(
      status: status,
      payload: payload,
      daysRemaining: daysRemaining,
      hardwareMatch: hwMatch,
      usage: usage,
      messageAr: status == LicenseStatus.expiringSoon
          ? 'تنبيه: يتبقى $daysRemaining يوم على انتهاء صلاحية الترخيص — سيتحول النظام إلى وضع العرض فقط (Read-Only) بعد الانتهاء.'
          : null,
    );
  }

  /// Helper used by tests and offline dev tooling to sign tokens with a keypair.
  static Future<String> signPayload({
    required LicensePayload payload,
    required SimpleKeyPair keyPair,
  }) async {
    final payloadBytes = utf8.encode(jsonEncode(payload.toJson()));
    final payloadB64 = encodeBase64UrlNoPad(payloadBytes);
    final signingInput = utf8.encode('$tokenPrefix.$payloadB64');
    final sig = await Ed25519().sign(signingInput, keyPair: keyPair);
    final sigB64 = encodeBase64UrlNoPad(sig.bytes);
    return '$tokenPrefix.$payloadB64.$sigB64';
  }

  static String encodeBase64UrlNoPad(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  static List<int> decodeBase64UrlNoPad(String input) {
    final normalized = input.replaceAll(RegExp(r'\s+'), '');
    final mod = normalized.length % 4;
    final padded = mod == 0
        ? normalized
        : normalized + ('=' * (4 - mod));
    return base64Url.decode(padded);
  }
}

