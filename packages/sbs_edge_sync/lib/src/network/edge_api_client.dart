import 'package:dio/dio.dart';

import '../models/edge_models.dart';

class EdgeApiClient {
  EdgeApiClient({
    required this.baseUrl,
    Dio? dio,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 30),
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: _normalizeBaseUrl(baseUrl),
                connectTimeout: connectTimeout,
                receiveTimeout: receiveTimeout,
                headers: const {
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                },
              ),
            );

  String baseUrl;
  final Dio _dio;
  String? _deviceFingerprint;

  String? get deviceFingerprint => _deviceFingerprint;

  void setDeviceFingerprint(String? fingerprint) {
    final normalized = fingerprint?.trim();
    _deviceFingerprint = (normalized != null && normalized.isNotEmpty) ? normalized : null;
  }

  Map<String, String> _authHeaders(String bearerToken) {
    return {
      'Authorization': 'Bearer $bearerToken',
      if (_deviceFingerprint != null && _deviceFingerprint!.isNotEmpty)
        'X-Device-Fingerprint': _deviceFingerprint!,
    };
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/api')) {
      return trimmed.substring(0, trimmed.length - 4);
    }
    return trimmed;
  }

  void updateBaseUrl(String newBaseUrl) {
    baseUrl = newBaseUrl;
    _dio.options.baseUrl = _normalizeBaseUrl(newBaseUrl);
  }

  Future<EdgeWorkspaceProbeResult> probeWorkspace({
    required String appType,
    required String workspaceUrl,
    required String email,
    required String password,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/devices/probe',
        data: {
          'app_type': appType,
          'workspace_url': workspaceUrl,
          'email': email,
          'password': password,
        },
      );
      final data = _asMap(res.data?['data']);
      return EdgeWorkspaceProbeResult.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<EdgeRegistrationResult> registerDevice({
    required String appType,
    required String workspaceUrl,
    required String email,
    required String password,
    required String terminalName,
    required String deviceFingerprint,
    String? deviceSerial,
    String? hostname,
    String? appVersion,
    int? branchId,
    int? warehouseId,
    int? defaultCashboxId,
    String? licenseToken,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/devices/register',
        data: {
          'app_type': appType,
          'workspace_url': workspaceUrl,
          'email': email,
          'password': password,
          'terminal_name': terminalName,
          'device_fingerprint': deviceFingerprint,
          if (deviceSerial != null) 'device_serial': deviceSerial,
          if (hostname != null) 'hostname': hostname,
          if (appVersion != null) 'app_version': appVersion,
          if (branchId != null) 'branch_id': branchId,
          if (warehouseId != null) 'warehouse_id': warehouseId,
          if (defaultCashboxId != null) 'default_cashbox_id': defaultCashboxId,
          if (licenseToken != null && licenseToken.isNotEmpty) 'license_token': licenseToken,
        },
      );
      final data = _asMap(res.data?['data']);
      return EdgeRegistrationResult.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<EdgeRegistrationStatus> checkStatus({
    required String terminalUuid,
    String? deviceFingerprint,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/edge/devices/status',
        queryParameters: {
          'terminal_uuid': terminalUuid,
          if (deviceFingerprint != null) 'device_fingerprint': deviceFingerprint,
        },
      );
      final data = _asMap(res.data?['data']);
      return EdgeRegistrationStatus.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> pickUpCredential({
    required String terminalUuid,
    required String deviceFingerprint,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/devices/credential',
        data: {
          'terminal_uuid': terminalUuid,
          'device_fingerprint': deviceFingerprint,
        },
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> enrollWithPairingCode({
    required String pairingCode,
    String? appType,
    String? deviceFingerprint,
    String? deviceSerial,
    String? hostname,
    String? appVersion,
    String? licenseToken,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/devices/enroll-code',
        data: {
          'pairing_code': pairingCode,
          if (appType != null) 'app_type': appType,
          if (deviceFingerprint != null) 'device_fingerprint': deviceFingerprint,
          if (deviceSerial != null) 'device_serial': deviceSerial,
          if (hostname != null) 'hostname': hostname,
          if (appVersion != null) 'app_version': appVersion,
          if (licenseToken != null && licenseToken.isNotEmpty) 'license_token': licenseToken,
        },
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> heartbeat({
    required String bearerToken,
    String? appVersion,
    String? hostname,
    String? deviceSerial,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/edge/heartbeat',
        queryParameters: {
          if (appVersion != null) 'app_version': appVersion,
          if (hostname != null) 'hostname': hostname,
          if (deviceSerial != null) 'device_serial': deviceSerial,
        },
        options: Options(headers: _authHeaders(bearerToken)),
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> bootstrap({
    required String bearerToken,
    DateTime? since,
    List<String>? scopes,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/edge/bootstrap',
        queryParameters: {
          if (since != null) 'since': since.toUtc().toIso8601String(),
          if (scopes != null && scopes.isNotEmpty) 'scopes': scopes.join(','),
        },
        options: Options(headers: _authHeaders(bearerToken)),
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> syncDown({
    required String bearerToken,
    required int afterSeq,
    int limit = 200,
    bool includeOwn = false,
    List<String>? types,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/edge/sync/down',
        queryParameters: {
          'after_seq': afterSeq,
          'limit': limit,
          if (includeOwn) 'include_own': '1',
          if (types != null && types.isNotEmpty) 'types': types.join(','),
        },
        options: Options(headers: _authHeaders(bearerToken)),
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> syncUp({
    required String bearerToken,
    required List<Map<String, dynamic>> events,
    required List<Map<String, dynamic>> shifts,
    String? terminalUuid,
    String? appType,
    String? batchUuid,
    DateTime? sentAt,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/sync/up',
        data: {
          if (terminalUuid != null && terminalUuid.isNotEmpty) 'terminal_uuid': terminalUuid,
          if (appType != null && appType.isNotEmpty) 'app_type': appType,
          if (batchUuid != null && batchUuid.isNotEmpty) 'batch_uuid': batchUuid,
          if (sentAt != null) 'sent_at': sentAt.toUtc().toIso8601String(),
          if (events.isNotEmpty) 'events': events,
          if (shifts.isNotEmpty) 'shifts': shifts,
        },
        options: Options(headers: _authHeaders(bearerToken)),
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> voidEvent({
    required String bearerToken,
    required String clientUuid,
    required String voidClientUuid,
    required String reason,
    DateTime? occurredAt,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/edge/events/$clientUuid/void',
        data: {
          'void_client_uuid': voidClientUuid,
          'reason': reason,
          if (occurredAt != null) 'occurred_at': occurredAt.toUtc().toIso8601String(),
        },
        options: Options(headers: _authHeaders(bearerToken)),
      );
      return _asMap(res.data?['data']);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  static Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  EdgeException _mapError(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    final fallbackDetail = <String?>[
      e.message,
      e.error?.toString(),
      status != null ? 'HTTP $status' : null,
    ].firstWhere(
      (s) => s != null && s.trim().isNotEmpty && s.trim() != 'null',
      orElse: () => 'Network error (${e.type.name})',
    )!;
    String message = fallbackDetail;
    String? code;

    if (data is Map) {
      if (data['message'] != null) {
        message = data['message'].toString();
      }
      if (data['code'] != null) {
        code = data['code'].toString();
      }
    }

    final isUnauthorized = status == 401;
    final isRevoked = isUnauthorized || (status == 403 && code == 'TERMINAL_REVOKED');
    final isFingerprintMismatch = status == 403 && code == 'TERMINAL_FINGERPRINT_MISMATCH';
    final isLicenseInvalid = status == 403 &&
        code != null &&
        (code.startsWith('LICENSE_') || code.startsWith('TRIAL_'));

    return EdgeException(
      message,
      statusCode: status,
      code: code,
      isRevoked: isRevoked,
      isUnauthorized: isUnauthorized,
      isModuleDisabled: status == 503 &&
          (code == 'MODULE_DISABLED' || code == 'MODULE_KILL_SWITCHED'),
      isLicenseInvalid: isLicenseInvalid,
      isFingerprintMismatch: isFingerprintMismatch,
    );
  }
}

