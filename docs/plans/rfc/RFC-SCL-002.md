# RFC-SCL-002 — Booking Engine, Multi-Doctor/Chair Calendar, Queue & AnswerMachine Reminders

- **Status:** APPROVED (2026-12-03)
- **Scope:** `booking_dao.dart`, `slot_generator_service.dart`, `appointment_conflict_engine.dart`, `answer_machine_reminder_service.dart`, `reminder_scheduler_service.dart`, `booking_calendar_screen.dart`, `waiting_queue_screen.dart`, `reminders_recalls_screen.dart`

## 1. Slot Generation & Conflict Guard
- `SlotGeneratorService` builds bookable intervals on `(date, providerId?, chairId?, serviceDurationMin, granularityMin=15, bufferMin=0)` by intersecting `ProviderSchedules` with `ScheduleExceptions` and subtracting active `Appointments` (`scheduled`, `confirmed`, `checked_in`, `in_progress`).
- `AppointmentConflictEngine` verifies zero overlap across **Provider**, **Chair**, and **Patient**, plus off-duty / inactive chair / outside schedule hours.

## 2. State Machine & Queue Numbering
- Identical to SBS `AppointmentStatusEnum`: `scheduled → confirmed → checked_in → in_progress → completed` (with `cancelled` requiring reason and `no_show` allowed prior to completion).
- Transition to `checked_in` (or walk-in check-in) creates a `Visits` row and assigns `MAX(queueNumber) + 1` for the local calendar day.

## 3. AnswerMachine Transactional Reminders & Recalls
- Uses AnswerMachine `/api/integration/notify` schema (`module: "medical"`, `channel_kind: "whatsapp"|"telegram"`, `template_code`, `recipient`, `text`, `metadata`).
- Modes: (A) SBS Edge outbox `clinic.reminder_dispatch`, (B) optional direct configurable AnswerMachine relay, (C) offline queue + manual copy fallback.
- Auto-schedules `appointment_confirmation`, `appointment_reminder_24h`, `appointment_reminder_2h` on booking; cancels stale pending reminders on reschedule/cancel; auto-creates 6-month `Recalls` when exam/scaling completes.
