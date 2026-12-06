// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_dao.dart';

// ignore_for_file: type=lint
mixin _$SyncDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncQueueTable get syncQueue => attachedDatabase.syncQueue;
  $SyncStateTable get syncState => attachedDatabase.syncState;
  $ProvidersTable get providers => attachedDatabase.providers;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $ServicesTable get services => attachedDatabase.services;
  $UsersTable get users => attachedDatabase.users;
  $CashboxesTable get cashboxes => attachedDatabase.cashboxes;
  $ConsumableItemsTable get consumableItems => attachedDatabase.consumableItems;
  $PatientsTable get patients => attachedDatabase.patients;
  $AppointmentsTable get appointments => attachedDatabase.appointments;
  $RecallsTable get recalls => attachedDatabase.recalls;
  $AppointmentRemindersTable get appointmentReminders =>
      attachedDatabase.appointmentReminders;
  $VisitsTable get visits => attachedDatabase.visits;
  $ClinicalAttachmentsTable get clinicalAttachments =>
      attachedDatabase.clinicalAttachments;
  $ClinicSettingsTable get clinicSettings => attachedDatabase.clinicSettings;
  SyncDaoManager get managers => SyncDaoManager(this);
}

class SyncDaoManager {
  final _$SyncDaoMixin _db;
  SyncDaoManager(this._db);
  $$SyncQueueTableTableManager get syncQueue =>
      $$SyncQueueTableTableManager(_db.attachedDatabase, _db.syncQueue);
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db.attachedDatabase, _db.syncState);
  $$ProvidersTableTableManager get providers =>
      $$ProvidersTableTableManager(_db.attachedDatabase, _db.providers);
  $$ChairsTableTableManager get chairs =>
      $$ChairsTableTableManager(_db.attachedDatabase, _db.chairs);
  $$ServicesTableTableManager get services =>
      $$ServicesTableTableManager(_db.attachedDatabase, _db.services);
  $$UsersTableTableManager get users =>
      $$UsersTableTableManager(_db.attachedDatabase, _db.users);
  $$CashboxesTableTableManager get cashboxes =>
      $$CashboxesTableTableManager(_db.attachedDatabase, _db.cashboxes);
  $$ConsumableItemsTableTableManager get consumableItems =>
      $$ConsumableItemsTableTableManager(
        _db.attachedDatabase,
        _db.consumableItems,
      );
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$AppointmentsTableTableManager get appointments =>
      $$AppointmentsTableTableManager(_db.attachedDatabase, _db.appointments);
  $$RecallsTableTableManager get recalls =>
      $$RecallsTableTableManager(_db.attachedDatabase, _db.recalls);
  $$AppointmentRemindersTableTableManager get appointmentReminders =>
      $$AppointmentRemindersTableTableManager(
        _db.attachedDatabase,
        _db.appointmentReminders,
      );
  $$VisitsTableTableManager get visits =>
      $$VisitsTableTableManager(_db.attachedDatabase, _db.visits);
  $$ClinicalAttachmentsTableTableManager get clinicalAttachments =>
      $$ClinicalAttachmentsTableTableManager(
        _db.attachedDatabase,
        _db.clinicalAttachments,
      );
  $$ClinicSettingsTableTableManager get clinicSettings =>
      $$ClinicSettingsTableTableManager(
        _db.attachedDatabase,
        _db.clinicSettings,
      );
}
