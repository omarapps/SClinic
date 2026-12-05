# RFC-SCL-006 — Unified Edge Gateway Integration (`app_type = 'sclinic'`) & Deferred SBS Phase 8 Driver

- **Status:** APP-SIDE FROZEN & ACTIVE · SBS DRIVER DEFERRED (Phase 8)
- **Scope:** `packages/sbs_edge_sync`, `sclinic_edge_outbox_store.dart`, `sclinic_edge_sync_adapter.dart`, `outbox_enqueuer.dart`, and future `SBusinessSuite/backend/app/Application/Edge/Drivers/SClinicEdgeDriver.php`

## 1. Frozen Edge Contract (`/api/v1/edge/*`)
- `app_type = 'sclinic'`
- **Bootstrap Scopes:** `branch`, `providers`, `services`, `chairs`, `settings`, `cashboxes`, `expense_accounts`, `consumables`, `answer_machine`, `patients`, `appointments` (tombstones: `deleted_<scope>_ids`).
- **Event Types (`POST /api/v1/edge/sync/up`, `schema_version = 1`):**
  1. `clinic.patient_upsert`
  2. `clinic.medical_history_upsert`
  3. `clinic.appointment_upsert`
  4. `clinic.visit_upsert`
  5. `clinic.tooth_chart_upsert`
  6. `clinic.treatment_plan_upsert`
  7. `clinic.progress_note_signed`
  8. `clinic.prescription_issued`
  9. `clinic.consent_signed`
  10. `clinic.reminder_dispatch` (forwards to SBS `AnswerMachineClient::sendTransactionalNotify`, returns `dispatch_id`, `channel_id`)
  11. `clinic.payment` (`primary_share_minor`, `counterparty_share_minor`, `cashbox_id`, `shift_client_uuid`)
  12. `clinic.refund` (`parent_client_uuid`)
  13. `clinic.doctor_settlement`
  14. `clinic.expense` (`clinic_expense` | `lab_fee`, `expense_account_id`)
  15. `clinic.consumable_issue` (`items: [{remote_product_id, qty}]`, `visit_uuid`)
- **Shifts:** `shifts[]` bucket (`EdgeShiftClosingPayload`).
- **Voids:** `POST /api/v1/edge/events/{clientUuid}/void`.

## 2. Inbound Conflict Resolution (`SCL-T29`)
- Web/online `patients` & `appointments` downloaded via `bootstrap` overwrite/upsert when local row has `isSynced == true` (no local pending changes).
- If local row has unsynced edits (`isSynced == false`), local edits are preserved and `SyncState` / conflict flag marks `needsReview = true` for staff resolution.

## 3. Deferred Phase 8 (SBS Backend — NOT executed yet)
- Implement `SClinicEdgeDriver implements EdgeAppDriverInterface`:
  - `requiredModules`: `[ModuleName::Accounting, ModuleName::Medical]`
  - `optionalModules`: `[ModuleName::Booking, ModuleName::Store]`
- Tenant table `edge_entity_links(app_type, entity_type, entity_uuid, local_table, local_id)` (dual-track SQL per `sbs-tenant-migration`).
- Map `*_minor` fields via `intdiv($minor, 100)` for whole-pound clinical fee columns (`medical_services.default_fee`, `medical_treatment_plans`, `medical_treatment_lines`) and exact `bcdiv((string) $minor, '100', 4)` for `JournalEntry` accounting postings.
- Delegate clinical mutations to existing SBS Actions: `RegisterPatientAction`, `BookAppointmentAction`, `RescheduleAppointmentAction`, `CheckInVisitAction`, `TransitionVisitAction`, `ChartToothAction`, `CreateTreatmentPlanAction`, `CompleteTreatmentLineAction`, `UpsertMedicalHistoryAction`, `CreatePrescriptionAction`, `SignMedicalConsentAction`.
- Generalize `routes/central.php` `licensing/sacademy` → `licensing/{product}` (`sacademy|sclinic`).
