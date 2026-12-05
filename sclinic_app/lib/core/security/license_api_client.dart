import 'package:dio/dio.dart';

class LicenseApiException implements Exception {
  const LicenseApiException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => 'LicenseApiException($code): $message';
}

class IdpAccountSession {
  const IdpAccountSession({
    required this.accessToken,
    required this.userId,
    required this.name,
    this.email,
    this.phone,
    this.activeLicenseCount = 0,
    this.pendingRequestRef,
    this.firstLicenseCustomerName,
    this.firstLicenseEdition,
  });

  final String accessToken;
  final String userId;
  final String name;
  final String? email;
  final String? phone;
  final int activeLicenseCount;
  final String? pendingRequestRef;
  final String? firstLicenseCustomerName;
  final String? firstLicenseEdition;
}

class IdpOAuthConfig {
  const IdpOAuthConfig({
    required this.authorizeUrl,
    required this.clientId,
    required this.scope,
  });

  final String authorizeUrl;
  final String clientId;
  final String scope;
}

class AccountActivationResponse {
  const AccountActivationResponse({
    required this.status,
    this.token,
    this.serverTimeUtc,
    this.requestRef,
    this.message,
  });

  final String status; // 'activated' | 'pending_approval' | 'trial_lead' | 'no_request'
  final String? token;
  final DateTime? serverTimeUtc;
  final String? requestRef;
  final String? message;

  bool get isActivated => status == 'activated' && token != null && token!.isNotEmpty;
}

/// HTTP client talking exclusively to `activation.suezat.com` (`/central/v1/licensing/sclinic/*`).
class LicenseApiClient {
  LicenseApiClient({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  Future<void> submitLead({
    required String serverBaseUrl,
    required String organizationName,
    required String email,
    required String phone,
    required int expectedDevices,
    String? hwMbUuid,
    String? hwFingerprint,
    String? appVersion,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/leads',
        data: {
          'product': 'sclinic',
          'organization_name': organizationName.trim(),
          'email': email.trim(),
          'phone': phone.trim(),
          'expected_devices': expectedDevices,
          if (hwMbUuid != null && hwMbUuid.isNotEmpty) 'hw_mb_uuid': hwMbUuid,
          if (hwFingerprint != null && hwFingerprint.isNotEmpty)
            'hw_fingerprint': hwFingerprint,
          if (appVersion != null && appVersion.isNotEmpty)
            'app_version': appVersion,
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<IdpOAuthConfig> fetchIdpConfig({
    required String serverBaseUrl,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.get<dynamic>(
        '$base/central/v1/licensing/sclinic/idp-config',
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 12),
        ),
      );
      final data = _extractDataMap(res.data);
      final authorizeUrl = data['authorize_url']?.toString().trim() ?? '';
      final clientId = data['client_id']?.toString().trim() ?? '';
      final scope = data['scope']?.toString().trim() ?? 'user:read';
      if (authorizeUrl.isEmpty || clientId.isEmpty) {
        throw const LicenseApiException('إعدادات SuezatIdP غير مكتملة على الخادم.');
      }
      return IdpOAuthConfig(
        authorizeUrl: authorizeUrl,
        clientId: clientId,
        scope: scope.isEmpty ? 'user:read' : scope,
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<IdpAccountSession> exchangeIdpAuthorizationCode({
    required String serverBaseUrl,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/idp-exchange',
        data: {
          'code': code.trim(),
          'code_verifier': codeVerifier.trim(),
          'redirect_uri': redirectUri.trim(),
          'product': 'sclinic',
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      return _parseIdpOverview(res.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<AccountActivationResponse> requestAccountActivation({
    required String serverBaseUrl,
    required String idpToken,
    required String organizationName,
    required int expectedDevices,
    required Map<String, String> hwComponents,
    required String hwFingerprint,
    required String appVersion,
    String? email,
    String? phone,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/request-activation',
        data: {
          'idp_token': idpToken,
          'organization_name': organizationName.trim(),
          'expected_devices': expectedDevices,
          if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
          'hw_components': hwComponents,
          'hw_fingerprint': hwFingerprint,
          'app_version': appVersion,
          'channel': 'online',
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      return _parseAccountActivationResponse(res.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<AccountActivationResponse> checkActivationStatus({
    required String serverBaseUrl,
    required String idpToken,
    required Map<String, String> hwComponents,
    required String hwFingerprint,
    required String appVersion,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/check-status',
        data: {
          'idp_token': idpToken,
          'hw_components': hwComponents,
          'hw_fingerprint': hwFingerprint,
          'app_version': appVersion,
          'channel': 'online',
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      return _parseAccountActivationResponse(res.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<({String token, DateTime serverTimeUtc})> activateOnline({
    required String serverBaseUrl,
    required String licenseKey,
    required Map<String, String> hwComponents,
    required String hwFingerprint,
    required String appVersion,
    String? recoveryEnvelopeJson,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/activate',
        data: {
          'license_key': licenseKey.trim(),
          'hw_components': hwComponents,
          'hw_fingerprint': hwFingerprint,
          'app_version': appVersion,
          'recovery_envelope_json': ?recoveryEnvelopeJson,
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      return _extractTokenResponse(res.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<({String token, DateTime serverTimeUtc})> startOnlineTrial({
    required String serverBaseUrl,
    required Map<String, String> hwComponents,
    required String hwFingerprint,
    required String appVersion,
    String? centerName,
    String? phone,
  }) async {
    final base = _normalizeUrl(serverBaseUrl);
    try {
      final res = await _dio.post<dynamic>(
        '$base/central/v1/licensing/sclinic/start-trial',
        data: {
          'hw_components': hwComponents,
          'hw_fingerprint': hwFingerprint,
          'app_version': appVersion,
          if (centerName != null && centerName.trim().isNotEmpty)
            'center_name': centerName.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
        options: Options(
          headers: {'Accept': 'application/json'},
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      return _extractTokenResponse(res.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Map<String, dynamic> _extractDataMap(dynamic raw) {
    final map = Map<String, dynamic>.from(raw as Map);
    return map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : map;
  }

  IdpAccountSession _parseIdpOverview(dynamic raw) {
    final data = _extractDataMap(raw);
    final user = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final licenses = data['licenses'] is List ? (data['licenses'] as List) : const [];
    final pending = data['pending_requests'] is List
        ? (data['pending_requests'] as List)
        : const [];

    String? firstLicName;
    String? firstLicEd;
    if (licenses.isNotEmpty && licenses.first is Map) {
      final first = Map<String, dynamic>.from(licenses.first as Map);
      firstLicName = first['customer_name']?.toString();
      firstLicEd = first['edition']?.toString();
    }

    String? pendingRef;
    if (pending.isNotEmpty && pending.first is Map) {
      pendingRef = (pending.first as Map)['request_ref']?.toString();
    }

    final token = data['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw const LicenseApiException('تعذر تسجيل الدخول لحساب سويزات.');
    }

    return IdpAccountSession(
      accessToken: token,
      userId: user['id']?.toString() ?? '',
      name: user['name']?.toString() ?? '',
      email: user['email']?.toString(),
      phone: user['phone']?.toString(),
      activeLicenseCount: licenses.length,
      pendingRequestRef: pendingRef,
      firstLicenseCustomerName: firstLicName,
      firstLicenseEdition: firstLicEd,
    );
  }

  AccountActivationResponse _parseAccountActivationResponse(dynamic raw) {
    final data = _extractDataMap(raw);
    final serverTimeRaw = data['server_time']?.toString();
    return AccountActivationResponse(
      status: data['status']?.toString() ?? 'pending_approval',
      token: data['token']?.toString(),
      serverTimeUtc: serverTimeRaw != null && serverTimeRaw.isNotEmpty
          ? DateTime.tryParse(serverTimeRaw)?.toUtc()
          : null,
      requestRef: data['request_ref']?.toString(),
      message: data['message']?.toString(),
    );
  }

  ({String token, DateTime serverTimeUtc}) _extractTokenResponse(dynamic raw) {
    final data = _extractDataMap(raw);
    final token = data['token']?.toString() ?? '';
    if (token.isEmpty) {
      throw const LicenseApiException('استجابة السيرفر لا تحتوي على شهادة ترخيص.');
    }
    final serverTimeRaw = data['server_time']?.toString();
    final serverTimeUtc = serverTimeRaw != null && serverTimeRaw.isNotEmpty
        ? DateTime.parse(serverTimeRaw).toUtc()
        : DateTime.now().toUtc();
    return (token: token, serverTimeUtc: serverTimeUtc);
  }

  LicenseApiException _mapDioError(DioException e) {
    if (e.response?.statusCode == 404) {
      return const LicenseApiException(
        'التفعيل الإلكتروني لـ SClinic سيكون متاحاً قريباً — يمكنك استخدام الفترة التجريبية أو ملف الترخيص اليدوي (.lic).',
        code: 'ONLINE_ACTIVATION_UNAVAILABLE',
      );
    }
    final data = e.response?.data;
    if (data is Map) {
      final msg = data['message']?.toString();
      final code = data['code']?.toString();
      if (msg != null && msg.isNotEmpty) {
        return LicenseApiException(msg, code: code);
      }
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return const LicenseApiException(
        'تعذر الاتصال بسيرفر التراخيص — يمكنك التفعيل بدون إنترنت عبر QR الموبايل.',
        code: 'NETWORK_UNREACHABLE',
      );
    }
    return LicenseApiException('خطأ في الاتصال بسيرفر التراخيص: ${e.message}');
  }

  String _normalizeUrl(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}

