enum CloudBindingStatus {
  unlinked,
  pendingApproval,
  linked,
  revoked,
}

class EdgeException implements Exception {
  const EdgeException(
    this.message, {
    this.statusCode,
    this.code,
    this.isRevoked = false,
    this.isUnauthorized = false,
    this.isModuleDisabled = false,
    this.isLicenseInvalid = false,
    this.isFingerprintMismatch = false,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final bool isRevoked;
  final bool isUnauthorized;
  final bool isModuleDisabled;
  final bool isLicenseInvalid;
  final bool isFingerprintMismatch;

  @override
  String toString() => 'EdgeException($statusCode, $code): $message';
}

class EdgeNamedOption {
  const EdgeNamedOption({
    required this.id,
    required this.name,
    this.nameAr,
    this.code,
    this.branchId,
  });

  final int id;
  final String name;
  final String? nameAr;
  final String? code;
  final int? branchId;

  factory EdgeNamedOption.fromJson(Map<String, dynamic> json) {
    return EdgeNamedOption(
      id: (json['id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      nameAr: json['name_ar']?.toString(),
      code: json['code']?.toString(),
      branchId: (json['branch_id'] as num?)?.toInt(),
    );
  }
}

class EdgeWorkspaceProbeResult {
  const EdgeWorkspaceProbeResult({
    required this.appType,
    required this.tenantId,
    required this.tenantSlug,
    required this.tenantName,
    required this.branches,
    required this.warehouses,
    required this.cashboxes,
  });

  final String appType;
  final String tenantId;
  final String tenantSlug;
  final String tenantName;
  final List<EdgeNamedOption> branches;
  final List<EdgeNamedOption> warehouses;
  final List<EdgeNamedOption> cashboxes;

  factory EdgeWorkspaceProbeResult.fromJson(Map<String, dynamic> json) {
    final tenant = (json['tenant'] as Map<String, dynamic>?) ?? const {};
    return EdgeWorkspaceProbeResult(
      appType: (json['app_type'] ?? '').toString(),
      tenantId: (tenant['id'] ?? '').toString(),
      tenantSlug: (tenant['slug'] ?? '').toString(),
      tenantName: (tenant['name'] ?? '').toString(),
      branches: ((json['branches'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => EdgeNamedOption.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      warehouses: ((json['warehouses'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => EdgeNamedOption.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      cashboxes: ((json['cashboxes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => EdgeNamedOption.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class EdgeRegistrationResult {
  const EdgeRegistrationResult({
    required this.terminalUuid,
    required this.appType,
    required this.status,
    required this.checkIntervalSec,
    required this.message,
  });

  final String terminalUuid;
  final String appType;
  final String status;
  final int checkIntervalSec;
  final String message;

  factory EdgeRegistrationResult.fromJson(Map<String, dynamic> json) {
    return EdgeRegistrationResult(
      terminalUuid: (json['terminal_uuid'] ?? '').toString(),
      appType: (json['app_type'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      checkIntervalSec: (json['check_interval_sec'] as num?)?.toInt() ?? 5,
      message: (json['message'] ?? '').toString(),
    );
  }
}

class EdgeRegistrationStatus {
  const EdgeRegistrationStatus({
    required this.terminalUuid,
    required this.appType,
    required this.status,
    this.terminalName,
    this.tenantId,
    this.branchId,
    this.warehouseId,
    this.defaultCashboxId,
  });

  final String terminalUuid;
  final String appType;
  final String status;
  final String? terminalName;
  final String? tenantId;
  final int? branchId;
  final int? warehouseId;
  final int? defaultCashboxId;

  factory EdgeRegistrationStatus.fromJson(Map<String, dynamic> json) {
    return EdgeRegistrationStatus(
      terminalUuid: (json['terminal_uuid'] ?? '').toString(),
      appType: (json['app_type'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      terminalName: json['terminal_name']?.toString(),
      tenantId: json['tenant_id']?.toString(),
      branchId: (json['branch_id'] as num?)?.toInt(),
      warehouseId: (json['warehouse_id'] as num?)?.toInt(),
      defaultCashboxId: (json['default_cashbox_id'] as num?)?.toInt(),
    );
  }
}

class EdgeBindingState {
  const EdgeBindingState({
    required this.isLinked,
    this.isRevoked = false,
    this.baseUrl,
    this.token,
    this.terminalUuid,
    this.terminalName,
    this.appType,
    this.deviceFingerprint,
    this.tenantId,
    this.tenantName,
    this.branchId,
    this.branchName,
    this.branchLat,
    this.branchLng,
    this.branchCityCode,
    this.warehouseId,
    this.warehouseName,
    this.defaultCashboxId,
    this.defaultCashboxName,
  });

  const EdgeBindingState.unlinked({this.isRevoked = false})
      : isLinked = false,
        baseUrl = null,
        token = null,
        terminalUuid = null,
        terminalName = null,
        appType = null,
        deviceFingerprint = null,
        tenantId = null,
        tenantName = null,
        branchId = null,
        branchName = null,
        branchLat = null,
        branchLng = null,
        branchCityCode = null,
        warehouseId = null,
        warehouseName = null,
        defaultCashboxId = null,
        defaultCashboxName = null;

  final bool isLinked;
  final bool isRevoked;
  final String? baseUrl;
  final String? token;
  final String? terminalUuid;
  final String? terminalName;
  final String? appType;
  final String? deviceFingerprint;
  final String? tenantId;
  final String? tenantName;
  final int? branchId;
  final String? branchName;
  final double? branchLat;
  final double? branchLng;
  final String? branchCityCode;
  final int? warehouseId;
  final String? warehouseName;
  final int? defaultCashboxId;
  final String? defaultCashboxName;

  EdgeBindingState copyWith({
    bool? isLinked,
    bool? isRevoked,
    String? baseUrl,
    String? token,
    String? terminalUuid,
    String? terminalName,
    String? appType,
    String? deviceFingerprint,
    String? tenantId,
    String? tenantName,
    int? branchId,
    String? branchName,
    double? branchLat,
    double? branchLng,
    String? branchCityCode,
    int? warehouseId,
    String? warehouseName,
    int? defaultCashboxId,
    String? defaultCashboxName,
  }) {
    return EdgeBindingState(
      isLinked: isLinked ?? this.isLinked,
      isRevoked: isRevoked ?? this.isRevoked,
      baseUrl: baseUrl ?? this.baseUrl,
      token: token ?? this.token,
      terminalUuid: terminalUuid ?? this.terminalUuid,
      terminalName: terminalName ?? this.terminalName,
      appType: appType ?? this.appType,
      deviceFingerprint: deviceFingerprint ?? this.deviceFingerprint,
      tenantId: tenantId ?? this.tenantId,
      tenantName: tenantName ?? this.tenantName,
      branchId: branchId ?? this.branchId,
      branchName: branchName ?? this.branchName,
      branchLat: branchLat ?? this.branchLat,
      branchLng: branchLng ?? this.branchLng,
      branchCityCode: branchCityCode ?? this.branchCityCode,
      warehouseId: warehouseId ?? this.warehouseId,
      warehouseName: warehouseName ?? this.warehouseName,
      defaultCashboxId: defaultCashboxId ?? this.defaultCashboxId,
      defaultCashboxName: defaultCashboxName ?? this.defaultCashboxName,
    );
  }
}

class EdgeSyncEventPayload {
  const EdgeSyncEventPayload({
    required this.clientUuid,
    required this.eventType,
    required this.occurredAt,
    this.shiftClientUuid,
    this.parentClientUuid,
    this.category,
    this.referenceCode,
    this.paymentMethod,
    this.currencyCode = 'EGP',
    this.grossAmountMinor = 0,
    this.discountMinor = 0,
    this.taxMinor = 0,
    this.netAmountMinor = 0,
    this.cashPaidMinor = 0,
    this.cardPaidMinor = 0,
    this.walletPaidMinor = 0,
    this.primaryShareMinor = 0,
    this.counterpartyShareMinor = 0,
    this.partyId,
    this.cashboxId,
    this.expenseAccountId,
    this.data = const {},
  });

  final String clientUuid;
  final String eventType;
  final DateTime occurredAt;
  final String? shiftClientUuid;
  final String? parentClientUuid;
  final String? category;
  final String? referenceCode;
  final String? paymentMethod;
  final String currencyCode;
  final int grossAmountMinor;
  final int discountMinor;
  final int taxMinor;
  final int netAmountMinor;
  final int cashPaidMinor;
  final int cardPaidMinor;
  final int walletPaidMinor;
  final int primaryShareMinor;
  final int counterpartyShareMinor;
  final int? partyId;
  final int? cashboxId;
  final int? expenseAccountId;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {
        'client_uuid': clientUuid,
        'event_type': eventType,
        'occurred_at': occurredAt.toUtc().toIso8601String(),
        if (shiftClientUuid != null) 'shift_client_uuid': shiftClientUuid,
        if (parentClientUuid != null) 'parent_client_uuid': parentClientUuid,
        if (category != null) 'category': category,
        if (referenceCode != null) 'reference_code': referenceCode,
        if (paymentMethod != null) 'payment_method': paymentMethod,
        'currency_code': currencyCode,
        'gross_amount_minor': grossAmountMinor,
        'discount_minor': discountMinor,
        'tax_minor': taxMinor,
        'net_amount_minor': netAmountMinor,
        'cash_paid_minor': cashPaidMinor,
        'card_paid_minor': cardPaidMinor,
        'wallet_paid_minor': walletPaidMinor,
        'primary_share_minor': primaryShareMinor,
        'counterparty_share_minor': counterpartyShareMinor,
        if (partyId != null) 'party_id': partyId,
        if (cashboxId != null) 'cashbox_id': cashboxId,
        if (expenseAccountId != null) 'expense_account_id': expenseAccountId,
        if (data.isNotEmpty) 'data': data,
      };
}

class EdgeShiftClosingPayload {
  const EdgeShiftClosingPayload({
    required this.clientUuid,
    required this.cashierName,
    required this.openedAt,
    required this.closedAt,
    this.remoteCashboxId,
    this.deviceShiftId,
    this.openingCashMinor = 0,
    this.expectedCashMinor = 0,
    this.countedCashMinor = 0,
    this.discrepancyMinor,
    this.totalCashInMinor = 0,
    this.totalCardInMinor = 0,
    this.totalWalletInMinor = 0,
    this.totalOtherInMinor = 0,
    this.totalExpensesOutMinor = 0,
    this.totalPayoutsOutMinor = 0,
    this.currencyCode = 'EGP',
    this.metadata,
  });

  final String clientUuid;
  final String cashierName;
  final DateTime openedAt;
  final DateTime closedAt;
  final int? remoteCashboxId;
  final int? deviceShiftId;
  final int openingCashMinor;
  final int expectedCashMinor;
  final int countedCashMinor;
  final int? discrepancyMinor;
  final int totalCashInMinor;
  final int totalCardInMinor;
  final int totalWalletInMinor;
  final int totalOtherInMinor;
  final int totalExpensesOutMinor;
  final int totalPayoutsOutMinor;
  final String currencyCode;
  final Map<String, dynamic>? metadata;

  Map<String, dynamic> toJson() => {
        'client_uuid': clientUuid,
        'cashier_name': cashierName,
        'opened_at': openedAt.toUtc().toIso8601String(),
        'closed_at': closedAt.toUtc().toIso8601String(),
        if (remoteCashboxId != null) 'remote_cashbox_id': remoteCashboxId,
        if (deviceShiftId != null) 'device_shift_id': deviceShiftId,
        'opening_cash_minor': openingCashMinor,
        'expected_cash_minor': expectedCashMinor,
        'counted_cash_minor': countedCashMinor,
        'discrepancy_minor': discrepancyMinor ?? (countedCashMinor - expectedCashMinor),
        'total_cash_in_minor': totalCashInMinor,
        'total_card_in_minor': totalCardInMinor,
        'total_wallet_in_minor': totalWalletInMinor,
        'total_other_in_minor': totalOtherInMinor,
        'total_expenses_out_minor': totalExpensesOutMinor,
        'total_payouts_out_minor': totalPayoutsOutMinor,
        'currency_code': currencyCode,
        if (metadata != null) 'metadata': metadata,
      };
}

class EdgeOutboxItem {
  const EdgeOutboxItem({
    required this.id,
    required this.clientUuid,
    required this.kind,
    required this.payload,
    this.attempts = 0,
  });

  final String id;
  final String clientUuid;
  /// `'event'`, `'shift'`, or `'void'`.
  final String kind;
  final Map<String, dynamic> payload;
  final int attempts;
}

class EdgeTerminalSyncPolicy {
  const EdgeTerminalSyncPolicy({
    this.terminalShortCode,
    this.syncMode = 'bidirectional_academic',
    this.isPrimaryHub = false,
    this.allowFinancialWrites = false,
    this.catalogScope = 'branch_only',
    this.conflictPolicy = 'latest_wins_with_audit',
  });

  final String? terminalShortCode;
  final String syncMode;
  final bool isPrimaryHub;
  final bool allowFinancialWrites;
  final String catalogScope;
  final String conflictPolicy;

  bool get isReadOnly => syncMode == 'pull_only';
  bool get canPull => syncMode != 'push_only';
  bool get canPush => syncMode != 'pull_only';
  bool get canPushFinancials => !isReadOnly && allowFinancialWrites;

  factory EdgeTerminalSyncPolicy.fromJson(Map<String, dynamic> json) {
    final mode = (json['sync_mode'] ?? 'bidirectional_academic').toString();
    final allowFinRaw = json['allow_financial_writes'];
    final allowFin = allowFinRaw is bool
        ? allowFinRaw
        : (mode == 'bidirectional_full' || mode == 'push_only');

    return EdgeTerminalSyncPolicy(
      terminalShortCode: json['terminal_short_code']?.toString(),
      syncMode: mode,
      isPrimaryHub: json['is_primary_hub'] == true,
      allowFinancialWrites: allowFin,
      catalogScope: (json['catalog_scope'] ?? 'branch_only').toString(),
      conflictPolicy:
          (json['conflict_policy'] ?? 'latest_wins_with_audit').toString(),
    );
  }
}

class EdgePullApplyResult {
  const EdgePullApplyResult({
    this.applied = 0,
    this.deferred = 0,
    this.skipped = 0,
    this.conflicts = 0,
  });

  final int applied;
  final int deferred;
  final int skipped;
  final int conflicts;
}

class EdgeSyncReport {
  const EdgeSyncReport({
    required this.pushedEvents,
    required this.pushedShifts,
    required this.duplicates,
    required this.rejected,
    required this.failed,
    required this.bootstrapPulled,
    this.pulledChanges = 0,
    this.deferredChanges = 0,
    this.revoked = false,
    this.moduleDisabled = false,
    this.licenseInvalid = false,
    this.errorCode,
    this.errorMessage,
  });

  final int pushedEvents;
  final int pushedShifts;
  final int duplicates;
  final int rejected;
  final int failed;
  final bool bootstrapPulled;
  final int pulledChanges;
  final int deferredChanges;
  final bool revoked;
  final bool moduleDisabled;
  final bool licenseInvalid;
  final String? errorCode;
  final String? errorMessage;
}

