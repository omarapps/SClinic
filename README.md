# SClinic — Offline-First Dental Clinic & Booking ERP

Offline-first Dental Clinic & Booking Management ERP (Windows Desktop + Android Tablet) built with Flutter, Drift/SQLCipher (WAL mode), BLoC, AnswerMachine transactional reminders, and Unified Edge Gateway (`app_type = 'sclinic'`) integration with SBusinessSuite (`SBS`).

## Architecture

- `lib/core/` — DI (`get_it`), security & hybrid licensing, printing (ESC/POS + PDF), AnswerMachine reminder dispatch, network, LAN sync (`8585/8586`), hot backup/restore, in-app updates
- `lib/data/` — Drift local SQLite schema (34 tables across 5 domains mirroring SBS Medical/Dental/Booking), DAOs, repositories, seeder
- `lib/domain/` — Pure Dart SBS-parity enums, integer-piastre fee calculator & doctor commission split engine, slot generator, appointment conflict engine, use cases
- `lib/presentation/` — `go_router`, `flutter_bloc`, RTL-first Arabic UI screens, FDI interactive odontogram, treatment plan builder, booking calendar, waiting queue, cashier/shifts

## Documentation

- Master Specification: [2026-12-03-sclinic-spec.md](docs/plans/2026-12-03-sclinic-spec.md)
- Master Plan: [master-plan.md](docs/plans/master-plan.md)
- RFCs: `docs/plans/rfc/RFC-SCL-001` through `RFC-SCL-008`

## Development Commands

```powershell
cd e:\OProjects2026\SClinic\sclinic_app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```
