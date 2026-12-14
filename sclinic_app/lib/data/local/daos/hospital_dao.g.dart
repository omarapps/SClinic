// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'hospital_dao.dart';

// ignore_for_file: type=lint
mixin _$HospitalDaoMixin on DatabaseAccessor<AppDatabase> {
  $PatientsTable get patients => attachedDatabase.patients;
  $ProvidersTable get providers => attachedDatabase.providers;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $ServicesTable get services => attachedDatabase.services;
  $AppointmentsTable get appointments => attachedDatabase.appointments;
  $VisitsTable get visits => attachedDatabase.visits;
  $PatientVitalsTable get patientVitals => attachedDatabase.patientVitals;
  $SpecialtyEncountersTable get specialtyEncounters =>
      attachedDatabase.specialtyEncounters;
  $ClinicalOrdersTable get clinicalOrders => attachedDatabase.clinicalOrders;
  $HospitalWardsTable get hospitalWards => attachedDatabase.hospitalWards;
  $HospitalAdmissionsTable get hospitalAdmissions =>
      attachedDatabase.hospitalAdmissions;
  $EmergencyVisitsTable get emergencyVisits => attachedDatabase.emergencyVisits;
  $PrescriptionsTable get prescriptions => attachedDatabase.prescriptions;
  HospitalDaoManager get managers => HospitalDaoManager(this);
}

class HospitalDaoManager {
  final _$HospitalDaoMixin _db;
  HospitalDaoManager(this._db);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$ProvidersTableTableManager get providers =>
      $$ProvidersTableTableManager(_db.attachedDatabase, _db.providers);
  $$ChairsTableTableManager get chairs =>
      $$ChairsTableTableManager(_db.attachedDatabase, _db.chairs);
  $$ServicesTableTableManager get services =>
      $$ServicesTableTableManager(_db.attachedDatabase, _db.services);
  $$AppointmentsTableTableManager get appointments =>
      $$AppointmentsTableTableManager(_db.attachedDatabase, _db.appointments);
  $$VisitsTableTableManager get visits =>
      $$VisitsTableTableManager(_db.attachedDatabase, _db.visits);
  $$PatientVitalsTableTableManager get patientVitals =>
      $$PatientVitalsTableTableManager(_db.attachedDatabase, _db.patientVitals);
  $$SpecialtyEncountersTableTableManager get specialtyEncounters =>
      $$SpecialtyEncountersTableTableManager(
        _db.attachedDatabase,
        _db.specialtyEncounters,
      );
  $$ClinicalOrdersTableTableManager get clinicalOrders =>
      $$ClinicalOrdersTableTableManager(
        _db.attachedDatabase,
        _db.clinicalOrders,
      );
  $$HospitalWardsTableTableManager get hospitalWards =>
      $$HospitalWardsTableTableManager(_db.attachedDatabase, _db.hospitalWards);
  $$HospitalAdmissionsTableTableManager get hospitalAdmissions =>
      $$HospitalAdmissionsTableTableManager(
        _db.attachedDatabase,
        _db.hospitalAdmissions,
      );
  $$EmergencyVisitsTableTableManager get emergencyVisits =>
      $$EmergencyVisitsTableTableManager(
        _db.attachedDatabase,
        _db.emergencyVisits,
      );
  $$PrescriptionsTableTableManager get prescriptions =>
      $$PrescriptionsTableTableManager(_db.attachedDatabase, _db.prescriptions);
}
