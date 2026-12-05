# RFC-SCL-007 — Standalone Endurance, Hot Backup/Restore, LAN Multi-PC Sync & Updates

- **Status:** APPROVED (2026-12-03)
- **Scope:** `database.dart`, `backup_service.dart`, `restore_database_usecase.dart`, `lan_sync_*`, `app_update_service.dart`, `year_end_archive_service.dart`

## 1. SQLite WAL 10-Year Endurance
- Pragmas on open: `journal_mode = WAL`, `synchronous = NORMAL`, `temp_store = MEMORY`, `mmap_size = 268435456`, `cache_size = -64000`, `busy_timeout = 5000`, `foreign_keys = ON`.
- Unlinked Outbox Guard: skips cloud `sync_queue` bloat when not cloud-linked (unless explicit AnswerMachine direct mode is used).

## 2. Hot Non-Blocking Backups (`VACUUM INTO`) & Attachments
- `BackupService` runs `VACUUM INTO` to create consistent snapshots without blocking reception/doctor reads, computes SHA-256, copies to secondary USB/external path if configured, and archives `ClinicalAttachments` alongside the database snapshot.
- `RestoreDatabaseUseCase` verifies SHA-256 and `PRAGMA integrity_check` before swapping DB & restoring attachments.

## 3. LAN Multi-PC Sync (`8585` HTTP/WS + `8586` UDP Beacon)
- Embedded Master Hub + Client architecture allowing Reception PC, Doctor PCs, and Android Chairside Tablets on the same clinic LAN to synchronize appointments, waiting queue, patients, tooth chart, plans, and transactions in `<100ms` with zero SBS dependency.

## 4. R2 In-App Updates (`sclinic`)
- Reads `SCLINIC_UPDATE_MANIFEST_URL` (default `https://downloads.suezat.com/apps/sclinic/windows/latest.json`), verifies installer SHA-256 in background, and applies on relaunch before opening SQLCipher.
