import 'dart:convert';

import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/booking_tables.dart';
import '../tables/clinic_setup_tables.dart';
import '../tables/clinical_tables.dart';
import '../tables/sync_audit_tables.dart';
import '../tables/treasury_tables.dart';

part 'sync_dao.g.dart';

@DriftAccessor(
  tables: [
    SyncQueue,
    SyncState,
    Providers,
    Chairs,
    Services,
    Cashboxes,
    ConsumableItems,
    Patients,
    Appointments,
    AppointmentReminders,
    ClinicalAttachments,
    ClinicSettings,
  ],
)
class SyncDao extends DatabaseAccessor<AppDatabase> with _$SyncDaoMixin {
  SyncDao(super.db);

  // --- SyncState ---
  Future<String?> getSyncState(String key) async {
    final row = await (select(
      syncState,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setSyncState(String key, String value) async {
    await into(syncState).insertOnConflictUpdate(
      SyncStateCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<bool> isCloudLinked() async {
    final linked = await getSyncState('is_linked');
    final revoked = await getSyncState('terminal_revoked');
    return linked == 'true' && revoked != 'true';
  }

  // --- SyncQueue ---
  Future<int> enqueueOutbox({
    required String entityType,
    required String entityUuid,
    required Map<String, dynamic> payload,
  }) {
    return into(syncQueue).insert(
      SyncQueueCompanion.insert(
        entityType: entityType,
        entityUuid: entityUuid,
        payloadJson: jsonEncode(payload),
        nextRetryAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<List<SyncQueueData>> getDueOutboxItems({int limit = 50}) {
    final now = DateTime.now();
    return (select(syncQueue)
          ..where(
            (q) =>
                (q.status.equals('pending') | q.status.equals('processing')) &
                (q.nextRetryAt.isNull() |
                    q.nextRetryAt.isSmallerOrEqualValue(now)),
          )
          ..orderBy([(q) => OrderingTerm.asc(q.id)])
          ..limit(limit))
        .get();
  }

  Future<List<SyncQueueData>> getFailedOutboxItems() {
    return (select(syncQueue)
          ..where((q) => q.status.equals('failed'))
          ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
        .get();
  }

  Future<int> countPendingOutbox() async {
    final rows = await (select(
      syncQueue,
    )..where((q) => q.status.equals('pending'))).get();
    return rows.length;
  }

  Future<int> countFailedOutbox() async {
    final rows = await (select(
      syncQueue,
    )..where((q) => q.status.equals('failed'))).get();
    return rows.length;
  }

  Future<void> markOutboxDone(int id) async {
    await (update(syncQueue)..where((q) => q.id.equals(id))).write(
      SyncQueueCompanion(
        status: const Value('done'),
        syncedAt: Value(DateTime.now()),
        lastError: const Value(null),
      ),
    );
  }

  Future<void> markOutboxRetryOrFailed({
    required int id,
    required int nextAttemptCount,
    required DateTime? nextRetryAt,
    required String error,
    required bool isFailed,
  }) async {
    await (update(syncQueue)..where((q) => q.id.equals(id))).write(
      SyncQueueCompanion(
        status: Value(isFailed ? 'failed' : 'pending'),
        attemptCount: Value(nextAttemptCount),
        nextRetryAt: Value(nextRetryAt),
        lastError: Value(error),
      ),
    );
  }

  Future<void> resetFailedItem(int id) async {
    await (update(syncQueue)..where((q) => q.id.equals(id))).write(
      SyncQueueCompanion(
        status: const Value('pending'),
        attemptCount: const Value(0),
        nextRetryAt: Value(DateTime.now()),
        lastError: const Value(null),
      ),
    );
  }

  // --- Bootstrap Upserts ---
  Future<void> upsertSyncedProvider({
    required int remoteId,
    int? remotePartyId,
    required String uuid,
    required String code,
    required String nameAr,
    String? nameEn,
    required String specialty,
    int consultationFeeMinor = 0,
    String? phone,
    String? colorHex,
  }) async {
    final existing =
        await (select(providers)..where(
              (p) =>
                  p.remoteId.equals(remoteId) |
                  p.uuid.equals(uuid) |
                  p.code.equals(code),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(providers)..where((p) => p.id.equals(existing.id))).write(
        ProvidersCompanion(
          remoteId: Value(remoteId),
          remotePartyId: Value(remotePartyId),
          nameAr: Value(nameAr),
          nameEn: Value(nameEn),
          specialty: Value(specialty),
          consultationFeeMinor: Value(consultationFeeMinor),
          phone: Value(phone),
          colorHex: Value(colorHex ?? existing.colorHex),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(providers).insert(
        ProvidersCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteId),
          remotePartyId: Value(remotePartyId),
          code: code,
          nameAr: nameAr,
          nameEn: Value(nameEn),
          specialty: Value(specialty),
          consultationFeeMinor: Value(consultationFeeMinor),
          phone: Value(phone),
          colorHex: Value(colorHex ?? '#0D9488'),
          isSynced: const Value(true),
        ),
      );
    }
  }

  Future<void> upsertSyncedChair({
    required int remoteId,
    required String uuid,
    required String code,
    required String nameAr,
    String? nameEn,
    String kind = 'dental_chair',
  }) async {
    final existing =
        await (select(chairs)..where(
              (c) =>
                  c.remoteId.equals(remoteId) |
                  c.uuid.equals(uuid) |
                  c.code.equals(code),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(chairs)..where((c) => c.id.equals(existing.id))).write(
        ChairsCompanion(
          remoteId: Value(remoteId),
          nameAr: Value(nameAr),
          nameEn: Value(nameEn),
          kind: Value(kind),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(chairs).insert(
        ChairsCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteId),
          code: code,
          nameAr: nameAr,
          nameEn: Value(nameEn),
          kind: Value(kind),
          isSynced: const Value(true),
        ),
      );
    }
  }

  Future<void> upsertSyncedService({
    required int remoteId,
    required String uuid,
    required String code,
    required String nameAr,
    String? nameEn,
    required String specialty,
    required String category,
    required int defaultDurationMin,
    required int defaultFeeMinor,
    bool requiresConsent = false,
  }) async {
    final existing =
        await (select(services)..where(
              (s) =>
                  s.remoteId.equals(remoteId) |
                  s.uuid.equals(uuid) |
                  s.code.equals(code),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(services)..where((s) => s.id.equals(existing.id))).write(
        ServicesCompanion(
          remoteId: Value(remoteId),
          nameAr: Value(nameAr),
          nameEn: Value(nameEn),
          specialty: Value(specialty),
          category: Value(category),
          defaultDurationMin: Value(defaultDurationMin),
          defaultFeeMinor: Value(defaultFeeMinor),
          requiresConsent: Value(requiresConsent),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(services).insert(
        ServicesCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteId),
          code: code,
          nameAr: nameAr,
          nameEn: Value(nameEn),
          specialty: Value(specialty),
          category: Value(category),
          defaultDurationMin: Value(defaultDurationMin),
          defaultFeeMinor: Value(defaultFeeMinor),
          requiresConsent: Value(requiresConsent),
          isSynced: const Value(true),
        ),
      );
    }
  }

  Future<void> upsertSyncedConsumable({
    required int remoteProductId,
    required String uuid,
    String? sku,
    required String barcode,
    required String nameAr,
    required int salePriceMinor,
    required int costPriceMinor,
    required int stockOnHand,
  }) async {
    final existing =
        await (select(consumableItems)..where(
              (m) =>
                  m.remoteProductId.equals(remoteProductId) |
                  m.barcode.equals(barcode),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(
        consumableItems,
      )..where((m) => m.id.equals(existing.id))).write(
        ConsumableItemsCompanion(
          remoteProductId: Value(remoteProductId),
          sku: Value(sku),
          nameAr: Value(nameAr),
          salePriceMinor: Value(salePriceMinor),
          costPriceMinor: Value(costPriceMinor),
          stockOnHand: Value(stockOnHand),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(consumableItems).insert(
        ConsumableItemsCompanion.insert(
          uuid: uuid,
          remoteProductId: Value(remoteProductId),
          sku: Value(sku),
          barcode: barcode,
          nameAr: nameAr,
          costPriceMinor: Value(costPriceMinor),
          salePriceMinor: Value(salePriceMinor),
          stockOnHand: Value(stockOnHand),
          isSynced: const Value(true),
        ),
      );
    }
  }

  Future<void> upsertSyncedCashbox({
    required int remoteCashboxId,
    required String uuid,
    required String code,
    required String name,
  }) async {
    final existing =
        await (select(cashboxes)..where(
              (c) => c.remoteId.equals(remoteCashboxId) | c.code.equals(code),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(cashboxes)..where((c) => c.id.equals(existing.id))).write(
        CashboxesCompanion(
          remoteId: Value(remoteCashboxId),
          name: Value(name),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(cashboxes).insert(
        CashboxesCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteCashboxId),
          code: code,
          name: name,
          isSynced: const Value(true),
        ),
      );
    }
  }

  Future<void> linkDefaultCashboxIfUnset(int remoteCashboxId) async {
    final all = await select(cashboxes).get();
    final alreadyLinked = all.any((c) => c.remoteId == remoteCashboxId);
    if (alreadyLinked || all.isEmpty) return;

    final unlinked = all.where((c) => c.remoteId == null).toList();
    if (unlinked.isEmpty) return;

    final target = unlinked.length == 1
        ? unlinked.first
        : unlinked.firstWhere(
            (c) => c.code.toUpperCase().contains('01'),
            orElse: () => unlinked.first,
          );

    await (update(cashboxes)..where((c) => c.id.equals(target.id))).write(
      CashboxesCompanion(
        remoteId: Value(remoteCashboxId),
        isSynced: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> markReminderDispatched({
    required String reminderUuid,
    required String? dispatchId,
    required String? channelId,
  }) async {
    await (update(
      appointmentReminders,
    )..where((r) => r.uuid.equals(reminderUuid))).write(
      AppointmentRemindersCompanion(
        status: const Value('dispatched'),
        dispatchId: Value(dispatchId),
        channelId: Value(channelId),
        sentAt: Value(DateTime.now()),
        isSynced: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> markAttachmentSynced({
    required String uuid,
    required int? remoteId,
  }) async {
    await (update(
      clinicalAttachments,
    )..where((a) => a.uuid.equals(uuid))).write(
      ClinicalAttachmentsCompanion(
        remoteId: remoteId != null ? Value(remoteId) : const Value.absent(),
        isSynced: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> linkEntityRemoteId({
    required String tableName,
    required String uuid,
    required int remoteId,
    int? remotePartyId,
  }) async {
    switch (tableName) {
      case 'patients':
        await (update(patients)..where((t) => t.uuid.equals(uuid))).write(
          PatientsCompanion(
            remoteId: Value(remoteId),
            isSynced: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
      case 'appointments':
        await (update(appointments)..where((t) => t.uuid.equals(uuid))).write(
          AppointmentsCompanion(
            remoteId: Value(remoteId),
            isSynced: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
      case 'providers':
        await (update(providers)..where((t) => t.uuid.equals(uuid))).write(
          ProvidersCompanion(
            remoteId: Value(remoteId),
            remotePartyId: Value(remotePartyId ?? remoteId),
            isSynced: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
      case 'services':
        await (update(services)..where((t) => t.uuid.equals(uuid))).write(
          ServicesCompanion(
            remoteId: Value(remoteId),
            isSynced: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
      case 'chairs':
        await (update(chairs)..where((t) => t.uuid.equals(uuid))).write(
          ChairsCompanion(
            remoteId: Value(remoteId),
            isSynced: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
    }
  }

  Future<void> upsertClinicSetting(String key, String value) async {
    await into(clinicSettings).insertOnConflictUpdate(
      ClinicSettingsCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deactivateByRemoteIds({
    required String scope,
    required List<int> remoteIds,
  }) async {
    if (remoteIds.isEmpty) return;
    final now = DateTime.now();
    switch (scope) {
      case 'providers':
        await (update(
          providers,
        )..where((p) => p.remoteId.isIn(remoteIds))).write(
          ProvidersCompanion(
            isActive: const Value(false),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      case 'services':
        await (update(
          services,
        )..where((s) => s.remoteId.isIn(remoteIds))).write(
          ServicesCompanion(
            isActive: const Value(false),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      case 'chairs':
        await (update(chairs)..where((c) => c.remoteId.isIn(remoteIds))).write(
          ChairsCompanion(
            isActive: const Value(false),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      case 'consumables':
        await (update(
          consumableItems,
        )..where((m) => m.remoteProductId.isIn(remoteIds))).write(
          ConsumableItemsCompanion(
            isActive: const Value(false),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      case 'cashboxes':
        await (update(
          cashboxes,
        )..where((c) => c.remoteId.isIn(remoteIds))).write(
          CashboxesCompanion(
            isActive: const Value(false),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    }
  }

  Future<Patient?> findPatientByUuidOrRemoteId({
    String? uuid,
    int? remoteId,
  }) async {
    if (uuid != null && uuid.isNotEmpty) {
      final byUuid = await (select(
        patients,
      )..where((p) => p.uuid.equals(uuid))).getSingleOrNull();
      if (byUuid != null) return byUuid;
    }
    if (remoteId != null) {
      return (select(
        patients,
      )..where((p) => p.remoteId.equals(remoteId))).getSingleOrNull();
    }
    return null;
  }

  Future<Provider?> findProviderByUuidOrRemoteId({
    String? uuid,
    int? remoteId,
  }) async {
    if (uuid != null && uuid.isNotEmpty) {
      final byUuid = await (select(
        providers,
      )..where((p) => p.uuid.equals(uuid))).getSingleOrNull();
      if (byUuid != null) return byUuid;
    }
    if (remoteId != null) {
      return (select(providers)..where(
            (p) =>
                p.remoteId.equals(remoteId) | p.remotePartyId.equals(remoteId),
          ))
          .getSingleOrNull();
    }
    return null;
  }

  Future<Chair?> findChairByUuidOrRemoteId({
    String? uuid,
    int? remoteId,
  }) async {
    if (uuid != null && uuid.isNotEmpty) {
      final byUuid = await (select(
        chairs,
      )..where((c) => c.uuid.equals(uuid))).getSingleOrNull();
      if (byUuid != null) return byUuid;
    }
    if (remoteId != null) {
      return (select(
        chairs,
      )..where((c) => c.remoteId.equals(remoteId))).getSingleOrNull();
    }
    return null;
  }

  Future<Service?> findServiceByUuidOrRemoteId({
    String? uuid,
    int? remoteId,
  }) async {
    if (uuid != null && uuid.isNotEmpty) {
      final byUuid = await (select(
        services,
      )..where((s) => s.uuid.equals(uuid))).getSingleOrNull();
      if (byUuid != null) return byUuid;
    }
    if (remoteId != null) {
      return (select(
        services,
      )..where((s) => s.remoteId.equals(remoteId))).getSingleOrNull();
    }
    return null;
  }

  Future<List<Patient>> listConflictPatients() {
    return (select(patients)..where((p) => p.needsReview.equals(true))).get();
  }

  Future<List<Appointment>> listConflictAppointments() {
    return (select(
      appointments,
    )..where((a) => a.needsReview.equals(true))).get();
  }

  Future<void> resolvePatientConflict(
    int patientId, {
    required bool keepLocal,
  }) async {
    await (update(patients)..where((p) => p.id.equals(patientId))).write(
      PatientsCompanion(
        needsReview: const Value(false),
        isSynced: Value(!keepLocal),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> resolveAppointmentConflict(
    int appointmentId, {
    required bool keepLocal,
  }) async {
    await (update(
      appointments,
    )..where((a) => a.id.equals(appointmentId))).write(
      AppointmentsCompanion(
        needsReview: const Value(false),
        isSynced: Value(!keepLocal),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Inbound bootstrap patient upsert with conflict guard (`SCL-T29`).
  Future<void> upsertInboundPatient({
    required int remoteId,
    required String uuid,
    required String patientCode,
    required String nameAr,
    String? nameEn,
    required String phone,
    String gender = 'male',
    String source = 'online',
  }) async {
    final existing =
        await (select(patients)
              ..where((p) => p.uuid.equals(uuid) | p.remoteId.equals(remoteId)))
            .getSingleOrNull();

    if (existing != null) {
      if (!existing.isSynced) {
        await (update(patients)..where((p) => p.id.equals(existing.id))).write(
          PatientsCompanion(
            needsReview: const Value(true),
            remoteId: Value(remoteId),
          ),
        );
        return;
      }
      await (update(patients)..where((p) => p.id.equals(existing.id))).write(
        PatientsCompanion(
          remoteId: Value(remoteId),
          nameAr: Value(nameAr),
          nameEn: Value(nameEn),
          phone: Value(phone),
          gender: Value(gender),
          source: Value(source),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(patients).insert(
        PatientsCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteId),
          patientCode: patientCode,
          nameAr: nameAr,
          nameEn: Value(nameEn),
          phone: phone,
          gender: Value(gender),
          source: Value(source),
          isSynced: const Value(true),
        ),
      );
    }
  }

  /// Inbound bootstrap appointment upsert with conflict guard (`SCL-T29`).
  Future<void> upsertInboundAppointment({
    required int remoteId,
    required String uuid,
    required int patientId,
    required int providerId,
    int? chairId,
    int? serviceId,
    required DateTime startAt,
    required DateTime endAt,
    required int durationMin,
    String visitType = 'first_visit',
    String status = 'scheduled',
    String source = 'online',
    String? notes,
  }) async {
    final existing =
        await (select(appointments)
              ..where((a) => a.uuid.equals(uuid) | a.remoteId.equals(remoteId)))
            .getSingleOrNull();

    if (existing != null) {
      if (!existing.isSynced) {
        await (update(
          appointments,
        )..where((a) => a.id.equals(existing.id))).write(
          AppointmentsCompanion(
            needsReview: const Value(true),
            remoteId: Value(remoteId),
          ),
        );
        return;
      }
      await (update(
        appointments,
      )..where((a) => a.id.equals(existing.id))).write(
        AppointmentsCompanion(
          remoteId: Value(remoteId),
          patientId: Value(patientId),
          providerId: Value(providerId),
          chairId: Value(chairId),
          serviceId: Value(serviceId),
          startAt: Value(startAt),
          endAt: Value(endAt),
          durationMin: Value(durationMin),
          visitType: Value(visitType),
          status: Value(status),
          source: Value(source),
          notes: Value(notes),
          isSynced: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await into(appointments).insert(
        AppointmentsCompanion.insert(
          uuid: uuid,
          remoteId: Value(remoteId),
          patientId: patientId,
          providerId: providerId,
          chairId: Value(chairId),
          serviceId: Value(serviceId),
          startAt: startAt,
          endAt: endAt,
          durationMin: durationMin,
          visitType: Value(visitType),
          status: Value(status),
          source: Value(source),
          notes: Value(notes),
          isSynced: const Value(true),
        ),
      );
    }
  }
}
