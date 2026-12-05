import 'package:drift/drift.dart';

import 'clinic_setup_tables.dart';
import 'clinical_tables.dart';

/// Domain B — Booking, Queue, AnswerMachine Reminders & Recalls (4 Tables).

@TableIndex(name: 'idx_appt_provider_start', columns: {#providerId, #startAt})
@TableIndex(name: 'idx_appt_chair_start', columns: {#chairId, #startAt})
@TableIndex(name: 'idx_appt_patient', columns: {#patientId})
@TableIndex(name: 'idx_appt_status', columns: {#status})
class Appointments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get providerId => integer().references(Providers, #id)();
  IntColumn get chairId => integer().nullable().references(Chairs, #id)();
  IntColumn get serviceId => integer().nullable().references(Services, #id)();
  DateTimeColumn get startAt => dateTime()();
  DateTimeColumn get endAt => dateTime()();
  IntColumn get durationMin => integer()();
  TextColumn get visitType =>
      text().withDefault(const Constant('first_visit'))();
  TextColumn get status => text().withDefault(const Constant('scheduled'))();
  TextColumn get priority => text().withDefault(const Constant('normal'))();
  TextColumn get source => text().withDefault(const Constant('phone'))();
  IntColumn get followUpOfId => integer().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get cancelReason => text().nullable()();
  IntColumn get cancelledByUserId => integer().nullable()();
  IntColumn get createdByUserId => integer().nullable()();
  BoolColumn get needsReview => boolean().withDefault(const Constant(false))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_rem_status_sched', columns: {#status, #scheduledAt})
@TableIndex(name: 'idx_rem_appt', columns: {#appointmentId})
class AppointmentReminders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get appointmentId =>
      integer().nullable().references(Appointments, #id)();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get recallId => integer().nullable().references(Recalls, #id)();
  TextColumn get channelKind =>
      text().withDefault(const Constant('whatsapp'))(); // whatsapp | telegram
  TextColumn get channelId => text().nullable()();
  TextColumn get templateCode => text()();
  TextColumn get recipient => text()(); // E.164 phone or chat id
  TextColumn get messageText => text()();
  DateTimeColumn get scheduledAt => dateTime()();
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending|queued|dispatched|sent|failed|cancelled
  TextColumn get dispatchId => text().nullable()();
  DateTimeColumn get sentAt => dateTime().nullable()();
  TextColumn get errorMessage => text().nullable()();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_visits_arrived_queue', columns: {#arrivedAt, #queueNumber})
@TableIndex(name: 'idx_visits_status', columns: {#status})
@TableIndex(name: 'idx_visits_patient', columns: {#patientId})
class Visits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get appointmentId =>
      integer().nullable().references(Appointments, #id)();
  IntColumn get providerId => integer().nullable().references(Providers, #id)();
  IntColumn get chairId => integer().nullable().references(Chairs, #id)();
  TextColumn get fundingType => text().withDefault(const Constant('cash'))();
  DateTimeColumn get arrivedAt => dateTime()();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('waiting'))();
  TextColumn get chiefComplaint => text().nullable()();
  IntColumn get queueNumber => integer()();
  IntColumn get createdByUserId => integer().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_recalls_due_status', columns: {#dueDate, #status})
class Recalls extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get providerId => integer().nullable().references(Providers, #id)();
  IntColumn get serviceId => integer().nullable().references(Services, #id)();
  DateTimeColumn get dueDate => dateTime()();
  TextColumn get reason => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get bookedAppointmentId => integer().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
