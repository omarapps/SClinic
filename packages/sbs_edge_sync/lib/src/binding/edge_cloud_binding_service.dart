import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config/edge_app_config.dart';
import '../models/edge_models.dart';
import '../network/edge_api_client.dart';
import '../security/edge_device_identity.dart';
import '../security/edge_token_storage.dart';

class EdgeCloudBindingService extends ChangeNotifier {
  EdgeCloudBindingService({
    required this.config,
    required this.apiClient,
    EdgeSecureStorage? secureStorage,
    EdgeDeviceIdentity? deviceIdentity,
    Future<String?> Function()? licenseTokenProvider,
    Future<void> Function(EdgeBindingState state)? onBindingChanged,
  })  : _storage = secureStorage ?? FlutterEdgeSecureStorage(),
        _deviceIdentity = deviceIdentity ?? EdgeDeviceIdentity(),
        _licenseTokenProvider = licenseTokenProvider,
        _onBindingChanged = onBindingChanged;

  final EdgeAppConfig config;
  final EdgeApiClient apiClient;
  final EdgeSecureStorage _storage;
  final EdgeDeviceIdentity _deviceIdentity;
  final Future<String?> Function()? _licenseTokenProvider;
  final Future<void> Function(EdgeBindingState state)? _onBindingChanged;

  final StreamController<bool> _linkedController = StreamController<bool>.broadcast();
  EdgeBindingState _state = const EdgeBindingState.unlinked();

  EdgeBindingState get state => _state;
  bool get isLinked => _state.isLinked;
  bool get isRevoked => _state.isRevoked;
  Stream<bool> get onLinkedChanged => _linkedController.stream;

  String get _bindingKey => '${config.storagePrefix}${config.appType}_binding_v1';
  String get _tokenKey => '${config.storagePrefix}${config.appType}_token_v1';
  String get _pendingKey => '${config.storagePrefix}${config.appType}_pending_v1';

  Future<void> init() async {
    final token = await _storage.read(_tokenKey);
    final raw = await _storage.read(_bindingKey);

    if (token == null || token.isEmpty || raw == null || raw.isEmpty) {
      _state = const EdgeBindingState.unlinked();
      await _syncFingerprintToClient(null);
      notifyListeners();
      await _notifyBindingHook();
      return;
    }

    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final savedBaseUrl = json['base_url']?.toString() ?? config.defaultBaseUrl;
      final savedFingerprint = json['device_fingerprint']?.toString();
      apiClient.updateBaseUrl(savedBaseUrl);

      _state = EdgeBindingState(
        isLinked: json['is_revoked'] != true,
        isRevoked: json['is_revoked'] == true,
        baseUrl: savedBaseUrl,
        token: token,
        terminalUuid: json['terminal_uuid']?.toString(),
        terminalName: json['terminal_name']?.toString(),
        appType: json['app_type']?.toString() ?? config.appType,
        deviceFingerprint: savedFingerprint,
        tenantId: json['tenant_id']?.toString(),
        tenantName: json['tenant_name']?.toString(),
        branchId: (json['branch_id'] as num?)?.toInt(),
        branchName: json['branch_name']?.toString(),
        branchLat: (json['branch_lat'] as num?)?.toDouble(),
        branchLng: (json['branch_lng'] as num?)?.toDouble(),
        branchCityCode: json['branch_city_code']?.toString(),
        warehouseId: (json['warehouse_id'] as num?)?.toInt(),
        warehouseName: json['warehouse_name']?.toString(),
        defaultCashboxId: (json['default_cashbox_id'] as num?)?.toInt(),
        defaultCashboxName: json['default_cashbox_name']?.toString(),
      );
      await _syncFingerprintToClient(savedFingerprint);
      notifyListeners();
      await _notifyBindingHook();
    } catch (_) {
      _state = const EdgeBindingState.unlinked();
      await _syncFingerprintToClient(null);
      notifyListeners();
      await _notifyBindingHook();
    }
  }

  Future<String?> _resolveLicenseToken() async {
    if (_licenseTokenProvider == null) return null;
    try {
      final token = await _licenseTokenProvider();
      return (token != null && token.isNotEmpty) ? token : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncFingerprintToClient(String? fallback) async {
    if (fallback != null && fallback.isNotEmpty) {
      apiClient.setDeviceFingerprint(fallback);
      return;
    }
    try {
      final hw = await _deviceIdentity.collect();
      if (hw.fingerprint.isNotEmpty) {
        apiClient.setDeviceFingerprint(hw.fingerprint);
      }
    } catch (_) {
      // Safe fallback in unit tests without platform channels
    }
  }

  Future<void> _notifyBindingHook() async {
    if (_onBindingChanged != null) {
      await _onBindingChanged(_state);
    }
  }

  Future<EdgeWorkspaceProbeResult> probeWorkspace({
    required String baseUrl,
    required String workspaceUrl,
    required String email,
    required String password,
  }) {
    apiClient.updateBaseUrl(baseUrl);
    return apiClient.probeWorkspace(
      appType: config.appType,
      workspaceUrl: workspaceUrl,
      email: email,
      password: password,
    );
  }

  Future<EdgeRegistrationResult> registerDevice({
    required String baseUrl,
    required String workspaceUrl,
    required String email,
    required String password,
    required String terminalName,
    String? appVersion,
    int? branchId,
    int? warehouseId,
    int? defaultCashboxId,
  }) async {
    apiClient.updateBaseUrl(baseUrl);
    final hw = await _deviceIdentity.collect();
    apiClient.setDeviceFingerprint(hw.fingerprint);
    final licenseToken = await _resolveLicenseToken();

    final result = await apiClient.registerDevice(
      appType: config.appType,
      workspaceUrl: workspaceUrl,
      email: email,
      password: password,
      terminalName: terminalName,
      deviceFingerprint: hw.fingerprint,
      deviceSerial: hw.serial,
      hostname: hw.hostname,
      appVersion: appVersion ?? config.appVersion,
      branchId: branchId,
      warehouseId: warehouseId,
      defaultCashboxId: defaultCashboxId,
      licenseToken: licenseToken,
    );

    await _storage.write(
      _pendingKey,
      jsonEncode({
        'base_url': baseUrl,
        'terminal_uuid': result.terminalUuid,
        'terminal_name': terminalName,
        'fingerprint': hw.fingerprint,
      }),
    );

    return result;
  }

  Future<EdgeRegistrationStatus> pollPendingStatus({
    required String terminalUuid,
    String? baseUrl,
  }) async {
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      apiClient.updateBaseUrl(baseUrl);
    }
    final hw = await _deviceIdentity.collect();
    return apiClient.checkStatus(
      terminalUuid: terminalUuid,
      deviceFingerprint: hw.fingerprint,
    );
  }

  Future<EdgeBindingState> completeWizardPickup({
    required String baseUrl,
    required String terminalUuid,
    String? terminalName,
    String? branchName,
    String? warehouseName,
    String? defaultCashboxName,
  }) async {
    apiClient.updateBaseUrl(baseUrl);
    final hw = await _deviceIdentity.collect();
    apiClient.setDeviceFingerprint(hw.fingerprint);

    final data = await apiClient.pickUpCredential(
      terminalUuid: terminalUuid,
      deviceFingerprint: hw.fingerprint,
    );

    final token = (data['device_token'] ?? '').toString();
    if (token.isEmpty) {
      throw const EdgeException('Credential pickup returned an empty token.');
    }

    final nextState = EdgeBindingState(
      isLinked: true,
      isRevoked: false,
      baseUrl: baseUrl,
      token: token,
      terminalUuid: data['terminal_uuid']?.toString() ?? terminalUuid,
      terminalName: data['terminal_name']?.toString() ?? terminalName,
      appType: data['app_type']?.toString() ?? config.appType,
      deviceFingerprint: hw.fingerprint,
      tenantId: data['tenant_id']?.toString(),
      tenantName: data['tenant_name']?.toString(),
      branchId: (data['branch_id'] as num?)?.toInt(),
      branchName: data['branch_name']?.toString() ?? branchName,
      branchLat: (data['branch_lat'] as num?)?.toDouble(),
      branchLng: (data['branch_lng'] as num?)?.toDouble(),
      branchCityCode: data['branch_city_code']?.toString(),
      warehouseId: (data['warehouse_id'] as num?)?.toInt(),
      warehouseName: data['warehouse_name']?.toString() ?? warehouseName,
      defaultCashboxId: (data['default_cashbox_id'] as num?)?.toInt(),
      defaultCashboxName: data['default_cashbox_name']?.toString() ?? defaultCashboxName,
    );

    await saveState(nextState);
    await _storage.delete(_pendingKey);
    return nextState;
  }

  Future<EdgeBindingState> enrollWithPairingCode({
    required String baseUrl,
    required String pairingCode,
    String? appVersion,
  }) async {
    apiClient.updateBaseUrl(baseUrl);
    final hw = await _deviceIdentity.collect();
    apiClient.setDeviceFingerprint(hw.fingerprint);
    final licenseToken = await _resolveLicenseToken();

    final cleanedCode = pairingCode
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final formattedCode = cleanedCode.length == 8
        ? '${cleanedCode.substring(0, 4)}-${cleanedCode.substring(4)}'
        : pairingCode.trim().toUpperCase();

    final data = await apiClient.enrollWithPairingCode(
      pairingCode: formattedCode,
      appType: config.appType,
      deviceFingerprint: hw.fingerprint,
      deviceSerial: hw.serial,
      hostname: hw.hostname,
      appVersion: appVersion ?? config.appVersion,
      licenseToken: licenseToken,
    );

    final token = (data['token'] ?? '').toString();
    if (token.isEmpty) {
      throw const EdgeException('Pairing enrollment returned an empty token.');
    }

    final terminal = data['terminal'] is Map
        ? Map<String, dynamic>.from(data['terminal'] as Map)
        : const <String, dynamic>{};
    final tenant = data['tenant'] is Map
        ? Map<String, dynamic>.from(data['tenant'] as Map)
        : const <String, dynamic>{};
    final branch = data['branch'] is Map
        ? Map<String, dynamic>.from(data['branch'] as Map)
        : const <String, dynamic>{};
    final warehouse = data['warehouse'] is Map
        ? Map<String, dynamic>.from(data['warehouse'] as Map)
        : null;
    final cashbox = data['cashbox'] is Map
        ? Map<String, dynamic>.from(data['cashbox'] as Map)
        : null;

    final nextState = EdgeBindingState(
      isLinked: true,
      isRevoked: false,
      baseUrl: baseUrl,
      token: token,
      terminalUuid: terminal['uuid']?.toString(),
      terminalName: terminal['name']?.toString(),
      appType: terminal['app_type']?.toString() ?? config.appType,
      deviceFingerprint: hw.fingerprint,
      tenantId: tenant['id']?.toString(),
      tenantName: tenant['name']?.toString(),
      branchId: (branch['id'] as num?)?.toInt(),
      branchName: branch['name']?.toString(),
      branchLat: (branch['latitude'] as num?)?.toDouble(),
      branchLng: (branch['longitude'] as num?)?.toDouble(),
      branchCityCode: branch['city_code']?.toString(),
      warehouseId: (warehouse?['id'] as num?)?.toInt(),
      warehouseName: warehouse?['name']?.toString(),
      defaultCashboxId: (cashbox?['id'] as num?)?.toInt(),
      defaultCashboxName: cashbox?['name']?.toString(),
    );

    await saveState(nextState);
    return nextState;
  }

  Future<void> saveState(EdgeBindingState nextState) async {
    final token = nextState.token;
    if (token != null && token.isNotEmpty) {
      await _storage.write(_tokenKey, token);
    }
    if (nextState.deviceFingerprint != null &&
        nextState.deviceFingerprint!.isNotEmpty) {
      apiClient.setDeviceFingerprint(nextState.deviceFingerprint);
    }

    await _storage.write(
      _bindingKey,
      jsonEncode({
        'base_url': nextState.baseUrl ?? config.defaultBaseUrl,
        'is_revoked': nextState.isRevoked,
        'terminal_uuid': nextState.terminalUuid,
        'terminal_name': nextState.terminalName,
        'app_type': nextState.appType ?? config.appType,
        'device_fingerprint': nextState.deviceFingerprint,
        'tenant_id': nextState.tenantId,
        'tenant_name': nextState.tenantName,
        'branch_id': nextState.branchId,
        'branch_name': nextState.branchName,
        'branch_lat': nextState.branchLat,
        'branch_lng': nextState.branchLng,
        'branch_city_code': nextState.branchCityCode,
        'warehouse_id': nextState.warehouseId,
        'warehouse_name': nextState.warehouseName,
        'default_cashbox_id': nextState.defaultCashboxId,
        'default_cashbox_name': nextState.defaultCashboxName,
      }),
    );

    _state = nextState;
    notifyListeners();
    _linkedController.add(_state.isLinked && !_state.isRevoked);
    await _notifyBindingHook();
  }

  Future<void> updateBranchLocation({
    double? lat,
    double? lng,
    String? cityCode,
  }) async {
    await saveState(
      _state.copyWith(
        branchLat: lat,
        branchLng: lng,
        branchCityCode: cityCode,
      ),
    );
  }

  Future<void> updateResolvedMetadata({
    String? terminalName,
    int? branchId,
    String? branchName,
    int? warehouseId,
    String? warehouseName,
    int? defaultCashboxId,
    String? defaultCashboxName,
  }) async {
    if (!_state.isLinked) return;
    final next = _state.copyWith(
      terminalName: terminalName,
      branchId: branchId,
      branchName: branchName,
      warehouseId: warehouseId,
      warehouseName: warehouseName,
      defaultCashboxId: defaultCashboxId,
      defaultCashboxName: defaultCashboxName,
    );
    if (next.terminalName == _state.terminalName &&
        next.branchId == _state.branchId &&
        next.branchName == _state.branchName &&
        next.warehouseId == _state.warehouseId &&
        next.warehouseName == _state.warehouseName &&
        next.defaultCashboxId == _state.defaultCashboxId &&
        next.defaultCashboxName == _state.defaultCashboxName) {
      return;
    }
    await saveState(next);
  }

  Future<void> markRevoked() async {
    _state = _state.copyWith(isRevoked: true, isLinked: false);
    await _storage.delete(_tokenKey);
    await _storage.write(
      _bindingKey,
      jsonEncode({
        'base_url': _state.baseUrl ?? config.defaultBaseUrl,
        'is_revoked': true,
        'terminal_uuid': _state.terminalUuid,
        'terminal_name': _state.terminalName,
        'app_type': _state.appType ?? config.appType,
      }),
    );
    notifyListeners();
    _linkedController.add(false);
    await _notifyBindingHook();
  }

  Future<void> clearBinding() async {
    await _storage.delete(_tokenKey);
    await _storage.delete(_bindingKey);
    await _storage.delete(_pendingKey);
    _state = const EdgeBindingState.unlinked();
    notifyListeners();
    _linkedController.add(false);
    await _notifyBindingHook();
  }

  @override
  void dispose() {
    _linkedController.close();
    super.dispose();
  }
}

