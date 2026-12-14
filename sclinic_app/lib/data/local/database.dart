import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/app_storage_dir.dart';
import 'daos/booking_dao.dart';
import 'daos/clinic_setup_dao.dart';
import 'daos/clinical_dao.dart';
import 'daos/hospital_dao.dart';
import 'daos/sync_dao.dart';
import 'daos/treasury_dao.dart';
import 'tables/booking_tables.dart';
import 'tables/clinic_setup_tables.dart';
import 'tables/clinical_tables.dart';
import 'tables/hospital_tables.dart';
import 'tables/sync_audit_tables.dart';
import 'tables/treasury_tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    // Domain A: Clinic Setup & Staff (7)
    ClinicSettings,
    Providers,
    Chairs,
    Services,
    ProviderSchedules,
    ScheduleExceptions,
    Users,
    // Domain B: Booking, Queue, Reminders & Recalls (4)
    Appointments,
    AppointmentReminders,
    Visits,
    Recalls,
    // Domain C: Patients & Dental Clinical Workspace (11)
    Patients,
    PatientContacts,
    MedicalHistories,
    ToothRecords,
    TreatmentPlans,
    TreatmentLines,
    ProgressNotes,
    Prescriptions,
    PrescriptionItems,
    Consents,
    ClinicalAttachments,
    // Domain D: Treasury, Shifts, Settlements & Consumables (6)
    Cashboxes,
    Shifts,
    ClinicTransactions,
    DoctorSettlements,
    ConsumableItems,
    ConsumableIssues,
    // Domain E: Sync, LAN, Backups & Audit (6)
    SyncQueue,
    SyncState,
    AuditLogs,
    LanSyncEvents,
    LanPairedNodes,
    BackupHistory,
    // Domain F: Hospital HIS Spine, Multi-Specialty & Sub-Modules (6)
    PatientVitals,
    SpecialtyEncounters,
    ClinicalOrders,
    HospitalWards,
    HospitalAdmissions,
    EmergencyVisits,
  ],
  daos: [
    ClinicSetupDao,
    BookingDao,
    ClinicalDao,
    TreasuryDao,
    SyncDao,
    HospitalDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase({String? encryptionKeyHex})
      : super(_openConnection(encryptionKeyHex));

  AppDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.addColumn(users, users.allowedSpecialtiesJson);
            await m.addColumn(users, users.allowedSubmodulesJson);
            await m.createTable(patientVitals);
            await m.createTable(specialtyEncounters);
            await m.createTable(clinicalOrders);
            await m.createTable(hospitalWards);
            await m.createTable(hospitalAdmissions);
            await m.createTable(emergencyVisits);
          }
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

LazyDatabase _openConnection(String? encryptionKeyHex) {
  return LazyDatabase(() async {
    final dbDir = await resolveWritableAppDir('SClinic');
    final file = File(p.join(dbDir.path, 'sclinic.db'));

    return NativeDatabase.createInBackground(
      file,
      setup: (rawDb) {
        if (encryptionKeyHex == null || encryptionKeyHex.trim().isEmpty) {
          throw StateError(
            'SQLCipher encryptionKeyHex is required to open SClinic database.',
          );
        }
        final verRows = rawDb.select('PRAGMA cipher_version;');
        if (verRows.isEmpty ||
            (verRows.first.values.first?.toString().isEmpty ?? true)) {
          throw StateError(
            'SQLCipher is required to open SClinic database, but PRAGMA cipher_version returned empty.',
          );
        }
        rawDb.execute("PRAGMA key = \"x'$encryptionKeyHex'\";");
        rawDb.execute('PRAGMA cipher_compatibility = 4;');
        rawDb.select('SELECT count(*) FROM sqlite_master;');

        // SQLite WAL 10-year endurance & concurrency pragmas
        rawDb.execute('PRAGMA journal_mode = WAL;');
        rawDb.execute('PRAGMA synchronous = NORMAL;');
        rawDb.execute('PRAGMA temp_store = MEMORY;');
        rawDb.execute('PRAGMA mmap_size = 268435456;'); // 256 MB
        rawDb.execute('PRAGMA cache_size = -64000;'); // 64 MB page cache
        rawDb.execute('PRAGMA busy_timeout = 5000;');
        rawDb.execute('PRAGMA foreign_keys = ON;');
      },
    );
  });
}
