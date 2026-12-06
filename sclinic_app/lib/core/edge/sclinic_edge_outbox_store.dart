import 'dart:convert';
import 'dart:math' as math;

import 'package:sbs_edge_sync/sbs_edge_sync.dart';

import '../../data/local/daos/sync_dao.dart';

/// Outbox store bridging SClinic's local Drift `SyncQueue` with
/// `packages/sbs_edge_sync` `EdgeSyncEngine` (`SCL-T26`).
class SclinicEdgeOutboxStore implements EdgeOutboxStore {
  SclinicEdgeOutboxStore(this._syncDao);

  final SyncDao _syncDao;

  static const String _cursorKey = 'edge_last_bootstrap_at';
  static const int maxRetryAttempts = 8;

  @override
  Future<List<EdgeOutboxItem>> fetchDueItems({required int limit}) async {
    final rows = await _syncDao.getDueOutboxItems(limit: limit);
    return rows.map((row) {
      final decoded = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      final isShift =
          row.entityType == 'shift_close' ||
          row.entityType == 'shift_closing' ||
          row.entityType == 'shift';
      final isVoid =
          row.entityType == 'transaction_void' || row.entityType == 'void';

      if (isShift) {
        decoded['client_uuid'] ??= row.entityUuid;
        if (decoded['total_payouts_out_minor'] == null &&
            decoded['total_doctor_payouts_out_minor'] != null) {
          decoded['total_payouts_out_minor'] =
              decoded['total_doctor_payouts_out_minor'];
        }
        _normalizeUtcField(decoded, 'opened_at');
        _normalizeUtcField(decoded, 'closed_at');
        return EdgeOutboxItem(
          id: row.id.toString(),
          clientUuid: row.entityUuid,
          kind: 'shift',
          payload: decoded,
          attempts: row.attemptCount,
        );
      }

      if (isVoid) {
        final origUuid =
            (decoded['original_client_uuid'] ??
                    decoded['target_client_uuid'] ??
                    row.entityUuid)
                .toString();
        decoded['original_client_uuid'] = origUuid;
        decoded['void_client_uuid'] ??=
            decoded['reversal_client_uuid'] ?? row.entityUuid;
        decoded['occurred_at'] ??= decoded['voided_at'];
        _normalizeUtcField(decoded, 'occurred_at');
        return EdgeOutboxItem(
          id: row.id.toString(),
          clientUuid: origUuid,
          kind: 'void',
          payload: decoded,
          attempts: row.attemptCount,
        );
      }

      decoded['event_type'] ??= _normalizeEventType(row.entityType);
      decoded['client_uuid'] ??= row.entityUuid;
      decoded['occurred_at'] ??=
          decoded['settled_at'] ?? decoded['completed_at'];
      _normalizeUtcField(decoded, 'occurred_at');

      return EdgeOutboxItem(
        id: row.id.toString(),
        clientUuid: row.entityUuid,
        kind: 'event',
        payload: decoded,
        attempts: row.attemptCount,
      );
    }).toList();
  }

  void _normalizeUtcField(Map<String, dynamic> map, String key) {
    final raw = map[key]?.toString();
    if (raw == null || raw.isEmpty) {
      map[key] = DateTime.now().toUtc().toIso8601String();
      return;
    }
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      map[key] = parsed.toUtc().toIso8601String();
    }
  }

  String _normalizeEventType(String entityType) {
    if (entityType.startsWith('clinic.')) return entityType;
    return switch (entityType) {
      'patient' || 'patient_upsert' => 'clinic.patient_upsert',
      'appointment' || 'appointment_upsert' => 'clinic.appointment_upsert',
      'visit_completed' => 'clinic.visit_completed',
      'treatment_plan' => 'clinic.treatment_plan_upsert',
      'prescription' => 'clinic.prescription_issued',
      'consent' => 'clinic.consent_signed',
      'attachment' => 'clinic.attachment_created',
      'payment' => 'clinic.payment',
      'expense' => 'clinic.expense',
      'doctor_settlement' => 'clinic.doctor_settlement',
      'reminder_dispatch' => 'clinic.reminder_dispatch',
      _ => 'clinic.$entityType',
    };
  }

  @override
  Future<void> markSynced(EdgeOutboxItem item, Map<String, dynamic> ack) async {
    await _syncDao.markOutboxDone(int.parse(item.id));

    final eventType = item.payload['event_type']?.toString() ?? '';

    // 1. AnswerMachine reminder dispatch ACK reconciliation
    if (eventType == 'clinic.reminder_dispatch' || ack['dispatch_id'] != null) {
      final reminderUuid = (item.payload['reminder_uuid'] ?? item.clientUuid)
          .toString();
      await _syncDao.markReminderDispatched(
        reminderUuid: reminderUuid,
        dispatchId: ack['dispatch_id']?.toString(),
        channelId: ack['channel_id']?.toString(),
      );
    }

    // 2. Reconcile remote_id / remote_party_id returned by SBS Edge
    final remoteId = (ack['remote_id'] as num?)?.toInt();
    final remotePartyId =
        (ack['remote_party_id'] as num?)?.toInt() ??
        (ack['party_id'] as num?)?.toInt();

    // 3. Clinical attachment ACK reconciliation (server may return remote_id)
    if (eventType == 'clinic.attachment_created') {
      await _syncDao.markAttachmentSynced(
        uuid: item.clientUuid,
        remoteId: remoteId != null && remoteId > 0 ? remoteId : null,
      );
    }

    if (remoteId != null && remoteId > 0) {
      switch (eventType) {
        case 'clinic.patient_upsert':
          await _syncDao.linkEntityRemoteId(
            tableName: 'patients',
            uuid: item.clientUuid,
            remoteId: remoteId,
          );
        case 'clinic.appointment_upsert':
          await _syncDao.linkEntityRemoteId(
            tableName: 'appointments',
            uuid: item.clientUuid,
            remoteId: remoteId,
          );
        case 'clinic.provider_upsert':
          await _syncDao.linkEntityRemoteId(
            tableName: 'providers',
            uuid: item.clientUuid,
            remoteId: remoteId,
            remotePartyId: remotePartyId,
          );
        case 'clinic.service_upsert':
          await _syncDao.linkEntityRemoteId(
            tableName: 'services',
            uuid: item.clientUuid,
            remoteId: remoteId,
          );
        case 'clinic.chair_upsert':
          await _syncDao.linkEntityRemoteId(
            tableName: 'chairs',
            uuid: item.clientUuid,
            remoteId: remoteId,
          );
      }
    } else if (remotePartyId != null &&
        remotePartyId > 0 &&
        eventType == 'clinic.provider_upsert') {
      await _syncDao.linkEntityRemoteId(
        tableName: 'providers',
        uuid: item.clientUuid,
        remoteId: remotePartyId,
        remotePartyId: remotePartyId,
      );
    }
  }

  @override
  Future<void> markRejected(
    EdgeOutboxItem item,
    String errorCode,
    String error,
  ) async {
    await _syncDao.markOutboxRetryOrFailed(
      id: int.parse(item.id),
      nextAttemptCount: item.attempts + 1,
      nextRetryAt: DateTime.now().add(const Duration(days: 365)),
      error: '$errorCode: $error',
      isFailed: true,
    );
  }

  @override
  Future<void> scheduleRetry(
    EdgeOutboxItem item,
    int attempts,
    String error,
  ) async {
    if (attempts >= maxRetryAttempts) {
      await _syncDao.markOutboxRetryOrFailed(
        id: int.parse(item.id),
        nextAttemptCount: attempts,
        nextRetryAt: null,
        error: 'MAX_RETRIES_EXCEEDED: $error',
        isFailed: true,
      );
      return;
    }

    final backoffSeconds = math.min(
      1800,
      30 * math.pow(2, math.max(0, attempts - 1)).toInt(),
    );
    await _syncDao.markOutboxRetryOrFailed(
      id: int.parse(item.id),
      nextAttemptCount: attempts,
      nextRetryAt: DateTime.now().add(Duration(seconds: backoffSeconds)),
      error: error,
      isFailed: false,
    );
  }

  @override
  Future<DateTime?> getLastBootstrapAt() async {
    final raw = await _syncDao.getSyncState(_cursorKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  @override
  Future<void> setLastBootstrapAt(DateTime timestamp) {
    return _syncDao.setSyncState(
      _cursorKey,
      timestamp.toUtc().toIso8601String(),
    );
  }

  @override
  Future<int> countPending() => _syncDao.countPendingOutbox();

  @override
  Future<int> countFailed() => _syncDao.countFailedOutbox();
}
