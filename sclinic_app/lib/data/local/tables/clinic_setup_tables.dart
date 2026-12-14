import 'package:drift/drift.dart';

/// Domain A — Clinic Setup & Staff (7 Tables).

class ClinicSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

@TableIndex(name: 'idx_providers_specialty', columns: {#specialty})
@TableIndex(name: 'idx_providers_active', columns: {#isActive})
class Providers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get remotePartyId => integer().nullable()();
  TextColumn get code => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get titleAr => text().nullable()();
  TextColumn get titleEn => text().nullable()();
  TextColumn get specialty =>
      text().withDefault(const Constant('general_dentistry'))();
  TextColumn get licenseNumber => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get colorHex => text().withDefault(const Constant('#0D9488'))();
  IntColumn get consultationFeeMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get defaultChairId => integer().nullable()();
  TextColumn get commissionType =>
      text().withDefault(const Constant('percentage'))();
  IntColumn get commissionValue =>
      integer().withDefault(const Constant(4000))(); // 40.00% in bps or minor
  BoolColumn get labFeeDeductedFirst =>
      boolean().withDefault(const Constant(true))();
  IntColumn get accruedBalanceMinor =>
      integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_chairs_active', columns: {#isActive})
class Chairs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get code => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get kind =>
      text().withDefault(const Constant('dental_chair'))(); // dental_chair | room | xray
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_services_specialty', columns: {#specialty})
@TableIndex(name: 'idx_services_category', columns: {#category})
class Services extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get code => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get specialty =>
      text().withDefault(const Constant('general_dentistry'))();
  TextColumn get category =>
      text().withDefault(const Constant('restorative'))();
  IntColumn get defaultDurationMin =>
      integer().withDefault(const Constant(30))();
  IntColumn get defaultFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get defaultLabFeeMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get defaultCommissionOverride => integer().nullable()();
  BoolColumn get isSurgical => boolean().withDefault(const Constant(false))();
  BoolColumn get requiresConsent =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get triggersRecall =>
      boolean().withDefault(const Constant(false))();
  IntColumn get recallMonths => integer().withDefault(const Constant(6))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_prov_sched_day', columns: {#providerId, #dayOfWeek})
class ProviderSchedules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get providerId => integer().references(Providers, #id)();
  IntColumn get chairId => integer().nullable().references(Chairs, #id)();
  IntColumn get dayOfWeek => integer()(); // 1=Mon .. 7=Sun (ISO-8601)
  IntColumn get startTimeMinutes => integer()(); // 0..1439
  IntColumn get endTimeMinutes => integer()(); // 0..1439
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_sched_exc_date', columns: {#providerId, #exceptionDate})
class ScheduleExceptions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get providerId =>
      integer().nullable().references(Providers, #id)(); // null = clinic-wide
  DateTimeColumn get exceptionDate => dateTime()();
  BoolColumn get isClosed => boolean().withDefault(const Constant(true))();
  IntColumn get startTimeMinutes => integer().nullable()();
  IntColumn get endTimeMinutes => integer().nullable()();
  TextColumn get reason => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class Users extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get username => text().unique()();
  TextColumn get fullName => text()();
  TextColumn get passwordHash => text()();
  TextColumn get pinHash => text()();
  TextColumn get role => text()();
  TextColumn get permissionsJson => text().withDefault(const Constant('[]'))();
  TextColumn get allowedSpecialtiesJson => text().nullable()();
  TextColumn get allowedSubmodulesJson => text().nullable()();
  IntColumn get linkedProviderId =>
      integer().nullable().references(Providers, #id)();
  IntColumn get assignedCashboxId => integer().nullable()();
  BoolColumn get mustChangePassword =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
