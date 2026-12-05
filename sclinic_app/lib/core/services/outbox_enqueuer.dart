import '../../data/local/daos/sync_dao.dart';

/// Optional LAN relay abstraction implemented by `LanSyncCoordinator` in Phase 7.
abstract interface class LanOutboxRelay {
  Future<bool> get isClientMode;
  Future<void> relayOutboxEvent({
    required String entityType,
    required String entityUuid,
    required Map<String, dynamic> payload,
  });
}

/// Transactional Outbox enqueuer (`ADR-SCL-05`).
///
/// MUST be invoked inside the same Drift `db.transaction` block as the domain
/// mutation. When `isLinked == true`, writes into `sync_queue`. When unlinked on
/// a LAN client node, relays to the Master Hub PC.
class OutboxEnqueuer {
  const OutboxEnqueuer(
    this._syncDao, {
    this._lanRelay,
  });

  final SyncDao _syncDao;
  final LanOutboxRelay? _lanRelay;

  Future<void> enqueueIfLinked({
    required String entityType,
    required String entityUuid,
    required Map<String, dynamic> payload,
    bool forceQueueWhenUnlinked = false,
  }) async {
    final normalized = <String, dynamic>{
      'schema_version': 1,
      ...payload,
    };

    final linked = await _syncDao.isCloudLinked();
    if (linked || forceQueueWhenUnlinked) {
      await _syncDao.enqueueOutbox(
        entityType: entityType,
        entityUuid: entityUuid,
        payload: normalized,
      );
      return;
    }

    if (_lanRelay != null && await _lanRelay.isClientMode) {
      await _lanRelay.relayOutboxEvent(
        entityType: entityType,
        entityUuid: entityUuid,
        payload: normalized,
      );
    }
  }
}
