import 'package:sbs_erp_security/sbs_erp_security.dart' as shared;

import '../../data/local/daos/sync_dao.dart';

export 'package:sbs_erp_security/sbs_erp_security.dart'
    show ClockAnchorStore, ClockCheckResult;

class _SyncDaoClockAnchorStore implements shared.ClockAnchorStore {
  const _SyncDaoClockAnchorStore(this._dao);

  final SyncDao _dao;

  @override
  Future<String?> getSyncState(String key) => _dao.getSyncState(key);

  @override
  Future<void> setSyncState(String key, String value) =>
      _dao.setSyncState(key, value);
}

/// 3-Anchor Monotonic Clock Guard configured for SClinic (`sclinic.db`).
class MonotonicClockGuard extends shared.MonotonicClockGuard {
  MonotonicClockGuard({
    required super.bridge,
    super.externalAnchorPath,
    super.rollbackTolerance = const Duration(minutes: 10),
  }) : super(config: defaultConfig);

  static const shared.MonotonicClockConfig defaultConfig =
      shared.MonotonicClockConfig(
    macPepper: 'suezat:sclinic:clock:v1:5a2d8e91',
    anchorFileName: '.scl_anchor.dat',
  );

  @override
  Future<shared.ClockCheckResult> checkAndAdvance({
    required shared.HardwareSnapshot hw,
    shared.ClockAnchorStore? store,
    SyncDao? syncDao,
    DateTime? nowOverrideUtc,
    DateTime? latestDbRecordUtc,
    DateTime? trustedServerUtc,
  }) {
    final effectiveStore =
        store ?? (syncDao != null ? _SyncDaoClockAnchorStore(syncDao) : null);
    return super.checkAndAdvance(
      hw: hw,
      store: effectiveStore,
      nowOverrideUtc: nowOverrideUtc,
      latestDbRecordUtc: latestDbRecordUtc,
      trustedServerUtc: trustedServerUtc,
    );
  }
}
