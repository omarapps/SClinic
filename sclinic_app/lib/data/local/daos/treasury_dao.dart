import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/clinic_setup_tables.dart';
import '../tables/treasury_tables.dart';

part 'treasury_dao.g.dart';

@DriftAccessor(
  tables: [
    Users,
    Cashboxes,
    Shifts,
    ClinicTransactions,
    DoctorSettlements,
    ConsumableItems,
    ConsumableIssues,
    Providers,
  ],
)
class TreasuryDao extends DatabaseAccessor<AppDatabase>
    with _$TreasuryDaoMixin {
  TreasuryDao(super.db);

  // --- Users & Cashboxes ---
  Future<List<User>> listUsers() =>
      (select(users)..where((u) => u.deletedAt.isNull())).get();

  Future<User?> getUserById(int id) =>
      (select(users)..where((u) => u.id.equals(id))).getSingleOrNull();

  Future<User?> getUserByUsername(String username) =>
      (select(users)
            ..where(
              (u) => u.deletedAt.isNull() & u.username.equals(username.trim()),
            ))
          .getSingleOrNull();

  Future<int> insertUser(UsersCompanion entry) => into(users).insert(entry);

  Future<void> updateUser(int id, UsersCompanion entry) async {
    await (update(users)..where((u) => u.id.equals(id))).write(entry);
  }

  Future<List<Cashbox>> listCashboxes() =>
      (select(cashboxes)..where((c) => c.deletedAt.isNull())).get();

  Future<Cashbox?> getCashboxById(int id) =>
      (select(cashboxes)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<int> insertCashbox(CashboxesCompanion entry) =>
      into(cashboxes).insert(entry);

  Future<void> updateCashboxBalance(int id, int newBalanceMinor) async {
    await (update(cashboxes)..where((c) => c.id.equals(id))).write(
      CashboxesCompanion(
        currentBalanceMinor: Value(newBalanceMinor),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // --- Shifts ---
  Future<Shift?> getOpenShiftForUser(int userId) =>
      (select(shifts)
            ..where(
              (s) =>
                  s.deletedAt.isNull() &
                  s.userId.equals(userId) &
                  s.status.equals('open'),
            ))
          .getSingleOrNull();

  Future<Shift?> getOpenShiftForCashbox(int cashboxId) =>
      (select(shifts)
            ..where(
              (s) =>
                  s.deletedAt.isNull() &
                  s.cashboxId.equals(cashboxId) &
                  s.status.equals('open'),
            ))
          .getSingleOrNull();

  Future<Shift?> getShiftById(int id) =>
      (select(shifts)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<List<Shift>> listRecentShifts({int limit = 50}) =>
      (select(shifts)
            ..where((s) => s.deletedAt.isNull())
            ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
            ..limit(limit))
          .get();

  Future<int> insertShift(ShiftsCompanion entry) => into(shifts).insert(entry);

  Future<void> updateShift(int id, ShiftsCompanion entry) async {
    await (update(shifts)..where((s) => s.id.equals(id))).write(entry);
  }

  // --- Transactions ---
  Future<int> insertTransaction(ClinicTransactionsCompanion entry) =>
      into(clinicTransactions).insert(entry);

  Future<ClinicTransaction?> getTransactionByUuid(String uuid) =>
      (select(clinicTransactions)..where((t) => t.uuid.equals(uuid)))
          .getSingleOrNull();

  Future<List<ClinicTransaction>> listTransactionsForShift(int shiftId) =>
      (select(clinicTransactions)
            ..where((t) => t.deletedAt.isNull() & t.shiftId.equals(shiftId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

  Future<List<ClinicTransaction>> listTransactionsForPatient(int patientId) =>
      (select(clinicTransactions)
            ..where((t) => t.deletedAt.isNull() & t.patientId.equals(patientId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

  Future<List<ClinicTransaction>> listTransactionsForProvider(
    int providerId, {
    DateTime? from,
    DateTime? to,
  }) {
    final q = select(clinicTransactions)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.providerId.equals(providerId) &
            t.isVoided.equals(false),
      );
    if (from != null) {
      q.where((t) => t.createdAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      q.where((t) => t.createdAt.isSmallerOrEqualValue(to));
    }
    q.orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    return q.get();
  }

  Future<void> markTransactionVoided(int id, String voidUuid) async {
    await (update(clinicTransactions)..where((t) => t.id.equals(id))).write(
      ClinicTransactionsCompanion(
        isVoided: const Value(true),
        voidedByClientUuid: Value(voidUuid),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // --- Doctor Settlements ---
  Future<int> insertDoctorSettlement(DoctorSettlementsCompanion entry) =>
      into(doctorSettlements).insert(entry);

  Future<List<DoctorSettlement>> listDoctorSettlements({int? providerId}) {
    final q = select(doctorSettlements)..where((s) => s.deletedAt.isNull());
    if (providerId != null) {
      q.where((s) => s.providerId.equals(providerId));
    }
    q.orderBy([(s) => OrderingTerm.desc(s.createdAt)]);
    return q.get();
  }

  // --- Consumables ---
  Future<List<ConsumableItem>> listConsumables() =>
      (select(consumableItems)
            ..where((i) => i.deletedAt.isNull() & i.isActive.equals(true))
            ..orderBy([(i) => OrderingTerm.asc(i.nameAr)]))
          .get();

  Future<int> insertConsumableItem(ConsumableItemsCompanion entry) =>
      into(consumableItems).insert(entry);

  Future<int> insertConsumableIssue(ConsumableIssuesCompanion entry) =>
      into(consumableIssues).insert(entry);

  Future<void> adjustConsumableStock(int itemId, int newStock) async {
    await (update(consumableItems)..where((i) => i.id.equals(itemId))).write(
      ConsumableItemsCompanion(
        stockOnHand: Value(newStock),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// SUE-E710: edit consumable fields (name/unit/prices/stock) inline.
  Future<void> updateConsumableItem(
    int itemId,
    ConsumableItemsCompanion entry,
  ) async {
    await (update(consumableItems)..where((i) => i.id.equals(itemId))).write(
      entry.copyWith(updatedAt: Value(DateTime.now())),
    );
  }

  /// SUE-E710: soft-delete (list filters deletedAt/isActive already).
  Future<void> softDeleteConsumableItem(int itemId) async {
    await (update(consumableItems)..where((i) => i.id.equals(itemId))).write(
      ConsumableItemsCompanion(
        deletedAt: Value(DateTime.now()),
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
