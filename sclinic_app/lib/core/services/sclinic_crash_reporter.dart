import 'package:sbs_erp_updates/sbs_erp_updates.dart';

export 'package:sbs_erp_updates/sbs_erp_updates.dart'
    show FailureTelemetryCallback;

/// Non-intrusive crash & business-failure telemetry reporter posting to
/// SuezatIdP `POST /api/mobile/crash-reports` (`X-App-Id: sclinic`).
class SClinicCrashReporter extends SbsCrashReporter {
  static const int maxReportsPerSession = SbsCrashReporter.maxReportsPerSession;
  static const Duration dedupWindow = SbsCrashReporter.dedupWindow;
  static const String defaultIdpBaseUrl = SbsCrashReporter.defaultIdpBaseUrl;

  SClinicCrashReporter({
    super.baseUrl,
    super.appVersion = '1.0.0',
    super.appBuild = 1,
    super.deviceId,
    super.readAccessToken,
    super.endpointPath = '/api/mobile/crash-reports',
    super.customDio,
  }) : super(appId: 'sclinic');
}
