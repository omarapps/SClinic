import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

typedef FailureTelemetryCallback = void Function({
  required String operation,
  required Object error,
  StackTrace? stack,
  Map<String, dynamic>? context,
});

/// Non-intrusive crash & business-failure telemetry reporter posting to
/// SuezatIdP `POST /api/mobile/crash-reports` (`X-App-Id: sclinic`).
///
/// Uses an isolated [Dio] instance so telemetry can never re-enter app
/// interceptors or block offline-first UI flows.
class SClinicCrashReporter {
  static const int maxReportsPerSession = 10;
  static const Duration dedupWindow = Duration(seconds: 60);
  static const String defaultIdpBaseUrl = String.fromEnvironment(
    'IDP_BASE_URL',
    defaultValue: 'https://auth.suezat.com',
  );

  final Dio _dio;
  final String _endpointPath;

  String _appVersion;
  int? _appBuild;
  String? _deviceId;
  Future<String?> Function()? _readAccessToken;

  final Map<String, DateTime> _recentFingerprints = {};
  int _sentThisSession = 0;

  SClinicCrashReporter({
    String? baseUrl,
    String appVersion = '1.0.0',
    int? appBuild = 1,
    String? deviceId,
    Future<String?> Function()? readAccessToken,
    String endpointPath = '/api/mobile/crash-reports',
    Dio? customDio,
  }) : this._internal(
          baseUrl: baseUrl,
          appVersion: appVersion,
          appBuild: appBuild,
          deviceId: deviceId,
          readAccessToken: readAccessToken,
          endpointPath: endpointPath,
          customDio: customDio,
        );

  SClinicCrashReporter._internal({
    String? baseUrl,
    required this._appVersion,
    required this._appBuild,
    required this._deviceId,
    required this._readAccessToken,
    required this._endpointPath,
    Dio? customDio,
  }) : _dio = customDio ??
            Dio(
              BaseOptions(
                baseUrl: _normalizeBaseUrl(baseUrl ?? defaultIdpBaseUrl),
                connectTimeout: const Duration(seconds: 5),
                receiveTimeout: const Duration(seconds: 5),
                sendTimeout: const Duration(seconds: 5),
                headers: const {
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                  'X-Client-Platform': 'desktop',
                },
              ),
            );

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'https://auth.suezat.com';
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  void setDeviceId(String? deviceId) {
    final clean = deviceId?.trim();
    if (clean != null && clean.isNotEmpty) {
      _deviceId = clean;
    }
  }

  void setAppVersion(String version, [int? build]) {
    final clean = version.trim();
    if (clean.isNotEmpty) {
      _appVersion = clean;
    }
    if (build != null && build > 0) {
      _appBuild = build;
    }
  }

  void setAccessTokenProvider(Future<String?> Function()? provider) {
    _readAccessToken = provider;
  }

  Future<void> recordError(
    Object error,
    StackTrace? stack, {
    bool isFatal = false,
    String? route,
    Map<String, dynamic>? context,
  }) async {
    if (_sentThisSession >= maxReportsPerSession) return;

    final errorType = error.runtimeType.toString();
    final message = _truncate(error.toString(), 4000);
    if (message.isEmpty) return;

    final fingerprint = '$errorType|${route ?? ''}|$message';
    final now = DateTime.now();
    final prev = _recentFingerprints[fingerprint];
    if (prev != null && now.difference(prev) < dedupWindow) {
      return;
    }

    _recentFingerprints[fingerprint] = now;
    _sentThisSession++;

    try {
      String? token;
      if (_readAccessToken != null) {
        try {
          token = await _readAccessToken!();
        } catch (_) {
          token = null;
        }
      }

      final headers = <String, String>{
        'X-App-Id': 'sclinic',
        'X-App-OS': _normalizedPlatform(),
        'X-App-Version': _appVersion,
        if (_appBuild != null) 'X-App-Build': '$_appBuild',
        if (_deviceId != null && _deviceId!.isNotEmpty)
          'X-Device-Id': _truncate(_deviceId!, 191),
        'X-Device-Model': _truncate(Platform.localHostname, 120),
        'X-OS-Version': _truncate(Platform.operatingSystemVersion, 50),
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      final stackString =
          stack != null ? _truncate(stack.toString(), 16000) : null;

      await _dio.post<dynamic>(
        _endpointPath,
        data: {
          'error_type': _truncate(errorType, 191),
          'message': message,
          if (stackString != null && stackString.isNotEmpty)
            'stack_trace': stackString,
          if (route != null && route.isNotEmpty) 'route': _truncate(route, 255),
          'is_fatal': isFatal,
          if (context != null && context.isNotEmpty)
            'context': _scrubContext(context, 0),
        },
        options: Options(headers: headers),
      );
    } catch (_) {
      // Telemetry reporting must never throw or disrupt offline workflows.
    }
  }

  void recordErrorFireAndForget(
    Object error,
    StackTrace? stack, {
    bool isFatal = false,
    String? route,
    Map<String, dynamic>? context,
  }) {
    unawaited(
      recordError(
        error,
        stack,
        isFatal: isFatal,
        route: route,
        context: context,
      ),
    );
  }

  void recordBusinessFailure({
    required String operation,
    required Object error,
    StackTrace? stack,
    Map<String, dynamic>? context,
  }) {
    final mergedContext = <String, dynamic>{
      'operation': operation,
      ...?context,
    };
    recordErrorFireAndForget(
      error,
      stack,
      isFatal: false,
      route: 'op:$operation',
      context: mergedContext,
    );
  }

  static String _normalizedPlatform() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'windows';
  }

  String _truncate(String value, int maxLength) {
    final trimmed = value.trim();
    if (trimmed.length <= maxLength) return trimmed;
    return trimmed.substring(0, maxLength);
  }

  static const int _maxContextDepth = 3;
  static const int _maxContextEntries = 25;
  static const int _maxContextItemLength = 500;
  static const int _maxContextListItems = 25;

  static const Set<String> _redactedContextKeys = {
    'accesstoken',
    'apikey',
    'authorization',
    'cookie',
    'dek',
    'hmacsecret',
    'idptoken',
    'idtoken',
    'jwt',
    'licensekey',
    'otp',
    'passwd',
    'password',
    'pin',
    'privatekey',
    'pwd',
    'recoverykey',
    'refreshtoken',
    'secret',
    'sessionid',
    'token',
  };

  Map<String, dynamic> _scrubContext(Map<String, dynamic> context, int depth) {
    final scrubbed = <String, dynamic>{};
    for (final entry in context.entries.take(_maxContextEntries)) {
      final key = entry.key.toString();
      scrubbed[key] = _isSensitiveKey(key)
          ? '<redacted>'
          : _boundValue(entry.value, depth + 1);
    }
    return scrubbed;
  }

  bool _isSensitiveKey(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp(r'[-_ ]'), '');
    return _redactedContextKeys.any(normalized.contains);
  }

  dynamic _boundValue(Object? value, int depth) {
    if (depth > _maxContextDepth) return '<truncated>';
    if (value is String) return _truncate(value, _maxContextItemLength);
    if (value is List) {
      return value
          .take(_maxContextListItems)
          .map((e) => _boundValue(e, depth + 1))
          .toList();
    }
    if (value is Map) {
      final nested = <String, dynamic>{};
      value.forEach((k, v) => nested['$k'] = v);
      return _scrubContext(nested, depth);
    }
    return value;
  }
}
