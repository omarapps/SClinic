import 'dart:convert';

import 'package:drift/drift.dart';

import '../../data/local/database.dart';

/// Immutable security, clinical & financial override audit logger.
class AuditLogger {
  const AuditLogger(this._db);

  final AppDatabase _db;

  Future<int> log({
    required int userId,
    required String action,
    required String entityType,
    int? entityId,
    Map<String, dynamic> details = const {},
    String? reason,
  }) {
    return _db.into(_db.auditLogs).insert(
          AuditLogsCompanion.insert(
            userId: userId,
            action: action,
            entityType: entityType,
            entityId: Value(entityId),
            detailsJson: jsonEncode(details),
            reason: Value(reason),
          ),
        );
  }
}
