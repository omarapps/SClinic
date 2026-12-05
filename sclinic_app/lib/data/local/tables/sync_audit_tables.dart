import 'package:drift/drift.dart';

import 'clinic_setup_tables.dart';

/// Domain E — Sync Outbox, Sync State, LAN Sync, Backups & Immutable Audit Log (6 Tables).

@TableIndex(name: 'idx_syncq_status_retry', columns: {#status, #nextRetryAt})
class SyncQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entityType => text()();
  TextColumn get entityUuid => text()();
  TextColumn get payloadJson => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {entityType, entityUuid},
      ];
}

class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

@TableIndex(name: 'idx_audit_entity', columns: {#entityType, #entityId})
class AuditLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer().references(Users, #id)();
  TextColumn get action => text()();
  TextColumn get entityType => text()();
  IntColumn get entityId => integer().nullable()();
  TextColumn get detailsJson => text()();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class LanSyncEvents extends Table {
  IntColumn get seqId => integer().autoIncrement()();
  IntColumn get masterSeqId => integer().nullable()();
  TextColumn get eventUuid => text().unique()();
  TextColumn get originNodeId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityUuid => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  BoolColumn get isSyncedToMaster =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class BackupHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get fileName => text()();
  TextColumn get primaryPath => text()();
  TextColumn get secondaryPath => text().nullable()();
  TextColumn get triggerType => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get sha256 => text()();
  TextColumn get status => text()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class LanPairedNodes extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get nodeId => text().unique()();
  TextColumn get nodeName => text()();
  TextColumn get hwFingerprint => text()();
  TextColumn get tokenHash => text().unique()();
  TextColumn get hmacSecret => text()();
  BoolColumn get isRevoked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get pairedAt => dateTime().withDefault(currentDateAndTime)();
}
