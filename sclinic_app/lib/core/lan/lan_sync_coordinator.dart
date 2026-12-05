// ignore_for_file: prefer_initializing_formals
import '../../data/local/daos/sync_dao.dart';
import '../services/outbox_enqueuer.dart';
import 'lan_sync_client.dart';
import 'lan_sync_server.dart';

enum LanMode {
  standalone('standalone'),
  masterHub('master_hub'),
  clientNode('client_node');

  const LanMode(this.dbValue);
  final String dbValue;

  static LanMode fromDbValue(String? value) {
    return LanMode.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => LanMode.standalone,
    );
  }
}

/// Coordinates LAN mode (`standalone` / `master_hub` / `client_node`),
/// dispatches local domain mutations to peers, and relays cloud outbox events
/// from secondary client terminals to the Master Hub (`SCL-T32`).
class LanSyncCoordinator implements LanOutboxRelay {
  LanSyncCoordinator({
    required SyncDao syncDao,
    required LanSyncServer server,
    required LanSyncClient client,
  })  : _syncDao = syncDao,
        _server = server,
        _client = client;

  final SyncDao _syncDao;
  final LanSyncServer _server;
  final LanSyncClient _client;
  LanMode _cachedMode = LanMode.standalone;

  LanMode get currentMode => _cachedMode;
  LanSyncServer get server => _server;
  LanSyncClient get client => _client;

  @override
  Future<bool> get isClientMode async {
    final mode = await getMode();
    return mode == LanMode.clientNode && _client.isConnected;
  }

  @override
  Future<void> relayOutboxEvent({
    required String entityType,
    required String entityUuid,
    required Map<String, dynamic> payload,
  }) async {
    if (!await isClientMode) return;
    await _client.pushEvent({
      'origin_node_id': _client.nodeId ?? 'CLIENT',
      'entity_type': 'cloud_outbox_relay',
      'entity_uuid': entityUuid,
      'operation': 'upsert',
      'payload': {
        'relay_entity_type': entityType,
        'payload': payload,
      },
    });
  }

  Future<LanMode> getMode() async {
    final raw = await _syncDao.getSyncState('lan_mode');
    _cachedMode = LanMode.fromDbValue(raw);
    return _cachedMode;
  }

  Future<void> setMode(LanMode mode) async {
    _cachedMode = mode;
    await _syncDao.setSyncState('lan_mode', mode.dbValue);
    if (mode == LanMode.standalone) {
      await _server.stop();
      await _client.disconnect();
    } else if (mode == LanMode.masterHub) {
      await _client.disconnect();
      await _server.start(enableUdpBeacon: true);
    }
  }

  Future<void> broadcastChangeIfEnabled({
    required String originNodeId,
    required String entityType,
    required String entityUuid,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final mode = await getMode();
    if (mode == LanMode.standalone) return;

    if (mode == LanMode.masterHub && _server.isRunning) {
      await _server.publishMasterEvent(
        originNodeId: originNodeId,
        entityType: entityType,
        entityUuid: entityUuid,
        operation: operation,
        payload: payload,
      );
    } else if (mode == LanMode.clientNode && _client.isConnected) {
      await _client.pushEvent({
        'origin_node_id': originNodeId,
        'entity_type': entityType,
        'entity_uuid': entityUuid,
        'operation': operation,
        'payload': payload,
      });
    }
  }
}
