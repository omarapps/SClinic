import 'dart:io';

import 'package:sqlite3/sqlite3.dart' as sq;

/// Migrates an existing unencrypted `sclinic.db` file into a SQLCipher 4
/// AES-256 encrypted database without data loss (`RFC-SAC-008` §3.2).
class DatabaseEncryptionMigrator {
  const DatabaseEncryptionMigrator();

  static const List<int> _sqliteHeader = [
    0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66, // "SQLite f"
    0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00, // "ormat 3\0"
  ];

  /// Returns `true` when [file] starts with the unencrypted SQLite3 magic header.
  static bool isPlaintextSqlite(File file) {
    if (!file.existsSync() || file.lengthSync() < 16) {
      return false;
    }
    final raf = file.openSync(mode: FileMode.read);
    try {
      final header = raf.readSync(16);
      if (header.length < 16) return false;
      for (var i = 0; i < 16; i++) {
        if (header[i] != _sqliteHeader[i]) return false;
      }
      return true;
    } finally {
      raf.closeSync();
    }
  }

  /// If [dbFile] is plaintext SQLite, atomically exports all tables/indexes/triggers
  /// via `sqlcipher_export` into a SQLCipher 4 database keyed by [dekHex].
  Future<bool> migrateIfPlaintext({
    required File dbFile,
    required String dekHex,
  }) async {
    if (!isPlaintextSqlite(dbFile)) {
      return false;
    }

    final encFile = File('${dbFile.path}.enc_migrating');
    final preBakFile = File('${dbFile.path}.pre_encrypt.bak');
    if (await encFile.exists()) {
      await encFile.delete();
    }

    // 1. Keep safety copy while converting; removed after verified swap.
    await dbFile.copy(preBakFile.path);

    // 2. Fold any pending WAL pages into plaintext DB before export & verify SQLCipher.
    var sourceUserVersion = 0;
    final plainDb = sq.sqlite3.open(dbFile.path);
    try {
      final verRows = plainDb.select('PRAGMA cipher_version;');
      if (verRows.isEmpty ||
          (verRows.first.values.first?.toString().isEmpty ?? true)) {
        throw StateError(
          'SQLCipher binary is not loaded (PRAGMA cipher_version empty).',
        );
      }

      final uvRows = plainDb.select('PRAGMA user_version;');
      if (uvRows.isNotEmpty) {
        final rawUv = uvRows.first.values.first;
        if (rawUv is int) {
          sourceUserVersion = rawUv;
        }
      }

      plainDb.execute('PRAGMA wal_checkpoint(TRUNCATE);');
      final escapedEnc = encFile.path.replaceAll("'", "''");
      plainDb.execute(
        "ATTACH DATABASE '$escapedEnc' AS encrypted KEY \"x'$dekHex'\";",
      );
      plainDb.execute("SELECT sqlcipher_export('encrypted');");
      plainDb.execute('DETACH DATABASE encrypted;');
    } finally {
      plainDb.close();
    }

    // 3. Preserve PRAGMA user_version (sqlcipher_export resets it to 0) & verify integrity.
    final verifyDb = sq.sqlite3.open(encFile.path);
    try {
      verifyDb.execute("PRAGMA key = \"x'$dekHex'\";");
      verifyDb.execute('PRAGMA cipher_compatibility = 4;');
      if (sourceUserVersion > 0) {
        verifyDb.execute('PRAGMA user_version = $sourceUserVersion;');
      }
      final check = verifyDb.select('PRAGMA integrity_check;');
      final status = check.isNotEmpty
          ? check.first.values.first?.toString().toLowerCase()
          : '';
      if (status != 'ok') {
        throw StateError('Encrypted DB migration integrity check failed: $status');
      }
    } finally {
      verifyDb.close();
    }

    // 4. Remove plaintext WAL/SHM sidecars & atomically replace live DB.
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${dbFile.path}$suffix');
      if (await sidecar.exists()) {
        await sidecar.delete();
      }
    }
    await dbFile.delete();
    await encFile.rename(dbFile.path);
    if (await preBakFile.exists()) {
      await preBakFile.delete();
    }
    return true;
  }
}

