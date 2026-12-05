# RFC-SCL-005 — RBAC, Audit Trail, Local Security & Dashboard

- **Status:** APPROVED (2026-12-03)
- **Scope:** `role_permission_service.dart`, `audit_logger.dart`, `app_router.dart`, `app_shell.dart`, `dashboard_screen.dart`, `analytics_reports_screen.dart`

## 1. Clinic RBAC Matrix
- Roles: `owner`, `receptionist`, `doctor`, `assistant`, `cashier`, `accountant`.
- Boundaries enforced in both UI/router and domain use cases:
  - `receptionist`: booking, queue, patients, basic billing (if permitted) — **no SOAP notes / clinical charting**.
  - `doctor`: own calendar & queue, full clinical tabs (odontogram, plans, SOAP, Rx, consents, attachments) — **cannot alter shifts/cashboxes**.
  - `cashier`: shifts, payments, receipts, patient statement — **cannot edit clinical plans/notes**.
  - `accountant`: reports, settlements, expenses, Z-report review.
  - `owner`: full access.

## 2. Immutable Audit Trail
- All sensitive actions (login, booking cancel/reschedule, plan revision, note sign, payment/refund/void, shift close, doctor settlement, RBAC change) append to `AuditLogs`.
