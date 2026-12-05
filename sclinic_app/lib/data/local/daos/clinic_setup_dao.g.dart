// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'clinic_setup_dao.dart';

// ignore_for_file: type=lint
mixin _$ClinicSetupDaoMixin on DatabaseAccessor<AppDatabase> {
  $ClinicSettingsTable get clinicSettings => attachedDatabase.clinicSettings;
  $ProvidersTable get providers => attachedDatabase.providers;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $ServicesTable get services => attachedDatabase.services;
  $ProviderSchedulesTable get providerSchedules =>
      attachedDatabase.providerSchedules;
  $ScheduleExceptionsTable get scheduleExceptions =>
      attachedDatabase.scheduleExceptions;
  ClinicSetupDaoManager get managers => ClinicSetupDaoManager(this);
}

class ClinicSetupDaoManager {
  final _$ClinicSetupDaoMixin _db;
  ClinicSetupDaoManager(this._db);
  $$ClinicSettingsTableTableManager get clinicSettings =>
      $$ClinicSettingsTableTableManager(
        _db.attachedDatabase,
        _db.clinicSettings,
      );
  $$ProvidersTableTableManager get providers =>
      $$ProvidersTableTableManager(_db.attachedDatabase, _db.providers);
  $$ChairsTableTableManager get chairs =>
      $$ChairsTableTableManager(_db.attachedDatabase, _db.chairs);
  $$ServicesTableTableManager get services =>
      $$ServicesTableTableManager(_db.attachedDatabase, _db.services);
  $$ProviderSchedulesTableTableManager get providerSchedules =>
      $$ProviderSchedulesTableTableManager(
        _db.attachedDatabase,
        _db.providerSchedules,
      );
  $$ScheduleExceptionsTableTableManager get scheduleExceptions =>
      $$ScheduleExceptionsTableTableManager(
        _db.attachedDatabase,
        _db.scheduleExceptions,
      );
}
