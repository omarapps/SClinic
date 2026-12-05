// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'treasury_dao.dart';

// ignore_for_file: type=lint
mixin _$TreasuryDaoMixin on DatabaseAccessor<AppDatabase> {
  $ProvidersTable get providers => attachedDatabase.providers;
  $UsersTable get users => attachedDatabase.users;
  $CashboxesTable get cashboxes => attachedDatabase.cashboxes;
  $ShiftsTable get shifts => attachedDatabase.shifts;
  $PatientsTable get patients => attachedDatabase.patients;
  $TreatmentPlansTable get treatmentPlans => attachedDatabase.treatmentPlans;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $ServicesTable get services => attachedDatabase.services;
  $AppointmentsTable get appointments => attachedDatabase.appointments;
  $VisitsTable get visits => attachedDatabase.visits;
  $ClinicTransactionsTable get clinicTransactions =>
      attachedDatabase.clinicTransactions;
  $DoctorSettlementsTable get doctorSettlements =>
      attachedDatabase.doctorSettlements;
  $ConsumableItemsTable get consumableItems => attachedDatabase.consumableItems;
  $ConsumableIssuesTable get consumableIssues =>
      attachedDatabase.consumableIssues;
  TreasuryDaoManager get managers => TreasuryDaoManager(this);
}

class TreasuryDaoManager {
  final _$TreasuryDaoMixin _db;
  TreasuryDaoManager(this._db);
  $$ProvidersTableTableManager get providers =>
      $$ProvidersTableTableManager(_db.attachedDatabase, _db.providers);
  $$UsersTableTableManager get users =>
      $$UsersTableTableManager(_db.attachedDatabase, _db.users);
  $$CashboxesTableTableManager get cashboxes =>
      $$CashboxesTableTableManager(_db.attachedDatabase, _db.cashboxes);
  $$ShiftsTableTableManager get shifts =>
      $$ShiftsTableTableManager(_db.attachedDatabase, _db.shifts);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$TreatmentPlansTableTableManager get treatmentPlans =>
      $$TreatmentPlansTableTableManager(
        _db.attachedDatabase,
        _db.treatmentPlans,
      );
  $$ChairsTableTableManager get chairs =>
      $$ChairsTableTableManager(_db.attachedDatabase, _db.chairs);
  $$ServicesTableTableManager get services =>
      $$ServicesTableTableManager(_db.attachedDatabase, _db.services);
  $$AppointmentsTableTableManager get appointments =>
      $$AppointmentsTableTableManager(_db.attachedDatabase, _db.appointments);
  $$VisitsTableTableManager get visits =>
      $$VisitsTableTableManager(_db.attachedDatabase, _db.visits);
  $$ClinicTransactionsTableTableManager get clinicTransactions =>
      $$ClinicTransactionsTableTableManager(
        _db.attachedDatabase,
        _db.clinicTransactions,
      );
  $$DoctorSettlementsTableTableManager get doctorSettlements =>
      $$DoctorSettlementsTableTableManager(
        _db.attachedDatabase,
        _db.doctorSettlements,
      );
  $$ConsumableItemsTableTableManager get consumableItems =>
      $$ConsumableItemsTableTableManager(
        _db.attachedDatabase,
        _db.consumableItems,
      );
  $$ConsumableIssuesTableTableManager get consumableIssues =>
      $$ConsumableIssuesTableTableManager(
        _db.attachedDatabase,
        _db.consumableIssues,
      );
}
