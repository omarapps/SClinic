import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../binding/edge_cloud_binding_service.dart';
import '../config/edge_app_config.dart';
import '../models/edge_models.dart';
import '../network/edge_api_client.dart';
import '../outbox/edge_outbox_store.dart';
import '../security/edge_device_identity.dart';

class EdgeSyncStatusSnapshot {
  const EdgeSyncStatusSnapshot({
    this.isSyncing = false,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.consecutiveFailures = 0,
    this.lastSyncAt,
    this.lastError,
    this.lastErrorCode,
  });

  final bool isSyncing;
  final int pendingCount;
  final int failedCount;
  final int consecutiveFailures;
  final DateTime? lastSyncAt;
  final String? lastError;
  final String? lastErrorCode;

  EdgeSyncStatusSnapshot copyWith({
    bool? isSyncing,
    int? pendingCount,
    int? failedCount,
    int? consecutiveFailures,
    DateTime? lastSyncAt,
    String? lastError,
    String? lastErrorCode,
  }) {
    return EdgeSyncStatusSnapshot(
      isSyncing: isSyncing ?? this.isSyncing,
      pendingCount: pendingCount ?? this.pendingCount,
      failedCount: failedCount ?? this.failedCount,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastError: lastError,
      lastErrorCode: lastErrorCode,
    );
  }
}

class EdgeSyncEngine extends ChangeNotifier {
  EdgeSyncEngine({
    required this.config,
    required this.bindingService,
    required this.apiClient,
    required this.outboxStore,
    required this.adapter,
    this.pullAdapter,
    Stream<bool>? connectivityStream,
    EdgeDeviceIdentity? deviceIdentity,
    Future<void> Function()? beforeSyncHook,
  })  : _connectivityStream = connectivityStream,
        _deviceIdentity = deviceIdentity,
        _beforeSyncHook = beforeSyncHook,
        _syncInterval = config.syncInterval;

  final EdgeAppConfig config;
  final EdgeCloudBindingService bindingService;
  final EdgeApiClient apiClient;
  final EdgeOutboxStore outboxStore;
  final EdgeSyncAdapter adapter;
  final EdgePullSyncAdapter? pullAdapter;
  final Stream<bool>? _connectivityStream;
  final EdgeDeviceIdentity? _deviceIdentity;
  final Future<void> Function()? _beforeSyncHook;

  Timer? _timer;
  Timer? _debounceTimer;
  StreamSubscription<bool>? _connSub;
  bool _running = false;
  bool _autoSyncEnabled = true;
  bool _syncOnMutation = true;
  Duration _syncInterval;
  DateTime? _nextAllowedAt;
  DateTime? _lastHeartbeatAt;
  EdgeDeviceHardwareInfo? _cachedHwInfo;
  EdgeSyncStatusSnapshot _status = const EdgeSyncStatusSnapshot();

  EdgeSyncStatusSnapshot get status => _status;
  bool get autoSyncEnabled => _autoSyncEnabled;
  bool get syncOnMutation => _syncOnMutation;
  Duration get syncInterval => _syncInterval;

  void configureSchedule({
    required bool autoSyncEnabled,
    required Duration syncInterval,
    bool syncOnMutation = true,
  }) {
    _autoSyncEnabled = autoSyncEnabled;
    _syncOnMutation = syncOnMutation;
    _syncInterval = syncInterval.inSeconds < 15
        ? const Duration(seconds: 15)
        : syncInterval;

    _timer?.cancel();
    _timer = null;

    if (!_autoSyncEnabled || !_syncOnMutation) {
      _debounceTimer?.cancel();
      _debounceTimer = null;
    }

    if (_autoSyncEnabled && bindingService.isLinked) {
      _timer = Timer.periodic(_syncInterval, (_) => syncNow());
    }
    notifyListeners();
  }

  void start() {
    _timer?.cancel();
    _timer = null;
    if (_autoSyncEnabled) {
      _timer = Timer.periodic(_syncInterval, (_) => syncNow());
    }
    _connSub?.cancel();
    _connSub = _connectivityStream?.listen((online) {
      if (online && _autoSyncEnabled) {
        syncNow();
      }
    });
  }

  void triggerSoon({Duration delay = const Duration(seconds: 3)}) {
    if (!bindingService.isLinked || !_autoSyncEnabled || !_syncOnMutation) {
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, () {
      if (bindingService.isLinked && _autoSyncEnabled) {
        unawaited(syncNow());
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _connSub?.cancel();
    _connSub = null;
  }

  Future<EdgeSyncReport> syncNow({
    bool forceBootstrap = false,
    bool forceHeartbeat = false,
  }) async {
    if (_running) {
      return const EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: false,
      );
    }

    final token = bindingService.state.token;
    if (!bindingService.isLinked || token == null || token.isEmpty) {
      return const EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: false,
      );
    }

    if (!forceBootstrap && !forceHeartbeat && _nextAllowedAt != null && DateTime.now().isBefore(_nextAllowedAt!)) {
      return const EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: false,
      );
    }

    _running = true;
    _status = _status.copyWith(isSyncing: true, lastError: null, lastErrorCode: null);
    notifyListeners();

    int pushedEvents = 0;
    int pushedShifts = 0;
    int duplicates = 0;
    int rejected = 0;
    int failed = 0;
    int pulledChanges = 0;
    int deferredChanges = 0;
    bool bootstrapPulled = false;

    try {
      EdgeTerminalSyncPolicy? policy = await pullAdapter?.getCachedPolicy();
      final shouldHeartbeat = forceHeartbeat ||
          _lastHeartbeatAt == null ||
          DateTime.now().difference(_lastHeartbeatAt!) >= const Duration(minutes: 10) ||
          (pullAdapter != null && policy == null);

      if (shouldHeartbeat) {
        final refreshedPolicy = await _performHeartbeat(token);
        if (refreshedPolicy != null) {
          policy = refreshedPolicy;
        }
      }

      if (policy?.isReadOnly != true) {
        if (_beforeSyncHook != null) {
          try {
            await _beforeSyncHook();
          } catch (_) {
            // Collector errors must never block draining already-queued items.
          }
        }

        const maxBatchesPerSync = 25;
        for (var batch = 0; batch < maxBatchesPerSync; batch++) {
          final due = await outboxStore.fetchDueItems(limit: config.syncBatchSize);
          if (due.isEmpty) break;

          final batchFailuresBefore = failed;
          final eventItems = due.where((i) => i.kind == 'event').toList();
          final shiftItems = due.where((i) => i.kind == 'shift').toList();
          final voidItems = due.where((i) => i.kind == 'void').toList();

          if (eventItems.isNotEmpty || shiftItems.isNotEmpty) {
            final ack = await apiClient.syncUp(
              bearerToken: token,
              events: eventItems.map((i) => i.payload).toList(),
              shifts: shiftItems.map((i) => i.payload).toList(),
              terminalUuid: bindingService.state.terminalUuid,
              appType: config.appType,
              batchUuid: const Uuid().v4(),
              sentAt: DateTime.now().toUtc(),
            );

            final rawEventAcks = ack['events'];
            final eventAcks = rawEventAcks is Map
                ? Map<String, dynamic>.from(rawEventAcks)
                : const <String, dynamic>{};
            final rawShiftAcks = ack['shifts'];
            final shiftAcks = rawShiftAcks is Map
                ? Map<String, dynamic>.from(rawShiftAcks)
                : const <String, dynamic>{};

            for (final item in eventItems) {
              final itemAck = eventAcks[item.clientUuid];
              if (itemAck is Map) {
                final ackMap = Map<String, dynamic>.from(itemAck);
                final st = ackMap['status']?.toString();
                if (st == 'posted' || st == 'in_transit') {
                  await outboxStore.markSynced(item, ackMap);
                  pushedEvents++;
                } else if (st == 'duplicate') {
                  await outboxStore.markSynced(item, ackMap);
                  duplicates++;
                } else if (st == 'rejected') {
                  await outboxStore.markRejected(
                    item,
                    ackMap['error_code']?.toString() ?? 'REJECTED',
                    ackMap['error']?.toString() ?? 'Rejected by server',
                  );
                  rejected++;
                } else {
                  await outboxStore.scheduleRetry(
                    item,
                    item.attempts + 1,
                    ackMap['error']?.toString() ?? 'Sync error',
                  );
                  failed++;
                }
              } else {
                await outboxStore.scheduleRetry(
                  item,
                  item.attempts + 1,
                  'Missing server acknowledgement for ${item.clientUuid}',
                );
                failed++;
              }
            }

            for (final item in shiftItems) {
              final itemAck = shiftAcks[item.clientUuid];
              if (itemAck is Map) {
                final ackMap = Map<String, dynamic>.from(itemAck);
                final st = ackMap['status']?.toString();
                if (st == 'posted') {
                  await outboxStore.markSynced(item, ackMap);
                  pushedShifts++;
                } else if (st == 'duplicate') {
                  await outboxStore.markSynced(item, ackMap);
                  duplicates++;
                } else if (st == 'rejected') {
                  await outboxStore.markRejected(
                    item,
                    ackMap['error_code']?.toString() ?? 'REJECTED',
                    ackMap['error']?.toString() ?? 'Rejected by server',
                  );
                  rejected++;
                } else {
                  await outboxStore.scheduleRetry(
                    item,
                    item.attempts + 1,
                    ackMap['error']?.toString() ?? 'Sync error',
                  );
                  failed++;
                }
              } else {
                await outboxStore.scheduleRetry(
                  item,
                  item.attempts + 1,
                  'Missing server acknowledgement for ${item.clientUuid}',
                );
                failed++;
              }
            }
          }

          for (final item in voidItems) {
            final targetClientUuid = (item.payload['original_client_uuid'] ??
                    item.payload['target_client_uuid'] ??
                    item.clientUuid)
                .toString();
            final voidClientUuid = (item.payload['void_client_uuid'] ??
                    item.payload['reversal_client_uuid'] ??
                    item.clientUuid)
                .toString();
            final reason = (item.payload['reason'] ?? 'Voided on terminal').toString();
            final occurredAtRaw = item.payload['occurred_at']?.toString();
            final occurredAt = occurredAtRaw != null ? DateTime.tryParse(occurredAtRaw)?.toUtc() : null;

            try {
              final voidAck = await apiClient.voidEvent(
                bearerToken: token,
                clientUuid: targetClientUuid,
                voidClientUuid: voidClientUuid,
                reason: reason,
                occurredAt: occurredAt,
              );
              final st = voidAck['status']?.toString();
              if (st == 'duplicate' || st == 'already_voided') {
                await outboxStore.markSynced(item, voidAck);
                duplicates++;
              } else {
                await outboxStore.markSynced(item, voidAck);
                pushedEvents++;
              }
            } on EdgeException catch (e) {
              if (e.isRevoked) rethrow;
              if (e.statusCode == 422 || (e.statusCode == 404 && item.attempts >= 3)) {
                await outboxStore.markRejected(
                  item,
                  e.code ?? 'VOID_REJECTED',
                  e.message,
                );
                rejected++;
              } else {
                await outboxStore.scheduleRetry(item, item.attempts + 1, e.message);
                failed++;
              }
            }
          }

          if (due.length < config.syncBatchSize || failed > batchFailuresBefore) {
            break;
          }
        }
      }

      if (pullAdapter != null && policy?.canPull != false) {
        final pullOutcome = await _pullDeltaPages(
          token: token,
          pullAdapter: pullAdapter!,
          includeOwn: false,
          maxPages: 15,
        );
        pulledChanges = pullOutcome.applied;
        deferredChanges = pullOutcome.deferred;
      }

      final since = forceBootstrap ? null : await outboxStore.getLastBootstrapAt();
      final bootstrapPayload = await apiClient.bootstrap(
        bearerToken: token,
        since: since,
        scopes: config.defaultBootstrapScopes,
      );
      await adapter.applyBootstrap(bootstrapPayload);
      final serverTimeRaw = bootstrapPayload['server_time']?.toString();
      final serverTime = serverTimeRaw != null ? DateTime.tryParse(serverTimeRaw) : null;
      await outboxStore.setLastBootstrapAt(serverTime ?? DateTime.now().toUtc());
      bootstrapPulled = true;

      _nextAllowedAt = null;
      _status = _status.copyWith(
        isSyncing: false,
        consecutiveFailures: 0,
        lastSyncAt: DateTime.now(),
        lastError: null,
        lastErrorCode: null,
        pendingCount: await outboxStore.countPending(),
        failedCount: await outboxStore.countFailed(),
      );
      notifyListeners();

      return EdgeSyncReport(
        pushedEvents: pushedEvents,
        pushedShifts: pushedShifts,
        duplicates: duplicates,
        rejected: rejected,
        failed: failed,
        bootstrapPulled: bootstrapPulled,
        pulledChanges: pulledChanges,
        deferredChanges: deferredChanges,
      );
    } on EdgeException catch (e) {
      if (e.isRevoked) {
        stop();
        await bindingService.markRevoked();
        _status = _status.copyWith(
          isSyncing: false,
          lastError: e.message,
          lastErrorCode: e.code,
        );
        notifyListeners();
        return EdgeSyncReport(
          pushedEvents: pushedEvents,
          pushedShifts: pushedShifts,
          duplicates: duplicates,
          rejected: rejected,
          failed: failed,
          bootstrapPulled: false,
          revoked: true,
          errorCode: e.code,
          errorMessage: e.message,
        );
      }

      final failures = _status.consecutiveFailures + 1;
      final backoffSeconds = math.min(1800, 30 * math.pow(2, failures - 1).toInt());
      _nextAllowedAt = DateTime.now().add(Duration(seconds: backoffSeconds));

      _status = _status.copyWith(
        isSyncing: false,
        consecutiveFailures: failures,
        lastError: e.message,
        lastErrorCode: e.code,
        pendingCount: await outboxStore.countPending(),
        failedCount: await outboxStore.countFailed(),
      );
      notifyListeners();

      return EdgeSyncReport(
        pushedEvents: pushedEvents,
        pushedShifts: pushedShifts,
        duplicates: duplicates,
        rejected: rejected,
        failed: failed,
        bootstrapPulled: bootstrapPulled,
        moduleDisabled: e.isModuleDisabled,
        licenseInvalid: e.isLicenseInvalid,
        errorCode: e.code,
        errorMessage: e.message,
      );
    } catch (e) {
      final failures = _status.consecutiveFailures + 1;
      final backoffSeconds = math.min(1800, 30 * math.pow(2, failures - 1).toInt());
      _nextAllowedAt = DateTime.now().add(Duration(seconds: backoffSeconds));

      _status = _status.copyWith(
        isSyncing: false,
        consecutiveFailures: failures,
        lastError: e.toString(),
        lastErrorCode: null,
        pendingCount: await outboxStore.countPending(),
        failedCount: await outboxStore.countFailed(),
      );
      notifyListeners();

      return EdgeSyncReport(
        pushedEvents: pushedEvents,
        pushedShifts: pushedShifts,
        duplicates: duplicates,
        rejected: rejected,
        failed: failed,
        bootstrapPulled: bootstrapPulled,
        errorMessage: e.toString(),
      );
    } finally {
      _running = false;
    }
  }

  /// Disaster-recovery / fresh-terminal hydration: resets pull cursor to `0`,
  /// pulls all cloud records (including those originally created by this terminal
  /// uuid) across all pages, then runs a full bootstrap.
  Future<EdgeSyncReport> hydrateFromCloud() async {
    if (_running) {
      return const EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: false,
      );
    }

    final token = bindingService.state.token;
    if (!bindingService.isLinked || token == null || token.isEmpty) {
      return const EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: false,
      );
    }

    final activePullAdapter = pullAdapter;
    if (activePullAdapter == null) {
      return syncNow(forceBootstrap: true, forceHeartbeat: true);
    }

    _running = true;
    _status = _status.copyWith(isSyncing: true, lastError: null, lastErrorCode: null);
    notifyListeners();

    int pulledChanges = 0;
    int deferredChanges = 0;
    bool bootstrapPulled = false;

    try {
      await _performHeartbeat(token);
      await activePullAdapter.setLastPullSeq(0);

      final pullOutcome = await _pullDeltaPages(
        token: token,
        pullAdapter: activePullAdapter,
        includeOwn: true,
        maxPages: 100,
      );
      pulledChanges = pullOutcome.applied;
      deferredChanges = pullOutcome.deferred;

      final bootstrapPayload = await apiClient.bootstrap(
        bearerToken: token,
        since: null,
        scopes: config.defaultBootstrapScopes,
      );
      await adapter.applyBootstrap(bootstrapPayload);
      final serverTimeRaw = bootstrapPayload['server_time']?.toString();
      final serverTime = serverTimeRaw != null ? DateTime.tryParse(serverTimeRaw) : null;
      await outboxStore.setLastBootstrapAt(serverTime ?? DateTime.now().toUtc());
      bootstrapPulled = true;

      _nextAllowedAt = null;
      _status = _status.copyWith(
        isSyncing: false,
        consecutiveFailures: 0,
        lastSyncAt: DateTime.now(),
        lastError: null,
        lastErrorCode: null,
        pendingCount: await outboxStore.countPending(),
        failedCount: await outboxStore.countFailed(),
      );
      notifyListeners();

      return EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: bootstrapPulled,
        pulledChanges: pulledChanges,
        deferredChanges: deferredChanges,
      );
    } on EdgeException catch (e) {
      if (e.isRevoked) {
        stop();
        await bindingService.markRevoked();
      }
      _status = _status.copyWith(
        isSyncing: false,
        lastError: e.message,
        lastErrorCode: e.code,
      );
      notifyListeners();
      return EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: bootstrapPulled,
        pulledChanges: pulledChanges,
        deferredChanges: deferredChanges,
        revoked: e.isRevoked,
        moduleDisabled: e.isModuleDisabled,
        licenseInvalid: e.isLicenseInvalid,
        errorCode: e.code,
        errorMessage: e.message,
      );
    } catch (e) {
      _status = _status.copyWith(
        isSyncing: false,
        lastError: e.toString(),
        lastErrorCode: null,
      );
      notifyListeners();
      return EdgeSyncReport(
        pushedEvents: 0,
        pushedShifts: 0,
        duplicates: 0,
        rejected: 0,
        failed: 0,
        bootstrapPulled: bootstrapPulled,
        pulledChanges: pulledChanges,
        deferredChanges: deferredChanges,
        errorMessage: e.toString(),
      );
    } finally {
      _running = false;
    }
  }

  Future<EdgeTerminalSyncPolicy?> _performHeartbeat(String token) async {
    try {
      if (_cachedHwInfo == null && _deviceIdentity != null) {
        try {
          _cachedHwInfo = await _deviceIdentity.collect();
        } catch (_) {}
      }
      final hb = await apiClient.heartbeat(
        bearerToken: token,
        appVersion: config.appVersion,
        hostname: _cachedHwInfo?.hostname,
        deviceSerial: _cachedHwInfo?.serial,
      );
      _lastHeartbeatAt = DateTime.now();
      final term = hb['terminal'];
      final branch = hb['branch'];
      final wh = hb['warehouse'];
      final cb = hb['cashbox'];
      await bindingService.updateResolvedMetadata(
        terminalName: term is Map ? term['name']?.toString() : null,
        branchId: branch is Map ? (branch['id'] as num?)?.toInt() : null,
        branchName: branch is Map ? (branch['name_ar'] ?? branch['name'])?.toString() : null,
        warehouseId: wh is Map ? (wh['id'] as num?)?.toInt() : null,
        warehouseName: wh is Map ? wh['name']?.toString() : null,
        defaultCashboxId: cb is Map ? (cb['id'] as num?)?.toInt() : null,
        defaultCashboxName: cb is Map ? (cb['name_ar'] ?? cb['name'])?.toString() : null,
      );
      final rawPolicy = hb['policy'];
      if (rawPolicy is Map) {
        final policy = EdgeTerminalSyncPolicy.fromJson(Map<String, dynamic>.from(rawPolicy));
        await pullAdapter?.onPolicyUpdated(policy);
        return policy;
      }
      return null;
    } on EdgeException catch (e) {
      if (e.isRevoked) rethrow;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<({int applied, int deferred})> _pullDeltaPages({
    required String token,
    required EdgePullSyncAdapter pullAdapter,
    required bool includeOwn,
    required int maxPages,
  }) async {
    int totalApplied = 0;
    int lastDeferred = 0;

    for (var page = 0; page < maxPages; page++) {
      final afterSeq = await pullAdapter.getLastPullSeq();
      final res = await apiClient.syncDown(
        bearerToken: token,
        afterSeq: afterSeq,
        limit: 200,
        includeOwn: includeOwn,
      );

      final rawChanges = res['changes'];
      final changes = rawChanges is List
          ? rawChanges.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const <Map<String, dynamic>>[];

      if (changes.isNotEmpty) {
        final applyRes = await pullAdapter.applyPullBatch(changes);
        totalApplied += applyRes.applied;
        lastDeferred = applyRes.deferred;
      }

      final nextSeq = (res['next_seq'] as num?)?.toInt() ?? afterSeq;
      if (nextSeq > afterSeq) {
        await pullAdapter.setLastPullSeq(nextSeq);
      }

      final hasMore = res['has_more'] == true;
      if (!hasMore || changes.isEmpty) {
        break;
      }
    }

    return (applied: totalApplied, deferred: lastDeferred);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

