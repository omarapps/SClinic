import '../models/edge_models.dart';

/// Host-app database adapter so the app owns atomic Drift transactions.
abstract class EdgeOutboxStore {
  Future<List<EdgeOutboxItem>> fetchDueItems({required int limit});
  Future<void> markSynced(EdgeOutboxItem item, Map<String, dynamic> ack);
  Future<void> markRejected(EdgeOutboxItem item, String errorCode, String error);
  Future<void> scheduleRetry(EdgeOutboxItem item, int attempts, String error);
  Future<DateTime?> getLastBootstrapAt();
  Future<void> setLastBootstrapAt(DateTime timestamp);
  Future<int> countPending();
  Future<int> countFailed();
}

/// Host-app domain adapter for applying incremental bootstrap snapshots.
abstract class EdgeSyncAdapter {
  Future<void> applyBootstrap(Map<String, dynamic> payload);
}

/// Optional host-app adapter for monotonic bidirectional pull (`sync/down`)
/// and server-pushed terminal policy synchronization.
abstract class EdgePullSyncAdapter {
  Future<int> getLastPullSeq();
  Future<void> setLastPullSeq(int seq);
  Future<EdgePullApplyResult> applyPullBatch(List<Map<String, dynamic>> changes);
  Future<void> onPolicyUpdated(EdgeTerminalSyncPolicy policy);
  Future<EdgeTerminalSyncPolicy?> getCachedPolicy();
}

