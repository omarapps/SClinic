import 'hardware_fingerprint_service.dart';

enum LicenseEdition {
  trial('trial', 'تجريبي'),
  singleLocal('single_local', 'محلي — جهاز واحد'),
  multiLocal('multi_local', 'محلي — شبكة متعددة (LAN)'),
  cloud('cloud', 'سحابي (SBS Cloud)'),
  limited('limited', 'محدود بسقف بيانات'),
  readOnly('read_only', 'عرض فقط (أرشيف)'),
  standard('standard', 'أساسي'),
  pro('pro', 'احترافي'),
  enterprise('enterprise', 'مؤسسي');

  const LicenseEdition(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static LicenseEdition fromCode(String? raw) {
    return LicenseEdition.values.firstWhere(
      (e) => e.code == raw?.toLowerCase(),
      orElse: () => LicenseEdition.singleLocal,
    );
  }
}

enum LicenseStatus {
  valid,
  expiringSoon,
  readOnlyMode,
  trialExpired,
  subscriptionExpired,
  offlineLeaseExpired,
  hardwareMismatch,
  clockTampered,
  unlicensed,
  revoked,
  invalidSignature,
  quotaExceeded,
}

extension LicenseStatusX on LicenseStatus {
  bool get isOperational =>
      this == LicenseStatus.valid || this == LicenseStatus.expiringSoon;

  bool get isReadOnlyExpired =>
      this == LicenseStatus.readOnlyMode ||
      this == LicenseStatus.trialExpired ||
      this == LicenseStatus.subscriptionExpired ||
      this == LicenseStatus.offlineLeaseExpired ||
      this == LicenseStatus.quotaExceeded;

  bool get requiresActivationScreen =>
      this == LicenseStatus.unlicensed ||
      this == LicenseStatus.hardwareMismatch ||
      this == LicenseStatus.clockTampered ||
      this == LicenseStatus.revoked ||
      this == LicenseStatus.invalidSignature;
}

enum LicenseAction {
  patient,
  appointment,
  transaction,
  shift,
  lanPair,
}

class LicensePayload {
  const LicensePayload({
    required this.licenseId,
    required this.product,
    required this.edition,
    required this.customerName,
    required this.licenseKeyPrefix,
    required this.hwComponents,
    required this.minHwMatch,
    required this.minPhysicalMatch,
    required this.issuedAtUtc,
    this.expiresAtUtc,
    this.offlineGraceDays,
    required this.leaseRefreshedAtUtc,
    this.tenantId,
    this.tenantDomain,
    this.tenantName,
    this.allowCloudSync = false,
    this.trialCloudOnly = false,
    this.readOnly = false,
    this.maxPatients,
    this.maxAppointments,
    this.maxTransactions,
    this.maxLanNodes = 0,
    this.keyVersion = 1,
    this.revoked = false,
  });

  final String licenseId;
  final String product;
  final LicenseEdition edition;
  final String customerName;
  final String licenseKeyPrefix;
  final Map<String, String> hwComponents;
  final int minHwMatch;
  final int minPhysicalMatch;
  final DateTime issuedAtUtc;
  final DateTime? expiresAtUtc;
  final int? offlineGraceDays;
  final DateTime leaseRefreshedAtUtc;
  final String? tenantId;
  final String? tenantDomain;
  final String? tenantName;
  final bool allowCloudSync;
  final bool trialCloudOnly;
  final bool readOnly;
  final int? maxPatients;
  final int? maxAppointments;
  final int? maxTransactions;
  final int maxLanNodes;
  final int keyVersion;
  final bool revoked;

  factory LicensePayload.fromJson(Map<String, dynamic> json) {
    final hwRaw = json['hw_components'] as Map? ?? const {};
    final limits = json['limits'] as Map? ?? const {};
    final edition = LicenseEdition.fromCode(json['edition']?.toString());

    DateTime? parseOptDate(dynamic v) {
      if (v == null || v.toString().isEmpty) return null;
      return DateTime.parse(v.toString()).toUtc();
    }

    int? parseOptInt(dynamic v) => v == null ? null : (v as num).toInt();

    String? parseOptStr(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    final parsedTenantId = parseOptStr(json['tenant_id']);
    final trialOnly = json.containsKey('trial_cloud_only')
        ? json['trial_cloud_only'] == true
        : edition == LicenseEdition.trial;
    final allowCloud = json.containsKey('allow_cloud_sync')
        ? json['allow_cloud_sync'] == true
        : (parsedTenantId != null || edition == LicenseEdition.trial);

    return LicensePayload(
      licenseId: (json['license_id'] ?? '').toString(),
      product: (json['product'] ?? '').toString(),
      edition: edition,
      customerName: (json['customer_name'] ?? '').toString(),
      licenseKeyPrefix: (json['license_key_prefix'] ?? '').toString(),
      hwComponents: hwRaw.map(
        (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
      ),
      minHwMatch: (json['min_hw_match'] as num?)?.toInt() ?? 3,
      minPhysicalMatch: (json['min_physical_match'] as num?)?.toInt() ?? 2,
      issuedAtUtc: DateTime.parse(json['issued_at'].toString()).toUtc(),
      expiresAtUtc: parseOptDate(json['expires_at']),
      offlineGraceDays: parseOptInt(json['offline_grace_days']),
      leaseRefreshedAtUtc: DateTime.parse(
        (json['lease_refreshed_at'] ?? json['issued_at']).toString(),
      ).toUtc(),
      tenantId: parsedTenantId,
      tenantDomain: parseOptStr(json['tenant_domain']),
      tenantName: parseOptStr(json['tenant_name']),
      allowCloudSync: allowCloud,
      trialCloudOnly: trialOnly,
      readOnly: json['read_only'] == true || edition == LicenseEdition.readOnly,
      maxPatients: parseOptInt(limits['max_patients']),
      maxAppointments: parseOptInt(limits['max_appointments'] ?? limits['max_attendances']),
      maxTransactions: parseOptInt(limits['max_transactions']),
      maxLanNodes: (limits['max_lan_nodes'] as num?)?.toInt() ?? 0,
      keyVersion: (json['key_version'] as num?)?.toInt() ?? 1,
      revoked: json['revoked'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'license_id': licenseId,
        'product': product,
        'edition': edition.code,
        'customer_name': customerName,
        'license_key_prefix': licenseKeyPrefix,
        'hw_components': hwComponents,
        'min_hw_match': minHwMatch,
        'min_physical_match': minPhysicalMatch,
        'issued_at': issuedAtUtc.toUtc().toIso8601String(),
        if (expiresAtUtc != null)
          'expires_at': expiresAtUtc!.toUtc().toIso8601String(),
        if (offlineGraceDays != null) 'offline_grace_days': offlineGraceDays,
        'lease_refreshed_at': leaseRefreshedAtUtc.toUtc().toIso8601String(),
        if (tenantId != null) 'tenant_id': tenantId,
        if (tenantDomain != null) 'tenant_domain': tenantDomain,
        if (tenantName != null) 'tenant_name': tenantName,
        'allow_cloud_sync': allowCloudSync,
        'trial_cloud_only': trialCloudOnly,
        if (readOnly) 'read_only': true,
        'limits': {
          if (maxPatients != null) 'max_patients': maxPatients,
          if (maxAppointments != null) 'max_appointments': maxAppointments,
          if (maxTransactions != null) 'max_transactions': maxTransactions,
          'max_lan_nodes': maxLanNodes,
        },
        'key_version': keyVersion,
        if (revoked) 'revoked': true,
      };
}

class UsageQuotaSnapshot {
  const UsageQuotaSnapshot({
    this.patientsCount = 0,
    this.appointmentsCount = 0,
    this.transactionsCount = 0,
  });

  final int patientsCount;
  final int appointmentsCount;
  final int transactionsCount;
}

class LicenseEvaluation {
  const LicenseEvaluation({
    required this.status,
    this.payload,
    this.daysRemaining,
    this.hardwareMatch,
    this.messageAr,
    this.usage,
  });

  final LicenseStatus status;
  final LicensePayload? payload;
  final int? daysRemaining;
  final HardwareMatchResult? hardwareMatch;
  final String? messageAr;
  final UsageQuotaSnapshot? usage;

  bool get isOperational => status.isOperational;
  bool get isReadOnlyExpired => status.isReadOnlyExpired;
  bool get requiresActivationScreen => status.requiresActivationScreen;
}

