# SClinic — Dental Clinic & Booking ERP: Master Technical Specification

> **Document Status:** APPROVED · **Version:** 1.0.0 · **Date:** 2026-12-03
> **Application Path:** `e:\OProjects2026\SClinic\sclinic_app` (Flutter 3.44 / Dart / Drift + SQLCipher)
> **Cloud Counterpart (Deferred Phase 8):** `e:\OProjects2026\SBusinessSuite` (`SBS` Unified Edge Gateway `/api/v1/edge/*`, `app_type = 'sclinic'`) + `AnswerMachine` (`/api/integration/notify`)
> **Related RFCs:** `RFC-SCL-001` through `RFC-SCL-008` (`SClinic/docs/plans/rfc/`)
> **Execution Plan:** `SClinic/docs/plans/master-plan.md` & `Notes/Tasks/SCLINIC/plan.md`

---

## 1. Executive Overview & Philosophy

**SClinic** is a standalone, **100% offline-first** Dental Clinic & Booking Management ERP (Windows Desktop + Android Tablet) modeled after the architectural and security paradigm of **SAcademy**, while mirroring the domain models, enums, and state machines of **SBS Medical / Dental / Booking** (`medical.sql`, `medical_dental.sql`, `booking.sql`):

- **Booking & Queue Core:** Multi-doctor / multi-chair calendars, automatic slot generation respecting schedules and exceptions, strict conflict guards (provider, chair, patient), walk-in queue numbers, check-in workflows, 6-month recalls, and **AnswerMachine** automated WhatsApp/Telegram appointment reminders.
- **Dental Clinical Core:** Patient registry with duplicate phone/national-ID checks, medical history with high-visibility clinical red alerts (anticoagulants, allergies, HbA1c, pregnancy, ASA ≥ III), interactive FDI 4-quadrant odontogram (permanent 32 / primary 20 / mixed dentition, 5 surfaces), treatment plan builder with signed revisioning, SOAP progress notes (immutable once signed), dental drug prescriptions, digital-signature informed consents, and local SHA-256 clinical attachments (X-rays/photos).
- **Financial & Operational Core:** Integer-piastre (`*_minor`) ledger, whole-pound service fee validation for SBS parity, doctor commission splits (`percentage`, `fixed_per_procedure`, `percentage_after_lab_fee`) with discount bearer attribution (`pro_rata`, `clinic_only`, `doctor_only`), multi-cashier 1-to-1 cashboxes with Blind Z-Report shift closings, doctor settlements, lab fees & consumables, thermal + PDF printing (invoices, Rx, treatment plan quotes, appointment cards, patient statements).
- **Endurance, Security & Future Sync:** SQLCipher + DPAPI key vault + monotonic clock guard + hybrid licensing (`sclinic`), hot `VACUUM INTO` backups (DB + attachments), LAN master/client multi-PC sync (`8585/8586`), R2 in-app updates, and `packages/sbs_edge_sync` implementing the frozen `app_type = 'sclinic'` contract ready for Phase 8 SBS connection.

---

## 2. Locked Architectural Decision Records (`ADR-SCL-01 .. ADR-SCL-12`)

| ID | Decision | Rule |
|---|---|---|
| **ADR-SCL-01** | **Syncable Row Contract** | Every syncable row has `uuid` (TEXT UNIQUE), `remoteId` (INT NULL), `isSynced` (BOOL), `updatedAt`, `deletedAt` (soft delete only for GAHAR medico-legal retention). |
| **ADR-SCL-02** | **SBS Enum Byte-Parity** | All enum `.value` strings match `SBusinessSuite/backend/app/Domain/Medical/Enums/*.php` verbatim (`AppointmentStatus`, `VisitStatus`, `VisitType`, `ToothStatus`, `TreatmentPlanStatus`, `TreatmentLineStatus`, `PatientSource`, dental `DentalSpecialty`, `Gender`, `BloodType`, `FundingType`, `SmokerStatus`, `DiabetesStatus`, `AsaStatus`). |
| **ADR-SCL-03** | **Minor-Unit Money + Whole-Pound Parity** | All local money values stored as integer piastres (`*_minor`, `100 = 1.00 EGP`). Because SBS `medical_services.default_fee` and `medical_treatment_lines.unit_fee` store whole pounds, clinic service & plan fees are validated as multiples of 100 minor (`feeMinor % 100 == 0`). |
| **ADR-SCL-04** | **FDI Odontogram** | FDI numbering: permanent `11–48`, primary `51–85`. `surfacesJson`: `{"m":"sound","o":"carious","d":"sound","b":"sound","l":"sound"}`. `toothUniversalKey`: `"36"` or `"36MO"`. |
| **ADR-SCL-05** | **Single-DB Atomic Outbox** | Every domain write + `SyncQueue` insert executes inside the same Drift `transaction(() async { ... })` via `OutboxEnqueuer`. |
| **ADR-SCL-06** | **Booking Conflict Guard** | Zero overlapping active appointments (`scheduled, confirmed, checked_in, in_progress`) per provider, per chair, and per patient, plus working schedule/exception checks. |
| **ADR-SCL-07** | **Appointment State Machine & Queue** | `scheduled → confirmed → checked_in → in_progress → completed` (+ `cancelled`/`no_show`). Check-in creates a `Visits` row with sequential daily `queueNumber`. |
| **ADR-SCL-08** | **Plan Revisioning & Signed Note Lock** | Editing an approved/active `TreatmentPlan` creates `revision + 1` preserving old revision. Signed `ProgressNote` (`isSigned == true`) is immutable. |
| **ADR-SCL-09** | **Collection-Time Doctor Split** | Payments split at collection into `clinicShareMinor` (`primary_share_minor`) and `doctorShareMinor` (`counterparty_share_minor`), optionally deducting lab fee first. |
| **ADR-SCL-10** | **Post-Sync Immutability** | Synced financial rows (`isSynced == true`) can only be voided (reversal event). Synced clinical rows create new upsert events on amendment. |
| **ADR-SCL-11** | **Coexistent Product Identity** | Product key `sclinic` everywhere: `%LOCALAPPDATA%/SClinic/sclinic.db`, `SuezatCore/sclinic.lic`, channel `com.suezat.sclinic/native_security`, registry `Software\Suezat\SClinic\State`, DPAPI `SClinicVault`. |
| **ADR-SCL-12** | **AnswerMachine Reminders & Recalls** | Transactional notify contract (`POST /api/integration/notify`, `module: "medical"`) dispatched via Mode A (SBS Edge `clinic.reminder_dispatch` + `answer_machine` bootstrap scope), Mode B (optional direct AnswerMachine relay configured in secure storage), or Mode C (offline queue + copy fallback). |

---

## 3. Local Drift Database Schema (34 Tables across 5 Domains)

- **Domain A — Clinic Setup (7):** `ClinicSettings`, `Providers`, `Chairs`, `Services`, `ProviderSchedules`, `ScheduleExceptions`, `Users`
- **Domain B — Booking & Queue (4):** `Appointments`, `AppointmentReminders`, `Visits`, `Recalls`
- **Domain C — Patients & Dental Clinical (11):** `Patients`, `PatientContacts`, `MedicalHistories`, `ToothRecords`, `TreatmentPlans`, `TreatmentLines`, `ProgressNotes`, `Prescriptions`, `PrescriptionItems`, `Consents`, `ClinicalAttachments`
- **Domain D — Treasury, Settlements & Consumables (6):** `Cashboxes`, `Shifts`, `ClinicTransactions`, `DoctorSettlements`, `ConsumableItems`, `ConsumableIssues`
- **Domain E — Sync, LAN, Backups & Audit (6):** `SyncQueue`, `SyncState`, `AuditLogs`, `LanSyncEvents`, `LanPairedNodes`, `BackupHistory`
