import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/clinic_setup_tables.dart';

part 'clinic_setup_dao.g.dart';

@DriftAccessor(
  tables: [
    ClinicSettings,
    Providers,
    Chairs,
    Services,
    ProviderSchedules,
    ScheduleExceptions,
  ],
)
class ClinicSetupDao extends DatabaseAccessor<AppDatabase>
    with _$ClinicSetupDaoMixin {
  ClinicSetupDao(super.db);

  // --- Settings ---
  Future<String?> getSetting(String key) async {
    final row = await (select(clinicSettings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<Map<String, String>> getAllSettings() async {
    final rows = await select(clinicSettings).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<void> setSetting(String key, String value) async {
    await into(clinicSettings).insertOnConflictUpdate(
      ClinicSettingsCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // --- Providers (Doctors) ---
  Future<List<Provider>> listActiveProviders() {
    return (select(providers)
          ..where((p) => p.deletedAt.isNull() & p.isActive.equals(true))
          ..orderBy([(p) => OrderingTerm.asc(p.nameAr)]))
        .get();
  }

  Future<List<Provider>> listAllProviders() {
    return (select(providers)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.nameAr)]))
        .get();
  }

  Future<Provider?> getProviderById(int id) {
    return (select(providers)..where((p) => p.id.equals(id))).getSingleOrNull();
  }

  Future<int> insertProvider(ProvidersCompanion entry) =>
      into(providers).insert(entry);

  Future<void> updateProvider(int id, ProvidersCompanion entry) async {
    await (update(providers)..where((p) => p.id.equals(id))).write(entry);
  }

  // --- Chairs ---
  Future<List<Chair>> listActiveChairs() {
    return (select(chairs)
          ..where((c) => c.deletedAt.isNull() & c.isActive.equals(true))
          ..orderBy([(c) => OrderingTerm.asc(c.code)]))
        .get();
  }

  Future<List<Chair>> listAllChairs() {
    return (select(chairs)
          ..where((c) => c.deletedAt.isNull())
          ..orderBy([(c) => OrderingTerm.asc(c.code)]))
        .get();
  }

  Future<Chair?> getChairById(int id) {
    return (select(chairs)..where((c) => c.id.equals(id))).getSingleOrNull();
  }

  Future<int> insertChair(ChairsCompanion entry) => into(chairs).insert(entry);

  Future<void> updateChair(int id, ChairsCompanion entry) async {
    await (update(chairs)..where((c) => c.id.equals(id))).write(entry);
  }

  // --- Services ---
  Future<List<Service>> listActiveServices({String? category}) {
    final q = select(services)
      ..where((s) => s.deletedAt.isNull() & s.isActive.equals(true));
    if (category != null && category.isNotEmpty) {
      q.where((s) => s.category.equals(category));
    }
    q.orderBy([(s) => OrderingTerm.asc(s.code)]);
    return q.get();
  }

  Future<List<Service>> listAllServices() {
    return (select(services)
          ..where((s) => s.deletedAt.isNull())
          ..orderBy([(s) => OrderingTerm.asc(s.code)]))
        .get();
  }

  Future<Service?> getServiceById(int id) {
    return (select(services)..where((s) => s.id.equals(id))).getSingleOrNull();
  }

  Future<int> insertService(ServicesCompanion entry) =>
      into(services).insert(entry);

  Future<void> updateService(int id, ServicesCompanion entry) async {
    await (update(services)..where((s) => s.id.equals(id))).write(entry);
  }

  /// Soft-delete (SUE-F494): keeps referential integrity with plans/visits.
  Future<void> softDeleteService(int id) async {
    await (update(services)..where((s) => s.id.equals(id))).write(
      ServicesCompanion(
        isActive: const Value(false),
        deletedAt: Value(DateTime.now()),
        isSynced: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> restoreService(int id) async {
    await (update(services)..where((s) => s.id.equals(id))).write(
      ServicesCompanion(
        isActive: const Value(true),
        deletedAt: const Value(null),
        isSynced: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // --- Provider Schedules & Exceptions ---
  Future<List<ProviderSchedule>> getSchedulesForProvider(
    int providerId, {
    int? dayOfWeek,
  }) {
    final q = select(providerSchedules)
      ..where(
        (s) =>
            s.deletedAt.isNull() &
            s.isActive.equals(true) &
            s.providerId.equals(providerId),
      );
    if (dayOfWeek != null) {
      q.where((s) => s.dayOfWeek.equals(dayOfWeek));
    }
    q.orderBy([(s) => OrderingTerm.asc(s.startTimeMinutes)]);
    return q.get();
  }

  Future<int> insertSchedule(ProviderSchedulesCompanion entry) =>
      into(providerSchedules).insert(entry);

  Future<void> deleteSchedule(int id) async {
    await (update(providerSchedules)..where((s) => s.id.equals(id))).write(
      ProviderSchedulesCompanion(
        isActive: const Value(false),
        deletedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<List<ScheduleException>> getExceptionsForDate(
    DateTime date, {
    int? providerId,
  }) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return (select(scheduleExceptions)
          ..where(
            (e) =>
                e.deletedAt.isNull() &
                e.exceptionDate.isBiggerOrEqualValue(dayStart) &
                e.exceptionDate.isSmallerThanValue(dayEnd) &
                (providerId == null
                    ? e.providerId.isNull()
                    : (e.providerId.equals(providerId) |
                        e.providerId.isNull())),
          ))
        .get();
  }

  Future<int> insertScheduleException(ScheduleExceptionsCompanion entry) =>
      into(scheduleExceptions).insert(entry);
}
