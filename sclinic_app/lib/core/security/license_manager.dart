// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../data/local/daos/sync_dao.dart';
import '../../data/local/database.dart';
import 'activation_challenge_codec.dart';
import 'hardware_fingerprint_service.dart';
import 'idp_pkce_desktop_auth.dart';
import 'lead_telemetry_service.dart';
import 'license_api_client.dart';
import 'license_models.dart';
import 'license_verifier.dart';
import 'monotonic_clock_guard.dart';
import 'native_security_bridge.dart';

/// Orchestrates license persistence, Ed25519 verification, Monotonic Clock
/// validation, 14-day hardware-bound Auto-Trial, Dual-Cap usage counting,
/// and Online/Mobile-QR/Offline activation.
class LicenseManager {
  LicenseManager({
    required HardwareFingerprintService fingerprintService,
    required LicenseVerifier verifier,
    required MonotonicClockGuard clockGuard,
    required LicenseApiClient apiClient,
    required String dataDirPath,
    NativeSecurityBridge? bridge,
    LeadTelemetryService? leadTelemetry,
    IdpPkceDesktopAuth? idpDesktopAuth,
    String? backupLicensePath,
    String? autoTrialAnchorPath,
    bool enableAutoTrial = true,
    String defaultPortalBaseUrl = 'https://activation.suezat.com',
    String appVersion = '1.0.0',
  })  : _fingerprintService = fingerprintService,
        _verifier = verifier,
        _clockGuard = clockGuard,
        _apiClient = apiClient,
        _bridge = bridge,
        _leadTelemetry = leadTelemetry,
        _idpDesktopAuth = idpDesktopAuth ?? IdpPkceDesktopAuth(),
        _dataDirPath = dataDirPath,
        _backupLicensePath = backupLicensePath ?? _defaultBackupLicensePath(),
        _autoTrialAnchorPath =
            autoTrialAnchorPath ?? _defaultAutoTrialAnchorPath(),
        _enableAutoTrial = enableAutoTrial,
        _defaultPortalBaseUrl = defaultPortalBaseUrl,
        _appVersion = appVersion;

  static const String licenseFileName = 'license.lic';
  static const String licenseMetaFileName = 'license.meta';
  static const String autoTrialFileName = 'auto_trial.anchor';
  static const String _autoTrialRegValue = 'AutoTrialStartV1';
  static const String _autoTrialPepper = 'suezat:sclinic:autotrial:v1:7c3f9d12';
  static const int autoTrialDays = 14;

  final HardwareFingerprintService _fingerprintService;
  final LicenseVerifier _verifier;
  final MonotonicClockGuard _clockGuard;
  final LicenseApiClient _apiClient;
  final NativeSecurityBridge? _bridge;
  final LeadTelemetryService? _leadTelemetry;
  final IdpPkceDesktopAuth _idpDesktopAuth;
  final String _dataDirPath;
  final String _backupLicensePath;
  final String _autoTrialAnchorPath;
  final bool _enableAutoTrial;
  final String _defaultPortalBaseUrl;
  final String _appVersion;

  LicenseEvaluation? _lastEvaluation;
  LicenseEvaluation? get lastEvaluation => _lastEvaluation;

  bool _justStartedAutoTrial = false;
  bool get justStartedAutoTrial => _justStartedAutoTrial;
  void clearJustStartedAutoTrial() => _justStartedAutoTrial = false;

  static String _defaultBackupLicensePath() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      return p.join(localAppData, 'SuezatCore', 'sclinic.lic');
    }
    return p.join(Directory.systemTemp.path, 'SuezatCore', 'sclinic.lic');
  }

  static String _defaultAutoTrialAnchorPath() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      return p.join(localAppData, 'SuezatCore', '.scl_trial.dat');
    }
    return p.join(Directory.systemTemp.path, 'SuezatCore', '.scl_trial.dat');
  }

  File get primaryLicenseFile => File(p.join(_dataDirPath, licenseFileName));
  File get _serverUrlFile => File(p.join(_dataDirPath, licenseMetaFileName));
  File get _localAutoTrialFile => File(p.join(_dataDirPath, autoTrialFileName));

  Future<String> getPortalBaseUrl() async {
    try {
      if (await _serverUrlFile.exists()) {
        final saved = (await _serverUrlFile.readAsString()).trim();
        if (saved.isNotEmpty) return saved;
      }
    } catch (_) {}
    return _defaultPortalBaseUrl;
  }

  Future<void> savePortalBaseUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    await _serverUrlFile.writeAsString(clean);
  }

  Future<String?> readStoredToken() async {
    if (await primaryLicenseFile.exists()) {
      final raw = (await primaryLicenseFile.readAsString()).trim();
      if (raw.isNotEmpty) return raw;
    }
    final backupFile = File(_backupLicensePath);
    if (await backupFile.exists()) {
      final raw = (await backupFile.readAsString()).trim();
      if (raw.isNotEmpty) {
        await _persistToken(raw);
        return raw;
      }
    }
    return null;
  }

  /// Evaluates current license status. When [db] is provided, also checks
  /// DB monotonic timestamps and Dual-Cap operational quotas.
  Future<LicenseEvaluation> evaluate({
    AppDatabase? db,
    SyncDao? syncDao,
    DateTime? trustedServerUtc,
    DateTime? nowOverrideUtc,
  }) async {
    final hw = await _fingerprintService.collect();
    final token = await readStoredToken();
    if (token == null || token.isEmpty) {
      if (_enableAutoTrial) {
        final autoEval = await _evaluateOrStartAutoTrial(
          hw: hw,
          db: db,
          syncDao: syncDao,
          trustedServerUtc: trustedServerUtc,
          nowOverrideUtc: nowOverrideUtc,
        );
        _lastEvaluation = autoEval;
        return autoEval;
      }
      const res = LicenseEvaluation(
        status: LicenseStatus.unlicensed,
        messageAr:
            'البرنامج غير مفعّل بعد — يمكنك بدء الفترة التجريبية أو إدخال مفتاح التفعيل.',
      );
      _lastEvaluation = res;
      return res;
    }

    DateTime? latestRecordUtc;
    UsageQuotaSnapshot? usage;
    if (db != null) {
      latestRecordUtc = await _readLatestDbActivityTimestamp(db);
      usage = await _readUsageCounts(db);
    }

    final clock = await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      nowOverrideUtc: nowOverrideUtc,
      latestDbRecordUtc: latestRecordUtc,
      trustedServerUtc: trustedServerUtc,
    );

    if (!clock.isValid) {
      final res = LicenseEvaluation(
        status: LicenseStatus.clockTampered,
        messageAr: clock.tamperReason ??
            'تم رصد تلاعب في تاريخ الجهاز — يرجى ضبط الوقت الصحيح.',
      );
      _lastEvaluation = res;
      return res;
    }

    final savedProfile = await _leadTelemetry?.readProfile();
    final eval = await _verifier.verify(
      token: token,
      currentHardware: hw,
      nowUtc: nowOverrideUtc,
      usage: usage,
      customerNameFallback: savedProfile?.organizationName,
    );
    _lastEvaluation = eval;
    return eval;
  }

  Future<LicenseEvaluation> activateOnline({
    required String serverBaseUrl,
    required String licenseKey,
    String? recoveryEnvelopeJson,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    await savePortalBaseUrl(serverBaseUrl);
    final hw = await _fingerprintService.collect();
    final res = await _apiClient.activateOnline(
      serverBaseUrl: serverBaseUrl,
      licenseKey: licenseKey,
      hwComponents: hw.nonNullComponents,
      hwFingerprint: hw.primaryFingerprint,
      appVersion: _appVersion,
      recoveryEnvelopeJson: recoveryEnvelopeJson,
    );

    final eval = await _verifier.verify(
      token: res.token,
      currentHardware: hw,
      nowUtc: res.serverTimeUtc,
    );
    if (!eval.isOperational && !eval.isReadOnlyExpired) {
      throw LicenseApiException(
        eval.messageAr ?? 'تعذر التحقق من الشهادة المستلمة من السيرفر.',
      );
    }

    await _persistToken(res.token);
    await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      trustedServerUtc: res.serverTimeUtc,
    );
    return evaluate(
      db: db,
      syncDao: syncDao,
      trustedServerUtc: res.serverTimeUtc,
    );
  }

  Future<LicenseEvaluation> startOnlineTrial({
    required String serverBaseUrl,
    String? centerName,
    String? phone,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    await savePortalBaseUrl(serverBaseUrl);
    final hw = await _fingerprintService.collect();
    final res = await _apiClient.startOnlineTrial(
      serverBaseUrl: serverBaseUrl,
      hwComponents: hw.nonNullComponents,
      hwFingerprint: hw.primaryFingerprint,
      appVersion: _appVersion,
      centerName: centerName,
      phone: phone,
    );

    final eval = await _verifier.verify(
      token: res.token,
      currentHardware: hw,
      nowUtc: res.serverTimeUtc,
    );
    if (!eval.isOperational) {
      throw LicenseApiException(
        eval.messageAr ?? 'تعذر التحقق من شهادة التجربة.',
      );
    }

    await _persistToken(res.token);
    await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      trustedServerUtc: res.serverTimeUtc,
    );
    return evaluate(
      db: db,
      syncDao: syncDao,
      trustedServerUtc: res.serverTimeUtc,
    );
  }

  /// Activates from a `.lic` file text (`SCL1....`) OR a Mobile QR / manual
  /// chunked response code (`SCLC1-...`).
  Future<LicenseEvaluation> activateFromTokenOrCode({
    required String input,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    final token = ActivationChallengeCodec.decodeActivationInput(input);
    final hw = await _fingerprintService.collect();
    final savedProfile = await _leadTelemetry?.readProfile();
    final eval = await _verifier.verify(
      token: token,
      currentHardware: hw,
      customerNameFallback: savedProfile?.organizationName,
    );
    if (!eval.isOperational && !eval.isReadOnlyExpired) {
      throw FormatException(
        eval.messageAr ?? 'شهادة الترخيص غير صالحة لهذا الجهاز.',
      );
    }

    await _persistToken(token);
    await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      trustedServerUtc: eval.payload?.leaseRefreshedAtUtc,
    );
    return evaluate(
      db: db,
      syncDao: syncDao,
      trustedServerUtc: eval.payload?.leaseRefreshedAtUtc,
    );
  }

  Future<String> buildMobileQrActivationUrl({String? portalBaseUrl}) async {
    final hw = await _fingerprintService.collect();
    final base = portalBaseUrl ?? await getPortalBaseUrl();
    final profile = await _leadTelemetry?.readProfile();
    return ActivationChallengeCodec.buildMobileQrUrl(
      portalBaseUrl: base,
      hw: hw,
      appVersion: _appVersion,
      profile: profile,
    );
  }

  Future<String> buildManualRequestCode() async {
    final hw = await _fingerprintService.collect();
    final profile = await _leadTelemetry?.readProfile();
    return ActivationChallengeCodec.buildManualRequestCode(
      hw: hw,
      appVersion: _appVersion,
      profile: profile,
    );
  }

  Future<void> _persistToken(String token) async {
    final dir = Directory(_dataDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    await primaryLicenseFile.writeAsString(token.trim());
    try {
      final backupFile = File(_backupLicensePath);
      if (!await backupFile.parent.exists()) {
        await backupFile.parent.create(recursive: true);
      }
      await backupFile.writeAsString(token.trim());
    } catch (_) {
      // Non-fatal in restricted sandboxes.
    }
  }

  Future<UsageQuotaSnapshot> _readUsageCounts(AppDatabase db) async {
    final patientsRow = await db
        .customSelect('SELECT COUNT(*) AS cnt FROM patients WHERE deleted_at IS NULL')
        .getSingle();
    final apptRow = await db
        .customSelect('SELECT COUNT(*) AS cnt FROM appointments')
        .getSingle();
    final txRow = await db
        .customSelect('SELECT COUNT(*) AS cnt FROM clinic_transactions')
        .getSingle();

    return UsageQuotaSnapshot(
      patientsCount: patientsRow.read<int>('cnt'),
      appointmentsCount: apptRow.read<int>('cnt'),
      transactionsCount: txRow.read<int>('cnt'),
    );
  }

  Future<DateTime?> _readLatestDbActivityTimestamp(AppDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT MAX(ts) AS max_ts FROM ('
          'SELECT MAX(created_at) AS ts FROM clinic_transactions '
          'UNION ALL '
          'SELECT MAX(opened_at) AS ts FROM shifts '
          'UNION ALL '
          'SELECT MAX(created_at) AS ts FROM audit_logs'
          ')',
        )
        .getSingleOrNull();
    final raw = row?.data['max_ts'];
    if (raw == null) return null;
    if (raw is int) {
      // Drift stores DateTime as unix seconds by default.
      return DateTime.fromMillisecondsSinceEpoch(raw * 1000, isUtc: true);
    }
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw)?.toUtc();
    }
    return null;
  }

  /// Automatically activates a 14-day hardware-bound local trial on first boot
  /// with 3-anchor persistence (dataDir + LocalAppData + HKCU) so deleting app
  /// files cannot reset the trial clock.
  Future<LicenseEvaluation> _evaluateOrStartAutoTrial({
    required HardwareSnapshot hw,
    AppDatabase? db,
    SyncDao? syncDao,
    DateTime? trustedServerUtc,
    DateTime? nowOverrideUtc,
  }) async {
    final nowUtc = (nowOverrideUtc ?? DateTime.now()).toUtc();
    DateTime? latestRecordUtc;
    UsageQuotaSnapshot? usage;
    if (db != null) {
      latestRecordUtc = await _readLatestDbActivityTimestamp(db);
      usage = await _readUsageCounts(db);
    }

    final clock = await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      nowOverrideUtc: nowOverrideUtc,
      latestDbRecordUtc: latestRecordUtc,
      trustedServerUtc: trustedServerUtc,
    );
    if (!clock.isValid) {
      return LicenseEvaluation(
        status: LicenseStatus.clockTampered,
        messageAr: clock.tamperReason ??
            'تم رصد تلاعب في تاريخ الجهاز — يرجى ضبط الوقت الصحيح.',
      );
    }

    final existingStart = await _readEarliestAutoTrialStart(hw);
    final DateTime startedAtUtc;
    if (existingStart == null) {
      startedAtUtc = nowUtc;
      await _persistAutoTrialStart(hw, startedAtUtc);
      _justStartedAutoTrial = true;
    } else {
      startedAtUtc = existingStart;
    }

    final expiresAtUtc = startedAtUtc.add(const Duration(days: autoTrialDays));
    final profile = await _leadTelemetry?.readProfile();
    final orgLabel = (profile != null && profile.organizationName.isNotEmpty)
        ? '${profile.organizationName} (تجريبي $autoTrialDays يوماً)'
        : 'فترة تجريبية تلقائية ($autoTrialDays يوماً)';

    final payload = LicensePayload(
      licenseId: 'AUTO-TRIAL-${hw.displayDeviceCode}',
      product: 'sclinic',
      edition: LicenseEdition.trial,
      customerName: orgLabel,
      licenseKeyPrefix: 'AUTO-TRIAL',
      hwComponents: hw.nonNullComponents,
      minHwMatch: 1,
      minPhysicalMatch: 1,
      issuedAtUtc: startedAtUtc,
      expiresAtUtc: expiresAtUtc,
      leaseRefreshedAtUtc: startedAtUtc,
      allowCloudSync: true,
      trialCloudOnly: true,
      maxPatients: 60,
      maxAppointments: 250,
      maxTransactions: 100,
      maxLanNodes: 0,
    );

    final diff = expiresAtUtc.difference(nowUtc);
    if (diff.isNegative) {
      return LicenseEvaluation(
        status: LicenseStatus.trialExpired,
        payload: payload,
        daysRemaining: 0,
        usage: usage,
        messageAr:
            'انتهت الفترة التجريبية التلقائية ($autoTrialDays يوماً) — النظام يعمل الآن في وضع العرض فقط (Read-Only) لحين التفعيل.',
      );
    }

    final daysRemaining = (diff.inHours / 24).ceil();

    if (usage != null) {
      if (payload.maxPatients != null &&
          usage.patientsCount >= payload.maxPatients!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للمرضى في الفترة التجريبية (${payload.maxPatients}) — النظام في وضع القراءة فقط.',
        );
      }
      if (payload.maxAppointments != null &&
          usage.appointmentsCount >= payload.maxAppointments!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للمواعيد في الفترة التجريبية (${payload.maxAppointments}) — النظام في وضع القراءة فقط.',
        );
      }
      if (payload.maxTransactions != null &&
          usage.transactionsCount >= payload.maxTransactions!) {
        return LicenseEvaluation(
          status: LicenseStatus.quotaExceeded,
          payload: payload,
          daysRemaining: daysRemaining,
          usage: usage,
          messageAr:
              'تم الوصول للحد الأقصى للحركات المالية في الفترة التجريبية (${payload.maxTransactions}) — النظام في وضع القراءة فقط.',
        );
      }
    }

    final isExpiringSoon = daysRemaining <= 5;
    return LicenseEvaluation(
      status: isExpiringSoon ? LicenseStatus.expiringSoon : LicenseStatus.valid,
      payload: payload,
      daysRemaining: daysRemaining,
      usage: usage,
      messageAr: isExpiringSoon
          ? 'تنبيه: يتبقى $daysRemaining أيام على انتهاء الفترة التجريبية — سيتحول النظام إلى وضع العرض فقط (Read-Only) بعد الانتهاء.'
          : null,
    );
  }

  Future<DateTime?> _readEarliestAutoTrialStart(HardwareSnapshot hw) async {
    final candidates = <int>[];

    Future<void> tryParse(String? raw) async {
      if (raw == null || raw.trim().isEmpty) return;
      final epoch = await _verifyAutoTrialRecord(raw.trim(), hw);
      if (epoch != null && epoch > 0) {
        candidates.add(epoch);
      }
    }

    try {
      if (await _localAutoTrialFile.exists()) {
        await tryParse(await _localAutoTrialFile.readAsString());
      }
    } catch (_) {}

    try {
      final ext = File(_autoTrialAnchorPath);
      if (await ext.exists()) {
        await tryParse(await ext.readAsString());
      }
    } catch (_) {}

    try {
      if (_bridge != null) {
        await tryParse(await _bridge.readRegistryAnchor(_autoTrialRegValue));
      }
    } catch (_) {}

    if (candidates.isEmpty) return null;
    candidates.sort();
    return DateTime.fromMillisecondsSinceEpoch(
      candidates.first * 1000,
      isUtc: true,
    );
  }

  Future<void> _persistAutoTrialStart(
    HardwareSnapshot hw,
    DateTime startedAtUtc,
  ) async {
    final epoch = startedAtUtc.toUtc().millisecondsSinceEpoch ~/ 1000;
    final encoded = await _encodeAutoTrialRecord(epoch, hw);

    try {
      if (!await _localAutoTrialFile.parent.exists()) {
        await _localAutoTrialFile.parent.create(recursive: true);
      }
      await _localAutoTrialFile.writeAsString(encoded);
    } catch (_) {}

    try {
      final ext = File(_autoTrialAnchorPath);
      if (!await ext.parent.exists()) {
        await ext.parent.create(recursive: true);
      }
      await ext.writeAsString(encoded);
    } catch (_) {}

    try {
      if (_bridge != null) {
        await _bridge.writeRegistryAnchor(_autoTrialRegValue, encoded);
      }
    } catch (_) {}
  }

  Uint8List _autoTrialEntropy(HardwareSnapshot hw) =>
      Uint8List.fromList(utf8.encode('$_autoTrialPepper:${hw.primaryFingerprint}'));

  Future<String> _encodeAutoTrialRecord(
    int startEpoch,
    HardwareSnapshot hw,
  ) async {
    if (_bridge != null) {
      try {
        final payloadBytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'v': 2,
              'start_ts': startEpoch,
              'hw': hw.primaryFingerprint,
            }),
          ),
        );
        final sealed = await _bridge.dpapiProtect(
          data: payloadBytes,
          entropy: _autoTrialEntropy(hw),
        );
        return jsonEncode({'v': 2, 'sealed': sealed});
      } catch (_) {}
    }
    final mac = _computeAutoTrialMac(startEpoch, hw);
    return jsonEncode({'v': 1, 'start_ts': startEpoch, 'mac': mac});
  }

  Future<int?> _verifyAutoTrialRecord(String raw, HardwareSnapshot hw) async {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final version = (decoded['v'] as num?)?.toInt() ?? 1;
      if (version == 2) {
        if (_bridge == null) return null;
        final sealed = decoded['sealed']?.toString() ?? '';
        if (sealed.isEmpty) return null;
        final plainBytes = await _bridge.dpapiUnprotect(
          protectedBase64: sealed,
          entropy: _autoTrialEntropy(hw),
        );
        final inner = Map<String, dynamic>.from(
          jsonDecode(utf8.decode(plainBytes)) as Map,
        );
        if ((inner['v'] as num?)?.toInt() != 2) return null;
        if (inner['hw']?.toString() != hw.primaryFingerprint) return null;
        return (inner['start_ts'] as num?)?.toInt();
      }
      final startTs = (decoded['start_ts'] as num?)?.toInt();
      final mac = decoded['mac']?.toString();
      if (startTs == null || mac == null || mac.isEmpty) return null;
      final expected = _computeAutoTrialMac(startTs, hw);
      return _constantTimeEquals(mac, expected) ? startTs : null;
    } catch (_) {
      return null;
    }
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length || a.isEmpty) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<bool> needsTrialOnboarding() async {
    final token = await readStoredToken();
    if (token != null && token.isNotEmpty) return false;
    final hw = await _fingerprintService.collect();
    final existingStart = await _readEarliestAutoTrialStart(hw);
    if (existingStart != null) return false;
    final hasProfile = await (_leadTelemetry?.hasProfile() ?? Future.value(false));
    return !hasProfile;
  }

  Future<LicenseEvaluation> startTrialWithProfile({
    required String organizationName,
    required String email,
    required String phone,
    required int expectedDevices,
  }) async {
    final portalUrl = await getPortalBaseUrl();
    if (_leadTelemetry != null) {
      await _leadTelemetry.saveAndSyncInBackground(
        organizationName: organizationName,
        email: email,
        phone: phone,
        expectedDevices: expectedDevices,
        serverBaseUrl: portalUrl,
      );
    }
    return evaluate();
  }

  Future<TrialLeadProfile?> readSavedTrialProfile() =>
      _leadTelemetry?.readProfile() ?? Future.value(null);

  void retryPendingLeadSync() {
    _leadTelemetry?.retryPendingSyncInBackground();
  }

  Future<LicenseEvaluation> activateWithVerifiedAccountToken({
    required String token,
    DateTime? serverTimeUtc,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    final hw = await _fingerprintService.collect();
    final eval = await _verifier.verify(
      token: token,
      currentHardware: hw,
      nowUtc: serverTimeUtc,
    );
    if (!eval.isOperational && !eval.isReadOnlyExpired) {
      throw LicenseApiException(
        eval.messageAr ?? 'تعذر التحقق من الشهادة المستلمة من الخادم.',
      );
    }

    await _persistToken(token);
    await _clockGuard.checkAndAdvance(
      hw: hw,
      syncDao: syncDao,
      trustedServerUtc: serverTimeUtc ?? eval.payload?.leaseRefreshedAtUtc,
    );
    return evaluate(
      db: db,
      syncDao: syncDao,
      trustedServerUtc: serverTimeUtc ?? eval.payload?.leaseRefreshedAtUtc,
    );
  }

  Future<IdpAccountSession> signInWithSuezatIdp({
    required String serverBaseUrl,
    bool register = false,
    void Function(Uri authorizeUri)? onAuthorizeUriReady,
    IdpPkceDesktopAuth? desktopAuth,
  }) async {
    await savePortalBaseUrl(serverBaseUrl);
    final cfg = await _apiClient.fetchIdpConfig(serverBaseUrl: serverBaseUrl);
    final auth = desktopAuth ?? _idpDesktopAuth;
    final codeResult = await auth.authenticate(
      authorizeUrl: cfg.authorizeUrl,
      clientId: cfg.clientId,
      scope: cfg.scope,
      promptRegister: register,
      onAuthorizeUriReady: onAuthorizeUriReady,
    );
    return _apiClient.exchangeIdpAuthorizationCode(
      serverBaseUrl: serverBaseUrl,
      code: codeResult.code,
      codeVerifier: codeResult.codeVerifier,
      redirectUri: codeResult.redirectUri,
    );
  }

  Future<void> cancelSuezatIdpSignIn() => _idpDesktopAuth.cancel();

  Future<({AccountActivationResponse response, LicenseEvaluation? evaluation})>
      requestAccountActivation({
    required String serverBaseUrl,
    required String idpToken,
    required String organizationName,
    required int expectedDevices,
    String? email,
    String? phone,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    await savePortalBaseUrl(serverBaseUrl);
    final hw = await _fingerprintService.collect();
    final resp = await _apiClient.requestAccountActivation(
      serverBaseUrl: serverBaseUrl,
      idpToken: idpToken,
      organizationName: organizationName,
      expectedDevices: expectedDevices,
      email: email,
      phone: phone,
      hwComponents: hw.nonNullComponents,
      hwFingerprint: hw.primaryFingerprint,
      appVersion: _appVersion,
    );
    if (!resp.isActivated) {
      return (response: resp, evaluation: null);
    }
    final eval = await activateWithVerifiedAccountToken(
      token: resp.token!,
      serverTimeUtc: resp.serverTimeUtc,
      db: db,
      syncDao: syncDao,
    );
    return (response: resp, evaluation: eval);
  }

  Future<({AccountActivationResponse response, LicenseEvaluation? evaluation})>
      checkAccountActivationStatus({
    required String serverBaseUrl,
    required String idpToken,
    AppDatabase? db,
    SyncDao? syncDao,
  }) async {
    await savePortalBaseUrl(serverBaseUrl);
    final hw = await _fingerprintService.collect();
    final resp = await _apiClient.checkActivationStatus(
      serverBaseUrl: serverBaseUrl,
      idpToken: idpToken,
      hwComponents: hw.nonNullComponents,
      hwFingerprint: hw.primaryFingerprint,
      appVersion: _appVersion,
    );
    if (!resp.isActivated) {
      return (response: resp, evaluation: null);
    }
    final eval = await activateWithVerifiedAccountToken(
      token: resp.token!,
      serverTimeUtc: resp.serverTimeUtc,
      db: db,
      syncDao: syncDao,
    );
    return (response: resp, evaluation: eval);
  }

  String _computeAutoTrialMac(int startEpoch, HardwareSnapshot hw) {
    final hmac = Hmac(
      sha256,
      utf8.encode('$_autoTrialPepper:${hw.primaryFingerprint}'),
    );
    return hmac.convert(utf8.encode('autotrial:v1:$startEpoch')).toString();
  }
}

