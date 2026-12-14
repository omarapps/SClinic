import 'package:drift/drift.dart';

import 'booking_tables.dart';
import 'clinic_setup_tables.dart';
import 'clinical_tables.dart';

/// Domain F — Hospital HIS Spine Vitals, Multi-Specialty Encounters & Sub-Modules (6 Tables).

@TableIndex(name: 'idx_vitals_patient_time', columns: {#patientId, #recordedAt})
class PatientVitals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get recordedBy => integer().nullable()();
  DateTimeColumn get recordedAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get systolicBp => integer().nullable()();
  IntColumn get diastolicBp => integer().nullable()();
  IntColumn get heartRate => integer().nullable()();
  IntColumn get respiratoryRate => integer().nullable()();
  RealColumn get temperatureC => real().nullable()();
  IntColumn get spo2Pct => integer().nullable()();
  RealColumn get weightKg => real().nullable()();
  RealColumn get heightCm => real().nullable()();
  RealColumn get bmi => real().nullable()();
  IntColumn get bloodGlucose => integer().nullable()();
  IntColumn get painScore => integer().nullable()();
  IntColumn get triageLevel => integer().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_spec_enc_patient_spec', columns: {#patientId, #specialtyKey})
class SpecialtyEncounters extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get providerId => integer().nullable().references(Providers, #id)();
  TextColumn get specialtyKey => text()();
  TextColumn get chiefComplaint => text().nullable()();
  TextColumn get structuredJson => text().nullable()();
  TextColumn get assessmentSummary => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  DateTimeColumn get signedAt => dateTime().nullable()();
  IntColumn get signedBy => integer().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_clin_orders_type_status', columns: {#orderType, #status})
class ClinicalOrders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get orderCode => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get orderedBy => integer().nullable().references(Providers, #id)();
  TextColumn get orderType => text()(); // lab | radiology | pharmacy | or_surgery | admission | referral
  TextColumn get itemCode => text()();
  TextColumn get itemName => text()();
  TextColumn get priority => text().withDefault(const Constant('normal'))();
  TextColumn get status => text().withDefault(const Constant('ordered'))();
  TextColumn get clinicalIndication => text().nullable()();
  TextColumn get findingsText => text().nullable()();
  DateTimeColumn get performedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class HospitalWards extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get code => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get wardType => text().withDefault(const Constant('general'))();
  IntColumn get bedCapacity => integer().withDefault(const Constant(10))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_hosp_adm_status', columns: {#status})
class HospitalAdmissions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get admissionCode => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get wardId => integer().references(HospitalWards, #id)();
  TextColumn get bedLabel => text().nullable()();
  IntColumn get attendingProviderId =>
      integer().nullable().references(Providers, #id)();
  DateTimeColumn get admittedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get dischargedAt => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('admitted'))();
  TextColumn get diagnosisSummary => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_er_visits_triage', columns: {#triageLevel, #disposition})
class EmergencyVisits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get erCode => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get triageLevel => integer().withDefault(const Constant(3))();
  TextColumn get arrivalMode => text().withDefault(const Constant('walk_in'))();
  TextColumn get chiefComplaint => text()();
  TextColumn get disposition => text().withDefault(const Constant('waiting'))();
  IntColumn get triagedBy => integer().nullable()();
  DateTimeColumn get triagedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get closedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
