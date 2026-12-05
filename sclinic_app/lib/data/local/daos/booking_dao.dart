import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/booking_tables.dart';
import '../tables/clinic_setup_tables.dart';
import '../tables/clinical_tables.dart';

part 'booking_dao.g.dart';

@DriftAccessor(
  tables: [
    Appointments,
    AppointmentReminders,
    Visits,
    Recalls,
    Patients,
    Providers,
    Chairs,
    Services,
  ],
)
class BookingDao extends DatabaseAccessor<AppDatabase> with _$BookingDaoMixin {
  BookingDao(super.db);

  // --- Appointments ---
  Future<Appointment?> getAppointmentById(int id) =>
      (select(appointments)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<Appointment?> getAppointmentByUuid(String uuid) =>
      (select(appointments)..where((a) => a.uuid.equals(uuid)))
          .getSingleOrNull();

  Future<List<Appointment>> listAppointmentsBetween({
    required DateTime from,
    required DateTime to,
    int? providerId,
    int? chairId,
    int? patientId,
    bool includeCancelled = true,
  }) {
    final q = select(appointments)
      ..where(
        (a) =>
            a.deletedAt.isNull() &
            a.startAt.isBiggerOrEqualValue(from) &
            a.startAt.isSmallerThanValue(to),
      );
    if (providerId != null) {
      q.where((a) => a.providerId.equals(providerId));
    }
    if (chairId != null) {
      q.where((a) => a.chairId.equals(chairId));
    }
    if (patientId != null) {
      q.where((a) => a.patientId.equals(patientId));
    }
    if (!includeCancelled) {
      q.where(
        (a) => a.status.isNotIn(const ['cancelled', 'no_show']),
      );
    }
    q.orderBy([(a) => OrderingTerm.asc(a.startAt)]);
    return q.get();
  }

  /// Active overlapping appointments for conflict detection (`ADR-SCL-06`).
  Future<List<Appointment>> findOverlappingActive({
    required DateTime startAt,
    required DateTime endAt,
    int? excludeAppointmentId,
  }) {
    final q = select(appointments)
      ..where(
        (a) =>
            a.deletedAt.isNull() &
            a.status.isIn(
              const ['scheduled', 'confirmed', 'checked_in', 'in_progress'],
            ) &
            a.startAt.isSmallerThanValue(endAt) &
            a.endAt.isBiggerThanValue(startAt),
      );
    if (excludeAppointmentId != null) {
      q.where((a) => a.id.equals(excludeAppointmentId).not());
    }
    return q.get();
  }

  Future<int> insertAppointment(AppointmentsCompanion entry) =>
      into(appointments).insert(entry);

  Future<void> updateAppointment(int id, AppointmentsCompanion entry) async {
    await (update(appointments)..where((a) => a.id.equals(id))).write(entry);
  }

  // --- Visits & Daily Queue ---
  Future<Visit?> getVisitById(int id) =>
      (select(visits)..where((v) => v.id.equals(id))).getSingleOrNull();

  Future<Visit?> findOpenVisitForAppointment(int appointmentId) {
    return (select(visits)
          ..where(
            (v) =>
                v.deletedAt.isNull() &
                v.appointmentId.equals(appointmentId) &
                v.status.isIn(const ['waiting', 'in_treatment']),
          ))
        .getSingleOrNull();
  }

  Future<List<Visit>> listVisitsForDate(DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return (select(visits)
          ..where(
            (v) =>
                v.deletedAt.isNull() &
                v.arrivedAt.isBiggerOrEqualValue(dayStart) &
                v.arrivedAt.isSmallerThanValue(dayEnd),
          )
          ..orderBy([(v) => OrderingTerm.asc(v.queueNumber)]))
        .get();
  }

  Future<List<Visit>> listVisitsForPatient(int patientId) {
    return (select(visits)
          ..where((v) => v.deletedAt.isNull() & v.patientId.equals(patientId))
          ..orderBy([(v) => OrderingTerm.desc(v.arrivedAt)]))
        .get();
  }

  Future<int> nextDailyQueueNumber(DateTime date) async {
    final todayVisits = await listVisitsForDate(date);
    if (todayVisits.isEmpty) return 1;
    final maxQ = todayVisits
        .map((v) => v.queueNumber)
        .reduce((a, b) => a > b ? a : b);
    return maxQ + 1;
  }

  Future<int> insertVisit(VisitsCompanion entry) => into(visits).insert(entry);

  Future<void> updateVisit(int id, VisitsCompanion entry) async {
    await (update(visits)..where((v) => v.id.equals(id))).write(entry);
  }

  // --- AnswerMachine Reminders ---
  Future<int> insertReminder(AppointmentRemindersCompanion entry) =>
      into(appointmentReminders).insert(entry);

  Future<void> updateReminder(int id, AppointmentRemindersCompanion entry) async {
    await (update(appointmentReminders)..where((r) => r.id.equals(id)))
        .write(entry);
  }

  Future<void> cancelPendingRemindersForAppointment(int appointmentId) async {
    await (update(appointmentReminders)
          ..where(
            (r) =>
                r.appointmentId.equals(appointmentId) &
                r.status.isIn(const ['pending', 'queued']),
          ))
        .write(
      AppointmentRemindersCompanion(
        status: const Value('cancelled'),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<List<AppointmentReminder>> listDueReminders({DateTime? asOf}) {
    final cutoff = asOf ?? DateTime.now();
    return (select(appointmentReminders)
          ..where(
            (r) =>
                r.deletedAt.isNull() &
                r.status.isIn(const ['pending', 'queued']) &
                r.scheduledAt.isSmallerOrEqualValue(cutoff),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.scheduledAt)]))
        .get();
  }

  Future<List<AppointmentReminder>> listReminders({String? status}) {
    final q = select(appointmentReminders)
      ..where((r) => r.deletedAt.isNull());
    if (status != null && status.isNotEmpty) {
      q.where((r) => r.status.equals(status));
    }
    q.orderBy([(r) => OrderingTerm.desc(r.scheduledAt)]);
    return q.get();
  }

  Future<AppointmentReminder?> getReminderByUuid(String uuid) =>
      (select(appointmentReminders)..where((r) => r.uuid.equals(uuid)))
          .getSingleOrNull();

  // --- Recalls ---
  Future<int> insertRecall(RecallsCompanion entry) =>
      into(recalls).insert(entry);

  Future<void> updateRecall(int id, RecallsCompanion entry) async {
    await (update(recalls)..where((r) => r.id.equals(id))).write(entry);
  }

  Future<List<Recall>> listDueRecalls({DateTime? until}) {
    final cutoff = until ?? DateTime.now().add(const Duration(days: 14));
    return (select(recalls)
          ..where(
            (r) =>
                r.deletedAt.isNull() &
                r.status.isIn(const ['pending', 'reminded']) &
                r.dueDate.isSmallerOrEqualValue(cutoff),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.dueDate)]))
        .get();
  }

  Future<List<Recall>> listAllRecalls() {
    return (select(recalls)
          ..where((r) => r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.dueDate)]))
        .get();
  }
}
