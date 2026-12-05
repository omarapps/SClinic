// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'booking_dao.dart';

// ignore_for_file: type=lint
mixin _$BookingDaoMixin on DatabaseAccessor<AppDatabase> {
  $PatientsTable get patients => attachedDatabase.patients;
  $ProvidersTable get providers => attachedDatabase.providers;
  $ChairsTable get chairs => attachedDatabase.chairs;
  $ServicesTable get services => attachedDatabase.services;
  $AppointmentsTable get appointments => attachedDatabase.appointments;
  $RecallsTable get recalls => attachedDatabase.recalls;
  $AppointmentRemindersTable get appointmentReminders =>
      attachedDatabase.appointmentReminders;
  $VisitsTable get visits => attachedDatabase.visits;
  BookingDaoManager get managers => BookingDaoManager(this);
}

class BookingDaoManager {
  final _$BookingDaoMixin _db;
  BookingDaoManager(this._db);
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
  $$RecallsTableTableManager get recalls =>
      $$RecallsTableTableManager(_db.attachedDatabase, _db.recalls);
  $$AppointmentRemindersTableTableManager get appointmentReminders =>
      $$AppointmentRemindersTableTableManager(
        _db.attachedDatabase,
        _db.appointmentReminders,
      );
  $$VisitsTableTableManager get visits =>
      $$VisitsTableTableManager(_db.attachedDatabase, _db.visits);
}
