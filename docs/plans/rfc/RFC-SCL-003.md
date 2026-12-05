# RFC-SCL-003 — Dental Clinical Workspace, FDI Odontogram & Plan Revisions

- **Status:** APPROVED (2026-12-03)
- **Scope:** `clinical_dao.dart`, `odontogram_widget.dart`, `treatment_plan_builder`, `progress_note_screen.dart`, `prescription_screen.dart`, `consent_screen.dart`, `clinical_attachments`

## 1. Patient Registry & Medical Alerts
- Auto-generated code `PAT-000001`, Egyptian phone validation, duplicate phone/national ID warnings.
- Persistent red `MedicalAlertBanner` triggered whenever `onAnticoagulants == true`, `allergies` non-empty, `diabetesStatus != none` (or `lastHba1c >= 7.0`), `pregnancy == true`, or `asaStatus` in `{III, IV, V, VI}`.

## 2. FDI Odontogram (`CustomPainter`)
- 4-quadrant FDI notation: permanent `11–48`, primary `51–85`, mixed dentition toggle.
- Per-tooth 5-surface click regions (`m`, `o`/`i`, `d`, `b`, `l`) stored in `surfacesJson` + whole-tooth status (`sound | carious | restored | missing | extracted | implant | crown | bridge | root_canal`).

## 3. Treatment Plan Revisions & Clinical Immutability
- Plans start as `draft`; patient approval sets `status = 'active'` and `approvedAt`.
- Modifying lines/fees on an approved/active plan creates a new plan row with `revision = old.revision + 1` (preserving medico-legal history).
- Completing a line (`CompleteTreatmentLineUseCase`) binds `visitId`, sets `completedAt`, updates patient account balance, and triggers recalls when appropriate.
- Signed `ProgressNotes` (`isSigned == true`) cannot be edited. Signed `Consents` store PNG signature + SHA-256 hash.
