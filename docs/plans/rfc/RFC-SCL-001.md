# RFC-SCL-001 — Local Drift Schema (34 Tables) & Integer-Piastre Money Engine

- **Status:** APPROVED (2026-12-03)
- **Scope:** `SClinic/sclinic_app/lib/data/local/**`, `lib/domain/enums/sclinic_enums.dart`, `lib/domain/services/{fee_calculator,doctor_commission_engine}.dart`

## 1. Syncable Row Contract & SBS Enum Parity
- Every syncable table includes `uuid` (`TextColumn`, unique UUIDv4), `remoteId` (`IntColumn.nullable()`), `isSynced` (`BoolColumn.withDefault(false)`), `updatedAt` (`DateTimeColumn`), and `deletedAt` (`DateTimeColumn.nullable()`).
- All enum `.value` strings match `SBusinessSuite/backend/app/Domain/Medical/Enums/*.php` verbatim (`enum_parity_test.dart` asserts exact equality).

## 2. 34 Tables across 5 Domains
- **Domain A (Clinic Setup — 7):** `ClinicSettings`, `Providers`, `Chairs`, `Services`, `ProviderSchedules`, `ScheduleExceptions`, `Users`
- **Domain B (Booking & Queue — 4):** `Appointments`, `AppointmentReminders`, `Visits`, `Recalls`
- **Domain C (Patients & Dental Clinical — 11):** `Patients`, `PatientContacts`, `MedicalHistories`, `ToothRecords`, `TreatmentPlans`, `TreatmentLines`, `ProgressNotes`, `Prescriptions`, `PrescriptionItems`, `Consents`, `ClinicalAttachments`
- **Domain D (Treasury & Consumables — 6):** `Cashboxes`, `Shifts`, `ClinicTransactions`, `DoctorSettlements`, `ConsumableItems`, `ConsumableIssues`
- **Domain E (Sync, LAN, Backups & Audit — 6):** `SyncQueue`, `SyncState`, `AuditLogs`, `LanSyncEvents`, `LanPairedNodes`, `BackupHistory`

## 3. Money & Doctor Commission Engine
- All monetary values stored as integer piastres (`*_minor`). Clinic service & plan fees must be multiples of 100 minor (`feeMinor % 100 == 0`) so SBS whole-pound clinical tables (`medical_services.default_fee`, `medical_treatment_lines.unit_fee`) experience zero truncation drift.
- `DoctorCommissionEngine` supports:
  - `percentage` (basis points `0..10000`, e.g., `4000` = 40% to doctor)
  - `fixed_per_procedure` (fixed piastres per procedure/line)
  - `percentage_after_lab_fee` (`net - labFeeMinor` split by basis points)
  - Discount bearers: `pro_rata`, `clinic_only`, `doctor_only`.
  - Invariant: `clinicShareMinor + doctorShareMinor + externalLabDeduction == netAmountMinor` (no piastre ever lost).
