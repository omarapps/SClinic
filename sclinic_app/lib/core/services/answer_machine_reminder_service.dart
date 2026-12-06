import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/sync_dao.dart';
import '../../data/local/database.dart';
import '../utils/contact_validators.dart';
import 'outbox_enqueuer.dart';

/// Configuration for optional standalone direct AnswerMachine relay (Mode B).
/// Credentials are NEVER hardcoded; stored in [FlutterSecureStorage] only.
class AnswerMachineRelayConfig {
  const AnswerMachineRelayConfig({
    required this.baseUrl,
    required this.bearerToken,
    this.defaultChannelKind = 'whatsapp',
    this.defaultChannelId,
  });

  final String baseUrl;
  final String bearerToken;
  final String defaultChannelKind;
  final String? defaultChannelId;
}

/// Dispatches appointment & recall reminders via **AnswerMachine** (`ADR-SCL-12`):
///
/// - **Mode A (Primary when SBS-linked):** Enqueues `clinic.reminder_dispatch` into
///   `SyncQueue`, which SBS forwards to `AnswerMachineClient::sendTransactionalNotify`.
/// - **Mode B (Standalone direct relay):** If user configured an AnswerMachine relay
///   URL + token in secure storage, POSTs directly to `<baseUrl>/api/integration/notify`.
/// - **Mode C (Offline / Unlinked fallback):** Marks reminder `queued` for automatic
///   retry when connectivity/link returns (plus manual copy in UI).
class AnswerMachineReminderService {
  AnswerMachineReminderService({
    required this._bookingDao,
    required this._syncDao,
    required this._outboxEnqueuer,
    Dio? dio,
    FlutterSecureStorage? secureStorage,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 12),
              ),
            ),
        _storage = secureStorage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            );

  final BookingDao _bookingDao;
  final SyncDao _syncDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final Dio _dio;
  final FlutterSecureStorage _storage;

  static const _keyRelayUrl = 'sclinic_am_relay_url';
  static const _keyRelayToken = 'sclinic_am_relay_token';
  static const _keyChannelKind = 'sclinic_am_channel_kind';
  static const _keyChannelId = 'sclinic_am_channel_id';

  Future<void> saveRelayConfig(AnswerMachineRelayConfig config) async {
    await _storage.write(key: _keyRelayUrl, value: config.baseUrl.trim());
    await _storage.write(key: _keyRelayToken, value: config.bearerToken.trim());
    await _storage.write(key: _keyChannelKind, value: config.defaultChannelKind);
    if (config.defaultChannelId != null && config.defaultChannelId!.isNotEmpty) {
      await _storage.write(key: _keyChannelId, value: config.defaultChannelId);
    } else {
      await _storage.delete(key: _keyChannelId);
    }
  }

  Future<void> clearRelayConfig() async {
    await _storage.delete(key: _keyRelayUrl);
    await _storage.delete(key: _keyRelayToken);
    await _storage.delete(key: _keyChannelKind);
    await _storage.delete(key: _keyChannelId);
  }

  Future<AnswerMachineRelayConfig?> loadRelayConfig() async {
    try {
      final url = await _storage.read(key: _keyRelayUrl);
      final token = await _storage.read(key: _keyRelayToken);
      if (url == null || url.isEmpty || token == null || token.isEmpty) {
        return null;
      }
      final kind = (await _storage.read(key: _keyChannelKind)) ?? 'whatsapp';
      final channelId = await _storage.read(key: _keyChannelId);
      return AnswerMachineRelayConfig(
        baseUrl: url,
        bearerToken: token,
        defaultChannelKind: kind,
        defaultChannelId: channelId,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads AnswerMachine bootstrap metadata persisted by `SClinicEdgeSyncAdapter`.
  Future<Map<String, dynamic>> readBootstrapConfig() async {
    final raw = await _syncDao.getSyncState('answer_machine_config_json');
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Builds the exact AnswerMachine `/api/integration/notify` body (`TransactionalNotifyBodySchema`).
  Map<String, dynamic> buildNotifyPayload(AppointmentReminder reminder) {
    final recipient = ContactValidators.normalizeToE164(reminder.recipient);
    return <String, dynamic>{
      'module': 'medical',
      'template_code': reminder.templateCode,
      if (reminder.channelId != null && reminder.channelId!.isNotEmpty)
        'channel_id': reminder.channelId,
      'channel_kind': reminder.channelKind,
      'recipient': recipient.isNotEmpty ? recipient : reminder.recipient,
      'text': reminder.messageText,
      'metadata': <String, dynamic>{
        'reminder_uuid': reminder.uuid,
        if (reminder.appointmentId != null)
          'appointment_id': reminder.appointmentId,
        'patient_id': reminder.patientId,
        if (reminder.recallId != null) 'recall_id': reminder.recallId,
        'source': 'sclinic',
      },
    };
  }

  /// Dispatches a single [reminder] via Mode A (SBS Edge outbox), Mode B
  /// (direct AnswerMachine relay), or Mode C (offline queue).
  Future<ReminderDispatchOutcome> dispatchReminder(
    AppointmentReminder reminder,
  ) async {
    final payload = buildNotifyPayload(reminder);

    // Mode A: SBS Edge Gateway linked -> enqueue `clinic.reminder_dispatch`
    final linked = await _syncDao.isCloudLinked();
    if (linked) {
      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.reminder_dispatch',
        entityUuid: reminder.uuid,
        payload: {
          'client_uuid': reminder.uuid,
          'event_type': 'clinic.reminder_dispatch',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': payload,
        },
      );
      await _bookingDao.updateReminder(
        reminder.id,
        AppointmentRemindersCompanion(
          status: const Value('queued'),
          attemptCount: Value(reminder.attemptCount + 1),
          errorMessage: const Value(null),
          updatedAt: Value(DateTime.now()),
        ),
      );
      return const ReminderDispatchOutcome(
        status: 'queued',
        mode: 'sbs_edge',
      );
    }

    // Mode B: Direct AnswerMachine relay configured
    final relay = await loadRelayConfig();
    if (relay != null) {
      final base = relay.baseUrl.replaceAll(RegExp(r'/*$'), '');
      try {
        final response = await _dio.post<Map<String, dynamic>>(
          '$base/api/integration/notify',
          data: payload,
          options: Options(
            headers: {
              'Authorization': 'Bearer ${relay.bearerToken}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
          ),
        );
        final body = response.data ?? const <String, dynamic>{};
        final dispatchId = body['dispatch_id']?.toString();
        final channelId = body['channel_id']?.toString();
        await _bookingDao.updateReminder(
          reminder.id,
          AppointmentRemindersCompanion(
            status: const Value('dispatched'),
            dispatchId: Value(dispatchId),
            channelId: Value(channelId ?? reminder.channelId),
            sentAt: Value(DateTime.now()),
            attemptCount: Value(reminder.attemptCount + 1),
            errorMessage: const Value(null),
            updatedAt: Value(DateTime.now()),
          ),
        );
        return ReminderDispatchOutcome(
          status: 'dispatched',
          mode: 'direct_relay',
          dispatchId: dispatchId,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        final errBody = e.response?.data;
        final msg = errBody is Map
            ? (errBody['message'] ?? errBody['code'] ?? e.message).toString()
            : (e.message ?? 'AnswerMachine relay error');
        final isPermanent = code == 422;
        await _bookingDao.updateReminder(
          reminder.id,
          AppointmentRemindersCompanion(
            status: Value(isPermanent ? 'failed' : 'queued'),
            attemptCount: Value(reminder.attemptCount + 1),
            errorMessage: Value(msg),
            updatedAt: Value(DateTime.now()),
          ),
        );
        return ReminderDispatchOutcome(
          status: isPermanent ? 'failed' : 'queued',
          mode: 'direct_relay',
          error: msg,
        );
      }
    }

    // Mode C: Offline / unlinked -> remain queued for later dispatch or manual copy
    await _bookingDao.updateReminder(
      reminder.id,
      AppointmentRemindersCompanion(
        status: const Value('queued'),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return const ReminderDispatchOutcome(
      status: 'queued',
      mode: 'offline_queue',
    );
  }

  /// Processes all reminders due as of [now].
  Future<int> dispatchDueReminders({DateTime? now}) async {
    final due = await _bookingDao.listDueReminders(asOf: now);
    var dispatchedCount = 0;
    for (final rem in due) {
      final outcome = await dispatchReminder(rem);
      if (outcome.status == 'dispatched' || outcome.status == 'queued') {
        dispatchedCount++;
      }
    }
    return dispatchedCount;
  }
}

class ReminderDispatchOutcome {
  const ReminderDispatchOutcome({
    required this.status,
    required this.mode,
    this.dispatchId,
    this.error,
  });

  final String status;
  final String mode;
  final String? dispatchId;
  final String? error;
}
