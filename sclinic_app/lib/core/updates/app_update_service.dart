// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import 'app_update_models.dart';

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => 'AppUpdateException: $message';
}

typedef DetachedProcessLauncher = Future<void> Function(
  String executable,
  List<String> arguments,
);

/// Offline-first, zero-disruption updater for SClinic Windows desktop:
/// - **During runtime**: silently checks `latest.json`, downloads the installer
///   in the background, verifies its SHA-256 digest, and writes
///   `pending_update.json`. It **never** executes the installer while the app
///   is running.
/// - **On next reopen (`main()`)**: before opening SQLCipher DB or starting LAN
///   services, re-verifies SHA-256, launches the staged Inno Setup installer
///   silently with `/RESTARTAPP=1`, and signals `main()` to exit cleanly so the
///   installer upgrades in-place and automatically relaunches SClinic.
class AppUpdateService {
  AppUpdateService({
    Dio? dio,
    String? manifestUrl,
    Set<String>? allowedDownloadHosts,
    Directory? updatesDirOverride,
    Future<AppVersionInfo> Function()? currentVersionProvider,
    DetachedProcessLauncher? detachedProcessLauncher,
    bool Function()? isWindowsPlatform,
    String? installDirOverride,
    int maxApplyAttempts = defaultMaxApplyAttempts,
    Map<int, String>? signingPublicKeysBase64,
    bool? requireSignedManifest,
  })  : _dio = dio ?? Dio(),
        _manifestUrl = manifestUrl ?? defaultManifestUrl,
        _allowedDownloadHosts = allowedDownloadHosts ?? defaultAllowedHosts,
        _updatesDirOverride = updatesDirOverride,
        _currentVersionProvider = currentVersionProvider,
        _detachedProcessLauncher =
            detachedProcessLauncher ?? _defaultDetachedLauncher,
        _isWindowsPlatform = isWindowsPlatform ?? (() => Platform.isWindows),
        _installDirOverride = installDirOverride,
        _maxApplyAttempts = maxApplyAttempts,
        _signingPublicKeysBase64 =
            signingPublicKeysBase64 ?? defaultSigningPublicKeysBase64,
        _requireSignedManifest =
            requireSignedManifest ?? _envRequireSignedManifest;

  static const String _envUpdatePubKeyV1 = String.fromEnvironment(
    'SCLINIC_UPDATE_PUBKEY_V1',
    defaultValue: 'OTLqNxhPEN7WOQzlDsET4QIVEYP/cbRVKseC6MG9zac=',
  );

  static const bool _envRequireSignedManifest = bool.fromEnvironment(
    'REQUIRE_SIGNED_MANIFEST',
    defaultValue: false,
  );

  static Map<int, String> get defaultSigningPublicKeysBase64 => {
        1: _envUpdatePubKeyV1,
      };

  static const String defaultManifestUrl = String.fromEnvironment(
    'SCLINIC_UPDATE_MANIFEST_URL',
    defaultValue:
        'https://downloads.suezat.com/apps/sclinic/windows/latest.json',
  );

  static const String _fallbackVersion = String.fromEnvironment(
    'SCLINIC_APP_VERSION',
    defaultValue: '1.0.0',
  );

  static const int _fallbackBuild = int.fromEnvironment(
    'SCLINIC_APP_BUILD',
    defaultValue: 1,
  );

  static const Set<String> defaultAllowedHosts = {
    'downloads.suezat.com',
    'download.suezat.com',
  };

  static const String pendingFileName = 'pending_update.json';
  static const int defaultMaxApplyAttempts = 2;

  static final RegExp _sha256HexPattern = RegExp(r'^[a-f0-9]{64}$');

  final Dio _dio;
  final String _manifestUrl;
  final Set<String> _allowedDownloadHosts;
  final Directory? _updatesDirOverride;
  final Future<AppVersionInfo> Function()? _currentVersionProvider;
  final DetachedProcessLauncher _detachedProcessLauncher;
  final bool Function() _isWindowsPlatform;
  final String? _installDirOverride;
  final int _maxApplyAttempts;
  final Map<int, String> _signingPublicKeysBase64;
  final bool _requireSignedManifest;
  final Ed25519 _ed25519 = Ed25519();

  static Future<void> _defaultDetachedLauncher(
    String executable,
    List<String> arguments,
  ) async {
    await Process.start(
      executable,
      arguments,
      mode: ProcessStartMode.detached,
    );
  }

  /// Resolves the writable staging directory for downloaded updates.
  Future<Directory> resolveUpdatesDir() async {
    if (_updatesDirOverride != null) {
      if (!await _updatesDirOverride.exists()) {
        await _updatesDirOverride.create(recursive: true);
      }
      return _updatesDirOverride;
    }

    final localAppData = Platform.environment['LOCALAPPDATA'];
    final base = (localAppData != null && localAppData.isNotEmpty)
        ? p.join(localAppData, 'SClinic', 'updates')
        : p.join(Directory.systemTemp.path, 'SClinic', 'updates');
    final dir = Directory(base);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<AppVersionInfo> getCurrentVersion() async {
    if (_currentVersionProvider != null) {
      return _currentVersionProvider();
    }
    try {
      final info = await PackageInfo.fromPlatform();
      final version =
          info.version.trim().isNotEmpty ? info.version.trim() : _fallbackVersion;
      final build = int.tryParse(info.buildNumber.trim()) ?? _fallbackBuild;
      return AppVersionInfo(version: version, build: build > 0 ? build : 1);
    } catch (_) {
      return const AppVersionInfo(
        version: _fallbackVersion,
        build: _fallbackBuild,
      );
    }
  }

  Future<StagedUpdateRecord?> readStagedUpdate() async {
    final dir = await resolveUpdatesDir();
    final pendingFile = File(p.join(dir.path, pendingFileName));
    if (!await pendingFile.exists()) return null;
    try {
      final raw = await pendingFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return StagedUpdateRecord.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Called once at the very beginning of `main()` **before** opening SQLCipher
  /// DB or starting LAN services.
  ///
  /// - If a verified staged update newer than the running binary exists, launches
  ///   its silent Inno Setup installer detached with `/RESTARTAPP=1` and returns
  ///   [StagedUpdateApplyStatus.appliedAndExiting] so `main()` exits immediately.
  /// - If the running app is already `>= staged`, cleans up the staged installer
  ///   and returns [StagedUpdateApplyStatus.alreadyUpToDateCleanedUp].
  Future<StagedUpdateApplyResult> applyStagedUpdateOnStartup() async {
    if (!_isWindowsPlatform()) {
      return const StagedUpdateApplyResult.none();
    }

    final dir = await resolveUpdatesDir();
    final pendingFile = File(p.join(dir.path, pendingFileName));
    if (!await pendingFile.exists()) {
      return const StagedUpdateApplyResult.none();
    }

    final StagedUpdateRecord staged;
    try {
      final raw = await pendingFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await _cleanupStagingDir(dir);
        return const StagedUpdateApplyResult.invalidOrCleanedUp(
          'ملف حالة التحديث المجهّز تالف.',
        );
      }
      staged = StagedUpdateRecord.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      await _cleanupStagingDir(dir);
      return const StagedUpdateApplyResult.invalidOrCleanedUp(
        'تعذر قراءة بيانات التحديث المجهّز.',
      );
    }

    final current = await getCurrentVersion();

    // Update was already applied on the previous launch -> clean up artifacts.
    if (!staged.versionInfo.isNewerThan(current)) {
      await _cleanupStagingDir(dir);
      return StagedUpdateApplyResult.alreadyUpToDate(
        version: current.version,
        releaseNotesAr: staged.releaseNotesAr,
      );
    }

    // Circuit breaker: prevent infinite relaunch loops if the installer fails.
    if (staged.attempts >= _maxApplyAttempts) {
      await _cleanupStagingDir(dir);
      return const StagedUpdateApplyResult.invalidOrCleanedUp(
        'تم تجاوز الحد الأقصى لمحاولات تطبيق التحديث — سيتم تخطيه مؤقتاً.',
      );
    }

    final installerFile = File(staged.installerPath);
    if (!_isInsideDirectory(installerFile.path, dir.path) ||
        !await installerFile.exists()) {
      await _cleanupStagingDir(dir);
      return const StagedUpdateApplyResult.invalidOrCleanedUp(
        'ملف المثبّت المجهّز غير موجود.',
      );
    }

    if (!_sha256HexPattern.hasMatch(staged.sha256)) {
      await _cleanupStagingDir(dir);
      return const StagedUpdateApplyResult.invalidOrCleanedUp(
        'بصمة SHA-256 غير صالحة.',
      );
    }

    final actualSha = await computeFileSha256(installerFile);
    if (actualSha != staged.sha256) {
      await _cleanupStagingDir(dir);
      return const StagedUpdateApplyResult.invalidOrCleanedUp(
        'فشل التحقق من بصمة SHA-256 قبل التثبيت — تم حذف الملف.',
      );
    }

    final updatedRecord = staged.copyWith(attempts: staged.attempts + 1);
    await _writePendingRecord(dir, updatedRecord);

    final installDir = (staged.installDir != null &&
            staged.installDir!.trim().isNotEmpty)
        ? staged.installDir!.trim()
        : _resolveCurrentInstallDir();

    final args = <String>[
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/SP-',
      '/CLOSEAPPLICATIONS',
      '/RESTARTAPP=1',
      if (installDir != null && installDir.isNotEmpty) '/DIR=$installDir',
    ];

    try {
      await _detachedProcessLauncher(installerFile.path, args);
    } catch (e) {
      return StagedUpdateApplyResult.invalidOrCleanedUp(
        'تعذر تشغيل مثبّت التحديث: $e',
      );
    }

    return StagedUpdateApplyResult.launched(updatedRecord);
  }

  /// Checks `latest.json` and, if a newer version exists, downloads + verifies
  /// SHA-256 + stages it into `pending_update.json` for application on the next
  /// reopen. **Never** launches the installer during active work.
  Future<AppUpdateCheckResult> checkAndStageInBackground({
    void Function(double progress)? onDownloadProgress,
    CancelToken? cancelToken,
  }) async {
    final current = await getCurrentVersion();
    final manifest = await fetchLatestManifest(cancelToken: cancelToken);

    if (!manifest.versionInfo.isNewerThan(current)) {
      return AppUpdateCheckResult(
        currentVersion: current,
        manifest: manifest,
      );
    }

    final dir = await resolveUpdatesDir();
    final existing = await readStagedUpdate();
    if (existing != null &&
        !manifest.versionInfo.isNewerThan(existing.versionInfo) &&
        existing.sha256 == manifest.sha256 &&
        _isInsideDirectory(existing.installerPath, dir.path)) {
      final existingFile = File(existing.installerPath);
      if (await existingFile.exists()) {
        final verifiedSha = await computeFileSha256(existingFile);
        if (verifiedSha == existing.sha256) {
          onDownloadProgress?.call(1.0);
          return AppUpdateCheckResult(
            currentVersion: current,
            manifest: manifest,
            stagedUpdate: existing,
            alreadyStaged: true,
          );
        }
      }
    }

    _validateManifestForDownload(manifest);
    await _verifyManifestSignature(manifest);

    final safeFilename = p.basename(manifest.filename);
    final finalInstallerPath = p.join(dir.path, safeFilename);
    final partFile = File('$finalInstallerPath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    try {
      await _dio.download(
        manifest.downloadUrl,
        partFile.path,
        cancelToken: cancelToken,
        deleteOnError: true,
        options: Options(
          receiveTimeout: const Duration(minutes: 10),
          sendTimeout: const Duration(seconds: 15),
        ),
        onReceiveProgress: (received, total) {
          final effectiveTotal = total > 0 ? total : manifest.sizeBytes;
          if (effectiveTotal > 0) {
            final ratio = (received / effectiveTotal).clamp(0.0, 1.0);
            onDownloadProgress?.call(ratio);
          }
        },
      );
    } on DioException catch (e) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      throw AppUpdateException(
        'تعذر تنزيل التحديث في الخلفية: ${e.message ?? e.type.name}',
      );
    }

    final downloadedSha = await computeFileSha256(partFile);
    if (downloadedSha != manifest.sha256) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      throw const AppUpdateException(
        'بصمة التحقق SHA-256 لملف التحديث غير مطابقة — تم إلغاء التجهيز حفاظاً على الأمان.',
      );
    }

    final finalFile = File(finalInstallerPath);
    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    await partFile.rename(finalInstallerPath);

    // Clean any previous older staged installers in updates dir.
    await _cleanupOtherInstallers(dir, keepFileName: safeFilename);

    final record = StagedUpdateRecord(
      version: manifest.version,
      build: manifest.build,
      minSupportedVersion: manifest.minSupportedVersion,
      mandatory: manifest.isMandatoryFor(current),
      filename: safeFilename,
      installerPath: finalInstallerPath,
      sha256: manifest.sha256,
      sizeBytes: manifest.sizeBytes > 0
          ? manifest.sizeBytes
          : await finalFile.length(),
      releaseNotesAr: manifest.releaseNotesAr,
      releaseNotesEn: manifest.releaseNotesEn,
      stagedAtUtc: DateTime.now().toUtc(),
      attempts: 0,
      installDir: _resolveCurrentInstallDir(),
    );

    await _writePendingRecord(dir, record);
    onDownloadProgress?.call(1.0);

    return AppUpdateCheckResult(
      currentVersion: current,
      manifest: manifest,
      stagedUpdate: record,
      alreadyStaged: false,
    );
  }

  Future<AppReleaseManifest> fetchLatestManifest({
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<String>(
        _manifestUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final body = response.data;
      if (body == null || body.trim().isEmpty) {
        throw const AppUpdateException('استجابة بيان التحديث فارغة.');
      }
      return AppReleaseManifest.fromJsonString(body);
    } on DioException catch (e) {
      throw AppUpdateException(
        'تعذر الاتصال بخادم التحديثات: ${e.message ?? e.type.name}',
      );
    } on FormatException catch (e) {
      throw AppUpdateException(e.message);
    }
  }

  Future<void> _verifyManifestSignature(AppReleaseManifest manifest) async {
    final sigB64 = manifest.signatureEd25519?.trim() ?? '';
    if (sigB64.isEmpty) {
      if (_requireSignedManifest) {
        throw const AppUpdateException(
          'بيان التحديث غير موقّع رقمياً — تم رفض التحديث حفاظاً على الأمان.',
        );
      }
      return;
    }

    final pubKeyB64 = _signingPublicKeysBase64[manifest.signatureKeyId]?.trim() ?? '';
    if (pubKeyB64.isEmpty) {
      throw const AppUpdateException(
        'التوقيع الرقمي (Ed25519) لبيان التحديث غير صالح — تم إلغاء التحديث حفاظاً على الأمان.',
      );
    }

    try {
      final pubBytes = base64Decode(pubKeyB64);
      final sigBytes = base64Decode(sigB64);
      if (pubBytes.length != 32 || sigBytes.length != 64) {
        throw const FormatException('Invalid Ed25519 key or signature length');
      }
      final valid = await _ed25519.verify(
        utf8.encode(manifest.canonicalSigningPayload),
        signature: Signature(
          sigBytes,
          publicKey: SimplePublicKey(pubBytes, type: KeyPairType.ed25519),
        ),
      );
      if (!valid) {
        throw const AppUpdateException(
          'التوقيع الرقمي (Ed25519) لبيان التحديث غير صالح — تم إلغاء التحديث حفاظاً على الأمان.',
        );
      }
    } on AppUpdateException {
      rethrow;
    } catch (_) {
      throw const AppUpdateException(
        'التوقيع الرقمي (Ed25519) لبيان التحديث غير صالح — تم إلغاء التحديث حفاظاً على الأمان.',
      );
    }
  }

  Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  void _validateManifestForDownload(AppReleaseManifest manifest) {
    final uri = Uri.tryParse(manifest.downloadUrl);
    if (uri == null || uri.scheme.toLowerCase() != 'https') {
      throw const AppUpdateException(
        'رابط تنزيل التحديث غير آمن (يجب أن يستخدم HTTPS).',
      );
    }
    if (_allowedDownloadHosts.isNotEmpty &&
        !_allowedDownloadHosts.contains(uri.host.toLowerCase())) {
      throw AppUpdateException(
        'مصدر التحديث (${uri.host}) غير مصرح به.',
      );
    }
    final safeName = p.basename(manifest.filename);
    if (safeName != manifest.filename ||
        !safeName.toLowerCase().endsWith('.exe')) {
      throw const AppUpdateException('اسم ملف المثبّت في بيان التحديث غير صالح.');
    }
    if (!_sha256HexPattern.hasMatch(manifest.sha256)) {
      throw const AppUpdateException(
        'بصمة SHA-256 غير صالحة في بيان التحديث.',
      );
    }
  }

  String? _resolveCurrentInstallDir() {
    if (_installDirOverride != null) return _installDirOverride;
    try {
      final exeFile = File(Platform.resolvedExecutable);
      if (p.basename(exeFile.path).toLowerCase() == 'sclinic_app.exe') {
        return exeFile.parent.path;
      }
    } catch (_) {}
    return null;
  }

  bool _isInsideDirectory(String filePath, String dirPath) {
    final normFile = p.normalize(p.absolute(filePath)).toLowerCase();
    final normDir = p.normalize(p.absolute(dirPath)).toLowerCase();
    return p.isWithin(normDir, normFile);
  }

  Future<void> _writePendingRecord(
    Directory dir,
    StagedUpdateRecord record,
  ) async {
    final target = File(p.join(dir.path, pendingFileName));
    final tmp = File(p.join(dir.path, '$pendingFileName.tmp'));
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(record.toJson()),
      flush: true,
    );
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  Future<void> _cleanupOtherInstallers(
    Directory dir, {
    required String keepFileName,
  }) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name == keepFileName || name == pendingFileName) continue;
      if (name.toLowerCase().endsWith('.exe') ||
          name.toLowerCase().endsWith('.part')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _cleanupStagingDir(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      try {
        await entity.delete();
      } catch (_) {}
    }
  }
}
