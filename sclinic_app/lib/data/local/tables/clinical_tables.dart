import 'package:drift/drift.dart';

import 'booking_tables.dart';
import 'clinic_setup_tables.dart';

/// Domain C — Patients & Dental Clinical Workspace (11 Tables).

@TableIndex(name: 'idx_patients_phone', columns: {#phone})
@TableIndex(name: 'idx_patients_national', columns: {#nationalId})
@TableIndex(name: 'idx_patients_status', columns: {#status})
class Patients extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get remotePartyId => integer().nullable()();
  TextColumn get patientCode => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get gender => text().withDefault(const Constant('male'))();
  DateTimeColumn get dateOfBirth => dateTime().nullable()();
  TextColumn get phone => text()();
  TextColumn get phoneAlt => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get nationalId => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get bloodType => text().withDefault(const Constant('none'))();
  TextColumn get source => text().withDefault(const Constant('walk_in'))();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get photoPath => text().nullable()();
  IntColumn get balanceMinor => integer().withDefault(const Constant(0))();
  BoolColumn get needsReview => boolean().withDefault(const Constant(false))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class PatientContacts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  TextColumn get contactType =>
      text().withDefault(const Constant('emergency'))();
  TextColumn get name => text()();
  TextColumn get phone => text()();
  TextColumn get relation => text().nullable()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class MedicalHistories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().unique().references(Patients, #id)();
  TextColumn get chronicDiseasesJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get allergiesJson => text().withDefault(const Constant('[]'))();
  TextColumn get currentMedicationsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get familyHistoryJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get surgicalHistoryJson =>
      text().withDefault(const Constant('[]'))();
  BoolColumn get pregnancy => boolean().withDefault(const Constant(false))();
  TextColumn get smoker => text().withDefault(const Constant('never'))();
  TextColumn get diabetesStatus => text().withDefault(const Constant('none'))();
  RealColumn get lastHba1c => real().nullable()();
  BoolColumn get onAnticoagulants =>
      boolean().withDefault(const Constant(false))();
  TextColumn get bloodPressure => text().nullable()();
  IntColumn get heartRate => integer().nullable()();
  TextColumn get asaStatus => text().withDefault(const Constant('I'))();
  TextColumn get precautions => text().nullable()();
  IntColumn get updatedByUserId => integer().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_tooth_patient', columns: {#patientId})
class ToothRecords extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get toothNumber => integer()(); // FDI 11-48 / 51-85
  BoolColumn get isPresent => boolean().withDefault(const Constant(true))();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  TextColumn get surfacesJson => text().withDefault(
    const Constant(
      '{"m":"sound","o":"sound","d":"sound","b":"sound","l":"sound"}',
    ),
  )();
  TextColumn get toothStatus => text().withDefault(const Constant('sound'))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get chartedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {patientId, toothNumber},
  ];
}

@TableIndex(name: 'idx_plans_patient_status', columns: {#patientId, #status})
class TreatmentPlans extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get providerId => integer().references(Providers, #id)();
  TextColumn get fundingType => text().withDefault(const Constant('cash'))();
  TextColumn get planCode => text().unique()();
  TextColumn get title => text().nullable()();
  TextColumn get diagnosis => text().nullable()();
  IntColumn get totalFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  TextColumn get discountBearer =>
      text().withDefault(const Constant('pro_rata'))();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get parentPlanId => integer().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get planDate => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_tlines_plan', columns: {#planId})
@TableIndex(name: 'idx_tlines_tooth', columns: {#toothUniversalKey})
class TreatmentLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get planId => integer().references(TreatmentPlans, #id)();
  IntColumn get serviceId => integer().references(Services, #id)();
  TextColumn get laterality => text().withDefault(const Constant('NA'))();
  TextColumn get toothUniversalKey =>
      text().nullable()(); // e.g. "36" or "36MO"
  TextColumn get toothJson => text().nullable()();
  TextColumn get description => text().nullable()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get labFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get lineOrder => integer().withDefault(const Constant(1))();
  TextColumn get status => text().withDefault(const Constant('planned'))();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  DateTimeColumn get completedAt => dateTime().nullable()();
  IntColumn get completedByUserId => integer().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_pnotes_patient', columns: {#patientId})
@TableIndex(name: 'idx_pnotes_visit', columns: {#visitId})
class ProgressNotes extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get planId =>
      integer().nullable().references(TreatmentPlans, #id)();
  IntColumn get providerId => integer().references(Providers, #id)();
  DateTimeColumn get noteDate => dateTime().withDefault(currentDateAndTime)();
  TextColumn get subjective => text().nullable()();
  TextColumn get objective => text().nullable()();
  TextColumn get assessment => text().nullable()();
  TextColumn get planText => text().nullable()();
  TextColumn get proceduresDone => text().nullable()();
  DateTimeColumn get nextVisitDate => dateTime().nullable()();
  BoolColumn get isSigned => boolean().withDefault(const Constant(false))();
  DateTimeColumn get signedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_rx_patient', columns: {#patientId})
class Prescriptions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get rxNumber => text().unique()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get providerId => integer().references(Providers, #id)();
  DateTimeColumn get issuedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get notes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class PrescriptionItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get prescriptionId => integer().references(Prescriptions, #id)();
  TextColumn get drugName => text()();
  TextColumn get dosageForm => text().withDefault(const Constant('tablet'))();
  TextColumn get strength => text().nullable()();
  TextColumn get frequency => text()();
  TextColumn get durationDays => text()();
  TextColumn get instructions => text().nullable()();
}

@TableIndex(name: 'idx_consents_patient', columns: {#patientId})
class Consents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get planId =>
      integer().nullable().references(TreatmentPlans, #id)();
  IntColumn get providerId => integer().nullable().references(Providers, #id)();
  TextColumn get templateKey => text()();
  TextColumn get titleAr => text()();
  TextColumn get bodyText => text()();
  TextColumn get signerName => text()();
  TextColumn get signatureImagePath => text()();
  TextColumn get signatureSha256 => text()();
  DateTimeColumn get signedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_attach_patient', columns: {#patientId})
class ClinicalAttachments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get patientId => integer().references(Patients, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get toothNumber => integer().nullable()();
  TextColumn get category => text().withDefault(
    const Constant('xray'),
  )(); // xray | opg | cbct | photo | doc | id_card | insurance_card
  TextColumn get title => text()();
  TextColumn get relativePath => text()();
  TextColumn get mimeType => text().withDefault(const Constant('image/png'))();
  IntColumn get sizeBytes => integer()();
  TextColumn get sha256 => text()();
  DateTimeColumn get capturedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
