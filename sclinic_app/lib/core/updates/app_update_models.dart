import 'dart:convert';

import 'package:equatable/equatable.dart';

/// Semantic version + build number pair (`major.minor.patch+build`).
class AppVersionInfo extends Equatable implements Comparable<AppVersionInfo> {
  const AppVersionInfo({
    required this.version,
    required this.build,
  });

  final String version;
  final int build;

  String get tag => 'v$version+$build';

  static List<int> parseSemVer(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx >= 0) {
      cleaned = cleaned.substring(0, plusIdx);
    }
    final dashIdx = cleaned.indexOf('-');
    if (dashIdx >= 0) {
      cleaned = cleaned.substring(0, dashIdx);
    }
    final parts = cleaned.split('.');
    final result = <int>[0, 0, 0];
    for (var i = 0; i < 3 && i < parts.length; i++) {
      result[i] = int.tryParse(parts[i].trim()) ?? 0;
    }
    return result;
  }

  static int compareSemVer(String a, String b) {
    final pa = parseSemVer(a);
    final pb = parseSemVer(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) {
        return pa[i].compareTo(pb[i]);
      }
    }
    return 0;
  }

  @override
  int compareTo(AppVersionInfo other) {
    final semverCmp = compareSemVer(version, other.version);
    if (semverCmp != 0) return semverCmp;
    return build.compareTo(other.build);
  }

  bool isNewerThan(AppVersionInfo other) => compareTo(other) > 0;

  bool isBelowVersion(String minVersion) {
    if (minVersion.trim().isEmpty) return false;
    return compareSemVer(version, minVersion) < 0;
  }

  @override
  List<Object?> get props => [version, build];
}

/// Machine-readable release manifest served at
/// `https://downloads.suezat.com/apps/sclinic/windows/latest.json`.
class AppReleaseManifest extends Equatable {
  const AppReleaseManifest({
    required this.product,
    required this.displayName,
    required this.platform,
    required this.version,
    required this.build,
    required this.minSupportedVersion,
    required this.mandatory,
    required this.filename,
    required this.sizeBytes,
    required this.sha256,
    required this.downloadUrl,
    required this.releaseNotesAr,
    required this.releaseNotesEn,
    this.publishedAtUtc,
    this.signatureEd25519,
    this.signatureKeyId = 1,
  });

  final String product;
  final String displayName;
  final String platform;
  final String version;
  final int build;
  final String minSupportedVersion;
  final bool mandatory;
  final String filename;
  final int sizeBytes;
  final String sha256;
  final String downloadUrl;
  final String releaseNotesAr;
  final String releaseNotesEn;
  final DateTime? publishedAtUtc;
  final String? signatureEd25519;
  final int signatureKeyId;

  String get canonicalSigningPayload =>
      'v1|$product|$platform|$version|$build|${sha256.toLowerCase()}|$downloadUrl';

  AppVersionInfo get versionInfo =>
      AppVersionInfo(version: version, build: build);

  bool isMandatoryFor(AppVersionInfo current) =>
      mandatory || current.isBelowVersion(minSupportedVersion);

  factory AppReleaseManifest.fromJsonString(String raw) {
    var clean = raw.trim();
    // Defensively strip UTF-8 BOM if present.
    if (clean.startsWith('\uFEFF')) {
      clean = clean.substring(1).trimLeft();
    }
    final decoded = jsonDecode(clean);
    if (decoded is! Map) {
      throw const FormatException('بيان التحديث غير صالح (JSON غير متوقع).');
    }
    return AppReleaseManifest.fromJson(Map<String, dynamic>.from(decoded));
  }

  factory AppReleaseManifest.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] ?? '').toString().trim();
    final buildRaw = json['build'];
    final build = buildRaw is int
        ? buildRaw
        : int.tryParse(buildRaw?.toString() ?? '') ?? 0;
    final filename = (json['filename'] ?? '').toString().trim();
    final sha256 = (json['sha256'] ?? '').toString().trim().toLowerCase();
    final downloadUrl = (json['download_url'] ?? '').toString().trim();

    if (version.isEmpty ||
        build <= 0 ||
        filename.isEmpty ||
        sha256.isEmpty ||
        downloadUrl.isEmpty) {
      throw const FormatException('حقول بيان التحديث غير مكتملة.');
    }

    final sizeRaw = json['size_bytes'];
    final sizeBytes = sizeRaw is int
        ? sizeRaw
        : int.tryParse(sizeRaw?.toString() ?? '') ?? 0;
    final publishedRaw = json['published_at_utc']?.toString();
    final sigRaw = json['signature_ed25519']?.toString().trim();
    final keyIdRaw = json['signature_key_id'];
    final keyId = keyIdRaw is int
        ? keyIdRaw
        : int.tryParse(keyIdRaw?.toString() ?? '') ?? 1;

    return AppReleaseManifest(
      product: (json['product'] ?? 'sclinic').toString().trim(),
      displayName: (json['display_name'] ?? 'SClinic ERP').toString().trim(),
      platform: (json['platform'] ?? 'windows').toString().trim(),
      version: version,
      build: build,
      minSupportedVersion:
          (json['min_supported_version'] ?? version).toString().trim(),
      mandatory: json['mandatory'] == true,
      filename: filename,
      sizeBytes: sizeBytes,
      sha256: sha256,
      downloadUrl: downloadUrl,
      releaseNotesAr: (json['release_notes_ar'] ?? '').toString().trim(),
      releaseNotesEn: (json['release_notes_en'] ?? '').toString().trim(),
      publishedAtUtc:
          publishedRaw != null ? DateTime.tryParse(publishedRaw)?.toUtc() : null,
      signatureEd25519: (sigRaw == null || sigRaw.isEmpty) ? null : sigRaw,
      signatureKeyId: keyId > 0 ? keyId : 1,
    );
  }

  @override
  List<Object?> get props => [
        product,
        version,
        build,
        minSupportedVersion,
        mandatory,
        filename,
        sizeBytes,
        sha256,
        downloadUrl,
        releaseNotesAr,
        releaseNotesEn,
        signatureEd25519,
        signatureKeyId,
      ];
}

/// Persisted metadata for an installer downloaded & SHA-256 verified in the
/// background, awaiting silent installation on the next application reopen.
class StagedUpdateRecord extends Equatable {
  const StagedUpdateRecord({
    required this.version,
    required this.build,
    required this.minSupportedVersion,
    required this.mandatory,
    required this.filename,
    required this.installerPath,
    required this.sha256,
    required this.sizeBytes,
    required this.releaseNotesAr,
    required this.releaseNotesEn,
    required this.stagedAtUtc,
    this.attempts = 0,
    this.installDir,
  });

  final String version;
  final int build;
  final String minSupportedVersion;
  final bool mandatory;
  final String filename;
  final String installerPath;
  final String sha256;
  final int sizeBytes;
  final String releaseNotesAr;
  final String releaseNotesEn;
  final DateTime stagedAtUtc;
  final int attempts;
  final String? installDir;

  AppVersionInfo get versionInfo =>
      AppVersionInfo(version: version, build: build);

  StagedUpdateRecord copyWith({
    int? attempts,
  }) {
    return StagedUpdateRecord(
      version: version,
      build: build,
      minSupportedVersion: minSupportedVersion,
      mandatory: mandatory,
      filename: filename,
      installerPath: installerPath,
      sha256: sha256,
      sizeBytes: sizeBytes,
      releaseNotesAr: releaseNotesAr,
      releaseNotesEn: releaseNotesEn,
      stagedAtUtc: stagedAtUtc,
      attempts: attempts ?? this.attempts,
      installDir: installDir,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'build': build,
        'min_supported_version': minSupportedVersion,
        'mandatory': mandatory,
        'filename': filename,
        'installer_path': installerPath,
        'sha256': sha256,
        'size_bytes': sizeBytes,
        'release_notes_ar': releaseNotesAr,
        'release_notes_en': releaseNotesEn,
        'staged_at_utc': stagedAtUtc.toUtc().toIso8601String(),
        'attempts': attempts,
        if (installDir != null && installDir!.isNotEmpty)
          'install_dir': installDir,
      };

  factory StagedUpdateRecord.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] ?? '').toString().trim();
    final buildRaw = json['build'];
    final build = buildRaw is int
        ? buildRaw
        : int.tryParse(buildRaw?.toString() ?? '') ?? 0;
    final installerPath = (json['installer_path'] ?? '').toString().trim();
    final sha256 = (json['sha256'] ?? '').toString().trim().toLowerCase();
    final filename = (json['filename'] ?? '').toString().trim();

    if (version.isEmpty ||
        build <= 0 ||
        installerPath.isEmpty ||
        sha256.isEmpty ||
        filename.isEmpty) {
      throw const FormatException('بيانات التحديث المجهّز غير مكتملة.');
    }

    final sizeRaw = json['size_bytes'];
    final attemptsRaw = json['attempts'];
    final stagedAtRaw = json['staged_at_utc']?.toString();

    return StagedUpdateRecord(
      version: version,
      build: build,
      minSupportedVersion:
          (json['min_supported_version'] ?? version).toString().trim(),
      mandatory: json['mandatory'] == true,
      filename: filename,
      installerPath: installerPath,
      sha256: sha256,
      sizeBytes: sizeRaw is int
          ? sizeRaw
          : int.tryParse(sizeRaw?.toString() ?? '') ?? 0,
      releaseNotesAr: (json['release_notes_ar'] ?? '').toString().trim(),
      releaseNotesEn: (json['release_notes_en'] ?? '').toString().trim(),
      stagedAtUtc: (stagedAtRaw != null ? DateTime.tryParse(stagedAtRaw) : null)
              ?.toUtc() ??
          DateTime.now().toUtc(),
      attempts: attemptsRaw is int
          ? attemptsRaw
          : int.tryParse(attemptsRaw?.toString() ?? '') ?? 0,
      installDir: json['install_dir']?.toString().trim(),
    );
  }

  @override
  List<Object?> get props => [
        version,
        build,
        mandatory,
        filename,
        installerPath,
        sha256,
        attempts,
        installDir,
      ];
}

enum StagedUpdateApplyStatus {
  noPendingUpdate,
  appliedAndExiting,
  alreadyUpToDateCleanedUp,
  invalidOrCleanedUp,
}

/// Outcome of checking & applying a staged update on application startup.
class StagedUpdateApplyResult extends Equatable {
  const StagedUpdateApplyResult._({
    required this.status,
    this.stagedUpdate,
    this.updatedToVersion,
    this.releaseNotesAr,
    this.reason,
  });

  const StagedUpdateApplyResult.none()
      : this._(status: StagedUpdateApplyStatus.noPendingUpdate);

  const StagedUpdateApplyResult.launched(StagedUpdateRecord record)
      : this._(
          status: StagedUpdateApplyStatus.appliedAndExiting,
          stagedUpdate: record,
        );

  const StagedUpdateApplyResult.alreadyUpToDate({
    required String version,
    String releaseNotesAr = '',
  }) : this._(
          status: StagedUpdateApplyStatus.alreadyUpToDateCleanedUp,
          updatedToVersion: version,
          releaseNotesAr: releaseNotesAr,
        );

  const StagedUpdateApplyResult.invalidOrCleanedUp(String reason)
      : this._(
          status: StagedUpdateApplyStatus.invalidOrCleanedUp,
          reason: reason,
        );

  final StagedUpdateApplyStatus status;
  final StagedUpdateRecord? stagedUpdate;
  final String? updatedToVersion;
  final String? releaseNotesAr;
  final String? reason;

  bool get shouldExitImmediately =>
      status == StagedUpdateApplyStatus.appliedAndExiting;

  @override
  List<Object?> get props => [
        status,
        stagedUpdate,
        updatedToVersion,
        releaseNotesAr,
        reason,
      ];
}

/// Outcome of a background check + download + SHA-256 staging cycle.
class AppUpdateCheckResult extends Equatable {
  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.manifest,
    this.stagedUpdate,
    this.alreadyStaged = false,
  });

  final AppVersionInfo currentVersion;
  final AppReleaseManifest manifest;
  final StagedUpdateRecord? stagedUpdate;
  final bool alreadyStaged;

  bool get hasUpdate => stagedUpdate != null;

  @override
  List<Object?> get props => [
        currentVersion,
        manifest,
        stagedUpdate,
        alreadyStaged,
      ];
}
