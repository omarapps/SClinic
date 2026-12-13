import 'package:sbs_erp_updates/sbs_erp_updates.dart' as shared;

export 'package:sbs_erp_updates/sbs_erp_updates.dart'
    show AppUpdateException, DetachedProcessLauncher;

/// Offline-first, zero-disruption updater for SClinic Windows desktop.
class AppUpdateService extends shared.AppUpdateService {
  AppUpdateService({
    super.dio,
    super.manifestUrl,
    super.allowedDownloadHosts,
    super.updatesDirOverride,
    super.currentVersionProvider,
    super.detachedProcessLauncher,
    super.isWindowsPlatform,
    super.installDirOverride,
    super.maxApplyAttempts = defaultMaxApplyAttempts,
    super.signingPublicKeysBase64,
    super.requireSignedManifest,
  }) : super(config: defaultConfig);

  static const String _envUpdatePubKeyV1 = String.fromEnvironment(
    'SCLINIC_UPDATE_PUBKEY_V1',
    defaultValue: shared.AppUpdateConfig.defaultPubKeyV1,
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

  static const Set<String> defaultAllowedHosts =
      shared.AppUpdateConfig.defaultAllowedHosts;

  static const String pendingFileName = shared.AppUpdateService.pendingFileName;
  static const int defaultMaxApplyAttempts =
      shared.AppUpdateService.defaultMaxApplyAttempts;

  static const shared.AppUpdateConfig defaultConfig = shared.AppUpdateConfig(
    productId: 'sclinic',
    displayName: 'SClinic ERP',
    stagingFolderName: 'SClinic',
    executableName: 'sclinic_app.exe',
    manifestUrl: defaultManifestUrl,
    fallbackVersion: _fallbackVersion,
    fallbackBuild: _fallbackBuild,
    signingPublicKeysBase64: {1: _envUpdatePubKeyV1},
    allowedDownloadHosts: defaultAllowedHosts,
    requireSignedManifest: _envRequireSignedManifest,
  );
}
