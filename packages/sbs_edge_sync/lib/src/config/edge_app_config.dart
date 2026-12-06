/// Declarative configuration for a companion app connecting to SBS Unified Edge Gateway.
class EdgeAppConfig {
  const EdgeAppConfig({
    required this.appType,
    required this.displayNameAr,
    required this.displayNameEn,
    required this.defaultBootstrapScopes,
    required this.supportedEventTypes,
    this.appVersion,
    this.supportsWarehouse = false,
    this.supportsCashbox = true,
    this.defaultBaseUrl = 'https://business.suezat.com',
    this.pollInterval = const Duration(seconds: 5),
    this.syncInterval = const Duration(seconds: 60),
    this.syncBatchSize = 50,
    this.storagePrefix = 'sbs_edge_',
  });

  final String appType;
  final String displayNameAr;
  final String displayNameEn;
  final List<String> defaultBootstrapScopes;
  final List<String> supportedEventTypes;
  final String? appVersion;
  final bool supportsWarehouse;
  final bool supportsCashbox;
  final String defaultBaseUrl;
  final Duration pollInterval;
  final Duration syncInterval;
  final int syncBatchSize;
  final String storagePrefix;
}

