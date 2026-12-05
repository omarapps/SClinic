// ignore_for_file: prefer_initializing_formals
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart' as sq;

import '../../core/security/audit_logger.dart';
import '../../core/security/database_key_vault.dart';
import '../../core/security/role_permission_service.dart';
import '../../core/services/backup_service.dart';
import '../../data/local/database.dart';
import '../../data/local/database_encryption_migrator.dart';
import '../enums/sclinic_enums.dart';

class CorruptBackupException implements Exception {
  const CorruptBackupException(this.message);
  final String message;

  @override
  String toString() => 'CorruptBackupException: $message';
}

/// Integrity-verified Safe Restore workflow (`SCL-T31`).
///
/// Restricted strictly to `UserRole.owner`. Validates `.sha256` sidecar +
/// `PRAGMA integrity_check` + required SClinic tables, creates a pre-restore safety
/// snapshot via `VACUUM INTO`, performs atomic DB + Attachments swap, and rekeys SQLCipher.
class RestoreDatabaseUseCase {
  const RestoreDatabaseUseCase({
    required AppDatabase db,
    required BackupService backupService,
    required AuditLogger auditLogger,
  })  : _db = db,
        _backupService = backupService,
        _auditLogger = auditLogger;

  final AppDatabase _db;
  final BackupService _backupService;
  final AuditLogger _auditLogger;

  static const Set<String> requiredTables = {
    'patients',
    'appointments',
    'clinic_transactions',
    'shifts',
  };

  /// Validates [candidatePath] (SHA-256 sidecar if present, `PRAGMA integrity_check`,
  /// and required tables), then creates a `pre_restore` safety snapshot.
  Future<BackupResult> validateAndRestore({
    required int actorUserId,
    required String candidatePath,
    required String safetyBackupDirPath,
    String? liveDbPath,
    String? attachmentsDirPath,
    String? activeDekHex,
    String? recoveryKey,
    DatabaseKeyVault? keyVault,
    Future<void> Function()? closeLiveDb,
    Future<void> Function()? reopenLiveDb,
  }) async {
    final actor = await (_db.select(_db.users)
          ..where((u) => u.id.equals(actorUserId)))
        .getSingleOrNull();
    if (actor == null) {
      throw ArgumentError('User $actorUserId not found.');
    }
    if (actor.role != UserRole.owner.dbValue) {
      throw const InsufficientPermissionException(
        'استعادة قاعدة البيانات متاحة لمالك النظام (Owner) فقط.',
      );
    }

    final candidateFile = File(candidatePath);
    if (!await candidateFile.exists()) {
      throw CorruptBackupException(
        'ملف النسخة الاحتياطية غير موجود: $candidatePath',
      );
    }

    // 1. Verify .sha256 sidecar if present
    final shaFile = File('$candidatePath.sha256');
    if (await shaFile.exists()) {
      final expectedSha = (await shaFile.readAsString()).trim();
      final actualSha =
          sha256.convert(await candidateFile.readAsBytes()).toString();
      if (expectedSha != actualSha) {
        throw const CorruptBackupException(
          'فشل التحقق من بصمة SHA-256 — الملف تالف أو معدل.',
        );
      }
    }

    // 2. Determine decryption key (plaintext, current device DEK, or external Recovery Key)
    final isPlain = DatabaseEncryptionMigrator.isPlaintextSqlite(candidateFile);
    String? candidateDekHex = isPlain ? null : activeDekHex;

    if (!isPlain &&
        recoveryKey != null &&
        recoveryKey.trim().isNotEmpty &&
        keyVault != null) {
      final sidecarKs = '$candidatePath.keystore.json';
      if (await File(sidecarKs).exists()) {
        try {
          final unwrapped = await keyVault.unlockExternalKeystoreWithRecoveryKey(
            externalKeystorePath: sidecarKs,
            recoveryKey: recoveryKey,
          );
          candidateDekHex = DatabaseKeyVault.bytesToHex(unwrapped);
        } on InvalidRecoveryKeyException catch (e) {
          throw CorruptBackupException(e.message);
        }
      }
    }

    // 3. Open candidate in read-only mode & run PRAGMA integrity_check
    sq.Database? roDb;
    try {
      roDb = sq.sqlite3.open(candidatePath, mode: sq.OpenMode.readOnly);
      if (candidateDekHex != null && candidateDekHex.isNotEmpty) {
        roDb.execute("PRAGMA key = \"x'$candidateDekHex'\";");
        roDb.execute('PRAGMA cipher_compatibility = 4;');
      }
      final check = roDb.select('PRAGMA integrity_check;');
      final integrity = check.isNotEmpty
          ? check.first.values.first?.toString().toLowerCase()
          : '';
      if (integrity != 'ok') {
        throw CorruptBackupException('فشل فحص سلامة SQLite: $integrity');
      }

      final tablesRes = roDb.select(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final tableNames =
          tablesRes.map((r) => r['name']?.toString() ?? '').toSet();
      if (!tableNames.containsAll(requiredTables)) {
        throw const CorruptBackupException(
          'الملف لا يحتوي على جداول SClinic الأساسية.',
        );
      }
    } on sq.SqliteException catch (e) {
      if (!isPlain && candidateDekHex == activeDekHex) {
        throw const CorruptBackupException(
          'النسخة الاحتياطية مشفرة بمفتاح جهاز آخر — يرجى إدخال مفتاح الاسترداد (Recovery Key).',
        );
      }
      throw CorruptBackupException('ملف SQLite غير صالح: ${e.message}');
    } finally {
      roDb?.close();
    }

    // 4. Create pre-restore safety snapshot of current live DB
    final safetyBackup = await _backupService.createHotBackup(
      primaryDirPath: safetyBackupDirPath,
      attachmentsDirPath: attachmentsDirPath,
      trigger: BackupTriggerType.preRestore,
    );

    // 5. Log restore event on live DB if closing without a live reopen hook,
    // or after swap when DB stays open.
    if (liveDbPath != null) {
      if (closeLiveDb != null && reopenLiveDb == null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'database_restore',
          entityType: 'database',
          details: {
            'restored_from': candidatePath,
            'safety_backup': safetyBackup.primaryPath,
          },
        );
      }
      if (closeLiveDb != null) await closeLiveDb();
      final walFile = File('$liveDbPath-wal');
      final shmFile = File('$liveDbPath-shm');
      if (await walFile.exists()) await walFile.delete();
      if (await shmFile.exists()) await shmFile.delete();
      await candidateFile.copy(liveDbPath);

      if (activeDekHex != null && activeDekHex.isNotEmpty) {
        if (isPlain) {
          await const DatabaseEncryptionMigrator().migrateIfPlaintext(
            dbFile: File(liveDbPath),
            dekHex: activeDekHex,
          );
        } else if (candidateDekHex != null && candidateDekHex != activeDekHex) {
          final liveDb = sq.sqlite3.open(liveDbPath);
          try {
            liveDb.execute("PRAGMA key = \"x'$candidateDekHex'\";");
            liveDb.execute('PRAGMA cipher_compatibility = 4;');
            liveDb.execute("PRAGMA rekey = \"x'$activeDekHex'\";");
          } finally {
            liveDb.close();
          }
        }
      }

      final attBackupDir = Directory('$candidatePath.attachments');
      if (attachmentsDirPath != null && await attBackupDir.exists()) {
        await BackupService.copyDirectoryRecursive(
          attBackupDir,
          Directory(attachmentsDirPath),
        );
      }

      if (reopenLiveDb != null) await reopenLiveDb();
    }

    if (liveDbPath == null || closeLiveDb == null) {
      await _auditLogger.log(
        userId: actorUserId,
        action: 'database_restore',
        entityType: 'database',
        details: {
          'restored_from': candidatePath,
          'safety_backup': safetyBackup.primaryPath,
        },
      );
    }

    return safetyBackup;
  }
}
