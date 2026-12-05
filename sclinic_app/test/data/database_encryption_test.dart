import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/security/database_key_vault.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';
import 'package:sclinic_app/core/services/backup_service.dart';
import 'package:sclinic_app/core/services/year_end_archive_service.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_encryption_migrator.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/usecases/restore_database_usecase.dart';
import 'package:sqlite3/sqlite3.dart' as sq;

void main() {
  test('Real SQLCipher 4 encrypts DB, migrates plaintext DB, and encrypts backups & archives', () async {
    final tempDir = await Directory.systemTemp.createTemp('sclinic_sqlcipher_test_');
    try {
      final dbPath = p.join(tempDir.path, 'sclinic.db');
      final dbFile = File(dbPath);

      // 1. Create a legacy plaintext SQLite database with seeded records
      final plainDb = AppDatabase.forTesting(NativeDatabase(dbFile));
      await DatabaseSeeder(plainDb).seedIfEmpty();
      await plainDb.close();
      expect(DatabaseEncryptionMigrator.isPlaintextSqlite(dbFile), isTrue);

      // 2. Initialize DEK Vault and migrate plaintext -> SQLCipher 4
      final bridge = InMemoryNativeSecurityBridge();
      final hwSvc = HardwareFingerprintService(bridge: bridge);
      final vault = DatabaseKeyVault(
        bridge: bridge,
        fingerprintService: hwSvc,
        pbkdf2Iterations: 1000,
      );
      final hw = await hwSvc.collect();
      final init = await vault.initializeNewVault(
        dataDirPath: tempDir.path,
        hw: hw,
      );

      final migrated = await const DatabaseEncryptionMigrator().migrateIfPlaintext(
        dbFile: dbFile,
        dekHex: init.dekHex,
      );
      expect(migrated, isTrue);
      expect(DatabaseEncryptionMigrator.isPlaintextSqlite(dbFile), isFalse);

      // 3. Opening encrypted DB WITHOUT key must fail
      final unkeyed = sq.sqlite3.open(dbPath, mode: sq.OpenMode.readOnly);
      expect(
        () => unkeyed.select('SELECT count(*) FROM users;'),
        throwsA(isA<sq.SqliteException>()),
      );
      unkeyed.close();

      // 4. Opening encrypted DB WITH DEK succeeds and confirms SQLCipher version
      final encAppDb = AppDatabase.forTesting(
        NativeDatabase(
          dbFile,
          setup: (rawDb) {
            final ver = rawDb.select('PRAGMA cipher_version;');
            expect(ver, isNotEmpty);
            rawDb.execute("PRAGMA key = \"x'${init.dekHex}'\";");
            rawDb.execute('PRAGMA cipher_compatibility = 4;');
          },
        ),
      );

      final users = await encAppDb.select(encAppDb.users).get();
      expect(users.map((u) => u.username), containsAll(['admin', 'reception1']));

      // 5. Encrypted hot backup + external Recovery Key restore validation
      final backupService = BackupService(encAppDb);
      final backupDir = p.join(tempDir.path, 'backups');
      final backupRes = await backupService.createHotBackup(
        primaryDirPath: backupDir,
        keystorePath: vault.keystoreFileIn(tempDir.path).path,
      );
      expect(File('${backupRes.primaryPath}.keystore.json').existsSync(), isTrue);
      expect(
        DatabaseEncryptionMigrator.isPlaintextSqlite(File(backupRes.primaryPath)),
        isFalse,
      );

      final ownerId = users.firstWhere((u) => u.username == 'admin').id;
      final restoreUc = RestoreDatabaseUseCase(
        db: encAppDb,
        backupService: backupService,
        auditLogger: AuditLogger(encAppDb),
      );

      // Restoring on a simulated new machine (different activeDekHex) works ONLY with Recovery Key
      final safetyDir = p.join(tempDir.path, 'safety');
      await expectLater(
        () => restoreUc.validateAndRestore(
          actorUserId: ownerId,
          candidatePath: backupRes.primaryPath,
          safetyBackupDirPath: safetyDir,
          activeDekHex: '00' * 32,
        ),
        throwsA(isA<CorruptBackupException>()),
      );

      final safety = await restoreUc.validateAndRestore(
        actorUserId: ownerId,
        candidatePath: backupRes.primaryPath,
        safetyBackupDirPath: safetyDir,
        activeDekHex: '00' * 32,
        recoveryKey: init.recoveryKey,
        keyVault: vault,
      );
      expect(File(safety.primaryPath).existsSync(), isTrue);

      // 6. Year-end archive is also encrypted
      final archiveDir = p.join(tempDir.path, 'archives');
      final archiveRes = await YearEndArchiveService(encAppDb).archiveBeforeDate(
        cutoffDate: DateTime.now().add(const Duration(days: 1)),
        archiveDirPath: archiveDir,
        encryptionKeyHex: init.dekHex,
      );
      expect(
        DatabaseEncryptionMigrator.isPlaintextSqlite(File(archiveRes.archivePath)),
        isFalse,
      );

      await encAppDb.close();
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // Windows SQLite WAL file handle release can lag by a few ms.
      }
    }
  });
}

