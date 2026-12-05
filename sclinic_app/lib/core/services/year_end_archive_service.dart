// ignore_for_file: prefer_initializing_formals
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sq;

import '../../data/local/database.dart';

class ArchiveResult {
  const ArchiveResult({
    required this.archivePath,
    required this.archivedAppointments,
    required this.archivedVisits,
    required this.archivedTransactions,
  });

  final String archivePath;
  final int archivedAppointments;
  final int archivedVisits;
  final int archivedTransactions;
}

/// Exports historical appointments, visits, and financial transactions strictly
/// older than `cutoffDate` into a standalone encrypted archive SQLite file (`SCL-T31`).
class YearEndArchiveService {
  const YearEndArchiveService(this._db);

  final AppDatabase _db;

  Future<ArchiveResult> archiveBeforeDate({
    required DateTime cutoffDate,
    required String archiveDirPath,
    bool purgeFromActive = false,
    String? encryptionKeyHex,
  }) async {
    final dir = Directory(archiveDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final archivePath = p.join(
      archiveDirPath,
      'sclinic_archive_${cutoffDate.year}.db',
    );
    final archiveFile = File(archivePath);
    if (await archiveFile.exists()) {
      await archiveFile.delete();
    }

    final cutoffSeconds = cutoffDate.millisecondsSinceEpoch ~/ 1000;

    final appointments = await _db.customSelect(
      'SELECT * FROM appointments WHERE start_at < ?',
      variables: [Variable.withInt(cutoffSeconds)],
    ).get();

    final visits = await _db.customSelect(
      'SELECT * FROM visits WHERE arrived_at < ?',
      variables: [Variable.withInt(cutoffSeconds)],
    ).get();

    final txs = await _db.customSelect(
      'SELECT * FROM clinic_transactions WHERE created_at < ?',
      variables: [Variable.withInt(cutoffSeconds)],
    ).get();

    final archiveDb = sq.sqlite3.open(archivePath);
    try {
      if (encryptionKeyHex != null && encryptionKeyHex.isNotEmpty) {
        archiveDb.execute("PRAGMA key = \"x'$encryptionKeyHex'\";");
        archiveDb.execute('PRAGMA cipher_compatibility = 4;');
      }
      archiveDb.execute('''
        CREATE TABLE archive_metadata (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        );
        CREATE TABLE archived_appointments (
          id INTEGER PRIMARY KEY,
          uuid TEXT NOT NULL,
          patient_id INTEGER NOT NULL,
          provider_id INTEGER NOT NULL,
          start_at INTEGER NOT NULL,
          end_at INTEGER NOT NULL,
          status TEXT NOT NULL
        );
        CREATE TABLE archived_visits (
          id INTEGER PRIMARY KEY,
          uuid TEXT NOT NULL,
          patient_id INTEGER NOT NULL,
          provider_id INTEGER,
          arrived_at INTEGER NOT NULL,
          status TEXT NOT NULL,
          queue_number INTEGER NOT NULL
        );
        CREATE TABLE archived_clinic_transactions (
          id INTEGER PRIMARY KEY,
          uuid TEXT NOT NULL,
          receipt_number TEXT NOT NULL,
          category TEXT NOT NULL,
          net_amount_minor INTEGER NOT NULL,
          created_at INTEGER NOT NULL
        );
      ''');

      archiveDb.execute(
        'INSERT INTO archive_metadata (key, value) VALUES (?, ?)',
        ['cutoff_iso', cutoffDate.toIso8601String()],
      );

      for (final row in appointments) {
        archiveDb.execute(
          'INSERT INTO archived_appointments VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            row.read<int>('id'),
            row.read<String>('uuid'),
            row.read<int>('patient_id'),
            row.read<int>('provider_id'),
            row.read<int>('start_at'),
            row.read<int>('end_at'),
            row.read<String>('status'),
          ],
        );
      }

      for (final row in visits) {
        archiveDb.execute(
          'INSERT INTO archived_visits VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            row.read<int>('id'),
            row.read<String>('uuid'),
            row.read<int>('patient_id'),
            row.readNullable<int>('provider_id'),
            row.read<int>('arrived_at'),
            row.read<String>('status'),
            row.read<int>('queue_number'),
          ],
        );
      }

      for (final row in txs) {
        archiveDb.execute(
          'INSERT INTO archived_clinic_transactions VALUES (?, ?, ?, ?, ?, ?)',
          [
            row.read<int>('id'),
            row.read<String>('uuid'),
            row.read<String>('receipt_number'),
            row.read<String>('category'),
            row.read<int>('net_amount_minor'),
            row.read<int>('created_at'),
          ],
        );
      }
    } finally {
      archiveDb.close();
    }

    if (purgeFromActive) {
      await _db.transaction(() async {
        await _db.customStatement(
          'DELETE FROM clinic_transactions WHERE created_at < ? '
          'AND id NOT IN (SELECT transaction_id FROM doctor_settlements)',
          [cutoffSeconds],
        );
      });
      await _db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
    }

    return ArchiveResult(
      archivePath: archivePath,
      archivedAppointments: appointments.length,
      archivedVisits: visits.length,
      archivedTransactions: txs.length,
    );
  }
}
