import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/security/role_permission_service.dart';
import 'package:sclinic_app/core/services/backup_service.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/usecases/restore_database_usecase.dart';

void main() {
  test('BackupService creates hot VACUUM INTO backup with SHA-256 + Attachments, dual-path, and owner-only RestoreDatabaseUseCase', () async {
    final tempDir = await Directory.systemTemp.createTemp('sclinic_backup_test_');
    final dbPath = p.join(tempDir.path, 'live.db');
    final db = AppDatabase.forTesting(NativeDatabase(File(dbPath)));
    try {
      await DatabaseSeeder(db).seedIfEmpty();
      final owner = (await db.treasuryDao.getUserByUsername('admin'))!;
      final rec = (await db.treasuryDao.getUserByUsername('reception1'))!;

      final primaryDir = p.join(tempDir.path, 'backups_primary');
      final secondaryDir = p.join(tempDir.path, 'backups_usb');
      final safetyDir = p.join(tempDir.path, 'backups_safety');
      final attachDir = Directory(p.join(tempDir.path, 'Attachments'))..createSync();
      final attFile = File(p.join(attachDir.path, 'consents', 'c1.png'))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3, 4]);

      final backupService = BackupService(db);
      final restoreUc = RestoreDatabaseUseCase(
        db: db,
        backupService: backupService,
        auditLogger: AuditLogger(db),
      );

      final res = await backupService.createHotBackup(
        primaryDirPath: primaryDir,
        secondaryDirPath: secondaryDir,
        attachmentsDirPath: attachDir.path,
        trigger: BackupTriggerType.manual,
        keepDaily: 2,
      );

      expect(res.status, equals('success'));
      expect(File(res.primaryPath).existsSync(), isTrue);
      expect(File('${res.primaryPath}.sha256').existsSync(), isTrue);
      expect(File(res.secondaryPath!).existsSync(), isTrue);
      expect(
        File(p.join('${res.primaryPath}.attachments', 'consents', 'c1.png')).existsSync(),
        isTrue,
      );

      // Non-owner CANNOT restore
      await expectLater(
        () => restoreUc.validateAndRestore(
          actorUserId: rec.id,
          candidatePath: res.primaryPath,
          safetyBackupDirPath: safetyDir,
        ),
        throwsA(isA<InsufficientPermissionException>()),
      );

      // Delete original attachment then restore -> attachment returns
      attFile.deleteSync();
      expect(attFile.existsSync(), isFalse);
      final safety = await restoreUc.validateAndRestore(
        actorUserId: owner.id,
        candidatePath: res.primaryPath,
        safetyBackupDirPath: safetyDir,
        liveDbPath: dbPath,
        attachmentsDirPath: attachDir.path,
        closeLiveDb: db.close,
      );
      expect(File(safety.primaryPath).existsSync(), isTrue);
      expect(attFile.existsSync(), isTrue);

      // Tampering .db file breaks SHA-256 verification
      await File(res.primaryPath).writeAsString('corrupted-bytes');
      final db2 = AppDatabase.forTesting(NativeDatabase.memory());
      await DatabaseSeeder(db2).seedIfEmpty();
      final owner2 = (await db2.treasuryDao.getUserByUsername('admin'))!;
      final restore2 = RestoreDatabaseUseCase(
        db: db2,
        backupService: BackupService(db2),
        auditLogger: AuditLogger(db2),
      );
      await expectLater(
        () => restore2.validateAndRestore(
          actorUserId: owner2.id,
          candidatePath: res.primaryPath,
          safetyBackupDirPath: safetyDir,
        ),
        throwsA(isA<CorruptBackupException>()),
      );
      await db2.close();
    } finally {
      try {
        await db.close();
      } catch (_) {}
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });
}
