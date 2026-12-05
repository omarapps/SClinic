// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'clinical_dao.dart';

// ignore_for_file: type=lint
mixin _$ClinicalDaoMixin on DatabaseAccessor<AppDatabase> {
  $PatientsTable get patients => attachedDatabase.patients;
  $PatientContactsTable get patientContacts => attachedDatabase.patientContacts;
  $MedicalHistoriesTable get medicalHistories =>
      attachedDatabase.medicalHistories;
  $ToothRecordsTable get toothRecords => attachedDatabase.toothRecords;
  $ProvidersTable get providers => attachedDatabase.providers;
  $TreatmentPlansTable get treatmentPlans => attachedDatabase.treatmentPlans;
  $ServicesTable get services => attachedDatabase.services;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $AppointmentsTable get appointments => attachedDatabase.appointments;
  $VisitsTable get visits => attachedDatabase.visits;
  $TreatmentLinesTable get treatmentLines => attachedDatabase.treatmentLines;
  $ProgressNotesTable get progressNotes => attachedDatabase.progressNotes;
  $PrescriptionsTable get prescriptions => attachedDatabase.prescriptions;
  $PrescriptionItemsTable get prescriptionItems =>
      attachedDatabase.prescriptionItems;
  $ConsentsTable get consents => attachedDatabase.consents;
  $ClinicalAttachmentsTable get clinicalAttachments =>
      attachedDatabase.clinicalAttachments;
  ClinicalDaoManager get managers => ClinicalDaoManager(this);
}

class ClinicalDaoManager {
  final _$ClinicalDaoMixin _db;
  ClinicalDaoManager(this._db);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$PatientContactsTableTableManager get patientContacts =>
      $$PatientContactsTableTableManager(
        _db.attachedDatabase,
        _db.patientContacts,
      );
  $$MedicalHistoriesTableTableManager get medicalHistories =>
      $$MedicalHistoriesTableTableManager(
        _db.attachedDatabase,
        _db.medicalHistories,
      );
  $$ToothRecordsTableTableManager get toothRecords =>
      $$ToothRecordsTableTableManager(_db.attachedDatabase, _db.toothRecords);
  $$ProvidersTableTableManager get providers =>
      $$ProvidersTableTableManager(_db.attachedDatabase, _db.providers);
  $$TreatmentPlansTableTableManager get treatmentPlans =>
      $$TreatmentPlansTableTableManager(
        _db.attachedDatabase,
        _db.treatmentPlans,
      );
  $$ServicesTableTableManager get services =>
      $$ServicesTableTableManager(_db.attachedDatabase, _db.services);
  $$ChairsTableTableManager get chairs =>
      $$ChairsTableTableManager(_db.attachedDatabase, _db.chairs);
  $$AppointmentsTableTableManager get appointments =>
      $$AppointmentsTableTableManager(_db.attachedDatabase, _db.appointments);
  $$VisitsTableTableManager get visits =>
      $$VisitsTableTableManager(_db.attachedDatabase, _db.visits);
  $$TreatmentLinesTableTableManager get treatmentLines =>
      $$TreatmentLinesTableTableManager(
        _db.attachedDatabase,
        _db.treatmentLines,
      );
  $$ProgressNotesTableTableManager get progressNotes =>
      $$ProgressNotesTableTableManager(_db.attachedDatabase, _db.progressNotes);
  $$PrescriptionsTableTableManager get prescriptions =>
      $$PrescriptionsTableTableManager(_db.attachedDatabase, _db.prescriptions);
  $$PrescriptionItemsTableTableManager get prescriptionItems =>
      $$PrescriptionItemsTableTableManager(
        _db.attachedDatabase,
        _db.prescriptionItems,
      );
  $$ConsentsTableTableManager get consents =>
      $$ConsentsTableTableManager(_db.attachedDatabase, _db.consents);
  $$ClinicalAttachmentsTableTableManager get clinicalAttachments =>
      $$ClinicalAttachmentsTableTableManager(
        _db.attachedDatabase,
        _db.clinicalAttachments,
      );
}
