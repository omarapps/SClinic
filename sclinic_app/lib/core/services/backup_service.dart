// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../data/local/database.dart';

enum BackupTriggerType {
  manual('manual'),
  shiftClose('shift_close'),
  scheduled('scheduled'),
  appExit('app_exit'),
  preRestore('pre_restore');

  const BackupTriggerType(this.dbValue);
  final String dbValue;
}

class BackupResult {
  const BackupResult({
    required this.fileName,
    required this.primaryPath,
    this.secondaryPath,
    required this.sha256,
    required this.sizeBytes,
    required this.status,
    this.attachmentsBackupDir,
  });

  final String fileName;
  final String primaryPath;
  final String? secondaryPath;
  final String sha256;
  final int sizeBytes;
  final String status;
  final String? attachmentsBackupDir;
}

/// Hot non-blocking `VACUUM INTO` backup service with SHA-256 sidecar,
/// keystore & clinical attachments copy, Dual-Path redundancy, and retention rotation (`SCL-T31`).
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;
  Timer? _scheduledTimer;

  Future<BackupResult> createHotBackup({
    required String primaryDirPath,
    String? secondaryDirPath,
    String? keystorePath,
    String? attachmentsDirPath,
    BackupTriggerType trigger = BackupTriggerType.manual,
    int keepDaily = 30,
    int keepShiftClose = 20,
  }) async {
    final primaryDir = Directory(primaryDirPath);
    if (!await primaryDir.exists()) {
      await primaryDir.create(recursive: true);
    }

    final stamp = DateFormat('yyyyMMdd_HHmmss_SSS').format(DateTime.now());
    final fileName = 'sclinic_${stamp}_${trigger.dbValue}.db';
    final primaryPath = p.join(primaryDirPath, fileName);

    // Non-blocking hot snapshot via VACUUM INTO
    final escapedPath = primaryPath.replaceAll("'", "''");
    await _db.customStatement("VACUUM INTO '$escapedPath';");

    final primaryFile = File(primaryPath);
    final bytes = await primaryFile.readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final shaFile = File('$primaryPath.sha256');
    await shaFile.writeAsString(digest);

    File? keystoreBackupFile;
    if (keystorePath != null && keystorePath.trim().isNotEmpty) {
      final ksSrc = File(keystorePath);
      if (await ksSrc.exists()) {
        keystoreBackupFile = await ksSrc.copy('$primaryPath.keystore.json');
      }
    }

    String? attachmentsBackupDir;
    if (attachmentsDirPath != null && attachmentsDirPath.trim().isNotEmpty) {
      final attSrc = Directory(attachmentsDirPath);
      if (await attSrc.exists()) {
        final targetAttDir = Directory('$primaryPath.attachments');
        await _copyDirectoryRecursive(attSrc, targetAttDir);
        attachmentsBackupDir = targetAttDir.path;
      }
    }

    String? secondaryPath;
    var status = 'success';
    var notes = '';

    if (secondaryDirPath != null && secondaryDirPath.trim().isNotEmpty) {
      try {
        final secDir = Directory(secondaryDirPath);
        if (!await secDir.exists()) {
          await secDir.create(recursive: true);
        }
        final targetPath = p.join(secondaryDirPath, fileName);
        await primaryFile.copy(targetPath);
        await shaFile.copy('$targetPath.sha256');
        if (keystoreBackupFile != null && await keystoreBackupFile.exists()) {
          await keystoreBackupFile.copy('$targetPath.keystore.json');
        }
        if (attachmentsBackupDir != null) {
          await _copyDirectoryRecursive(
            Directory(attachmentsBackupDir),
            Directory('$targetPath.attachments'),
          );
        }
        secondaryPath = targetPath;
      } catch (e) {
        status = 'secondary_failed';
        notes = 'Secondary backup failed: $e';
      }
    }

    await _db.into(_db.backupHistory).insert(
          BackupHistoryCompanion.insert(
            fileName: fileName,
            primaryPath: primaryPath,
            secondaryPath: Value(secondaryPath),
            triggerType: trigger.dbValue,
            sizeBytes: bytes.length,
            sha256: digest,
            status: status,
            notes: Value(notes.isEmpty ? null : notes),
          ),
        );

    await _pruneOldBackups(
      trigger: trigger,
      keepCount: trigger == BackupTriggerType.shiftClose
          ? keepShiftClose
          : keepDaily,
    );

    return BackupResult(
      fileName: fileName,
      primaryPath: primaryPath,
      secondaryPath: secondaryPath,
      sha256: digest,
      sizeBytes: bytes.length,
      status: status,
      attachmentsBackupDir: attachmentsBackupDir,
    );
  }

  static Future<void> copyDirectoryRecursive(
    Directory src,
    Directory dst,
  ) =>
      _copyDirectoryRecursive(src, dst);

  static Future<void> _copyDirectoryRecursive(
    Directory src,
    Directory dst,
  ) async {
    if (!await dst.exists()) {
      await dst.create(recursive: true);
    }
    await for (final entity in src.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is Directory) {
        await _copyDirectoryRecursive(entity, Directory(p.join(dst.path, name)));
      } else if (entity is File) {
        await entity.copy(p.join(dst.path, name));
      }
    }
  }

  Future<List<BackupHistoryData>> getBackupHistory() {
    return (_db.select(_db.backupHistory)
          ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
        .get();
  }

  Future<void> _pruneOldBackups({
    required BackupTriggerType trigger,
    required int keepCount,
  }) async {
    final rows = await (_db.select(_db.backupHistory)
          ..where((b) => b.triggerType.equals(trigger.dbValue))
          ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
        .get();

    if (rows.length <= keepCount) return;

    for (final old in rows.skip(keepCount)) {
      await _deleteBackupArtifacts(old.primaryPath);
      if (old.secondaryPath != null) {
        await _deleteBackupArtifacts(old.secondaryPath!);
      }
    }
  }

  Future<void> _deleteBackupArtifacts(String dbPath) async {
    for (final suffix in const ['', '.sha256', '.keystore.json']) {
      final f = File('$dbPath$suffix');
      if (await f.exists()) await f.delete();
    }
    final attDir = Directory('$dbPath.attachments');
    if (await attDir.exists()) {
      await attDir.delete(recursive: true);
    }
  }

  void startScheduledBackups({
    required int intervalHours,
    required String primaryDirPath,
    String? secondaryDirPath,
    String? keystorePath,
    String? attachmentsDirPath,
  }) {
    _scheduledTimer?.cancel();
    if (intervalHours <= 0) return;
    _scheduledTimer = Timer.periodic(
      Duration(hours: intervalHours),
      (_) => createHotBackup(
        primaryDirPath: primaryDirPath,
        secondaryDirPath: secondaryDirPath,
        keystorePath: keystorePath,
        attachmentsDirPath: attachmentsDirPath,
        trigger: BackupTriggerType.scheduled,
      ),
    );
  }

  void stopScheduledBackups() {
    _scheduledTimer?.cancel();
    _scheduledTimer = null;
  }
}
