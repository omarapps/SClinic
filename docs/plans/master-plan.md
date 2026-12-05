# SClinic — Master Execution Plan & Multi-Agent Guide

> **Master Spec:** `SClinic/docs/plans/2026-12-03-sclinic-spec.md`
> **RFC Suite:** `SClinic/docs/plans/rfc/RFC-SCL-001..008.md`
> **Granular Task Checklist:** `Notes/Tasks/SCLINIC/plan.md` (`SCL-T00` .. `SCL-T40`)
> **Concurrency Board:** `Notes/Tasks/SCLINIC/board.md`

---

## 1. Phases Overview

| Phase | Scope | Tasks | Status |
|---|---|---|---|
| **Phase 0** | Docs, Specs, RFCs 001..008, Board & Workspace Registration | `SCL-T00` | Active |
| **Phase 1** | Foundation, Native Bridges, 34-Table Drift Schema, Enums & Money Engine | `SCL-T01 .. SCL-T05` | Active |
| **Phase 2 ⭐** | Booking Engine, Calendar (Doctor/Chair), Queue, AnswerMachine Reminders & Recalls | `SCL-T06 .. SCL-T10` | Active |
| **Phase 3 ⭐** | Patients, Medical Alerts, FDI Odontogram, Plans, SOAP Notes, Rx, Consents, X-Rays | `SCL-T11 .. SCL-T15` | Active |
| **Phase 4** | Cashier Billing, Multi-Cashier Blind Z-Report Shifts, Doctor Settlements, Thermal/PDF Printing | `SCL-T16 .. SCL-T20` | Active |
| **Phase 5** | Hybrid Licensing, SQLCipher Migration, RBAC Guards, AppShell, Dashboard & Reports | `SCL-T21 .. SCL-T25` | Active |
| **Phase 6** | Edge Sync Layer (`packages/sbs_edge_sync`, `app_type='sclinic'`, 15 events, 11 scopes, conflict UI) | `SCL-T26 .. SCL-T30` | Active |
| **Phase 7** | Hot Backup/Restore + Attachments, LAN Multi-PC Sync (`8585/8586`), In-App Updates, Release & E2E | `SCL-T31 .. SCL-T35` | Active |
| **Phase 8 ⏸** | SBS `SClinicEdgeDriver`, `edge_entity_links`, `licensing/{product}`, `sclinic.*` permissions | `SCL-T36 .. SCL-T40` | **DEFERRED** |

## 2. Mandatory Verification Gates

1. `cd e:\OProjects2026\SClinic\sclinic_app; dart run build_runner build --delete-conflicting-outputs` → exit `0`
2. `flutter analyze` → `No issues found!`
3. `flutter test` → 100% pass (including `enum_parity_test.dart`, `sclinic_edge_integration_test.dart`, `full_clinic_workflows_e2e_test.dart`)
4. `flutter build windows --release` → clean Windows binary
5. `flutter build apk --release` → clean Android APK (if Android SDK configured on host)
