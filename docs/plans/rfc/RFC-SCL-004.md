# RFC-SCL-004 — Multi-Cashier Shifts, Blind Z-Report, Doctor Settlements & Printing

- **Status:** APPROVED (2026-12-03)
- **Scope:** `treasury_dao.dart`, `open/close_shift_usecase.dart`, `record_payment_usecase.dart`, `settle_doctor_usecase.dart`, `void_transaction_usecase.dart`, `lib/core/printing/*`

## 1. Cashier & Shift Isolation
- 1-to-1 cashier-to-cashbox isolation. Recording `patient_payment`, `plan_deposit`, `debt_collection`, `refund`, `clinic_expense`, `lab_fee`, or `doctor_payout` requires an active `open` shift (`RequireOpenShiftGuard`).
- Blind Z-Report hides `expectedCashMinor` until cashier submits `countedCashMinor`, locking shift and recording `discrepancyMinor = counted - expected`.

## 2. Doctor Settlements
- Tracks accrued doctor shares from `ClinicTransactions` minus `DoctorSettlements` payouts (`accrued - settled = balance`).

## 3. Thermal & PDF Printing
- Ported `ThermalReceiptPrinter` (Arabic Canvas rasterizer + `esc_pos_utils_plus`) and `UniversalPrintService`.
- PDF generators: `clinic_invoice_pdf.dart`, `prescription_pdf.dart`, `treatment_plan_pdf.dart`, `appointment_card_pdf.dart`, `patient_statement_pdf.dart`.
