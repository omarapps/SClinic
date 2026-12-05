// ignore_for_file: prefer_initializing_formals
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../data/local/database.dart';

/// Applies incoming SClinic LAN delta events idempotently inside `db.transaction` (`SCL-T32`).
class LanDeltaApplier {
  const LanDeltaApplier(this._db);

  final AppDatabase _db;

  /// Applies [event] if `event_uuid` has not already been processed.
  /// Returns `true` if applied, `false` if duplicate/already seen.
  Future<bool> applyEvent(Map<String, dynamic> event) async {
    final eventUuid = event['event_uuid']?.toString() ?? '';
    final originNodeId = event['origin_node_id']?.toString() ?? '';
    final entityType = event['entity_type']?.toString() ?? '';
    final entityUuid = event['entity_uuid']?.toString() ?? '';
    final operation = event['operation']?.toString() ?? 'upsert';
    final masterSeqId = (event['master_seq_id'] as num?)?.toInt();
    final payload = event['payload'] is Map
        ? Map<String, dynamic>.from(event['payload'] as Map)
        : <String, dynamic>{};

    if (eventUuid.isEmpty || entityType.isEmpty || entityUuid.isEmpty) {
      return false;
    }

    return _db.transaction(() async {
      final existingEvent = await (_db.select(_db.lanSyncEvents)
            ..where((e) => e.eventUuid.equals(eventUuid)))
          .getSingleOrNull();
      if (existingEvent != null) {
        return false;
      }

      if (operation == 'upsert') {
        await _applyUpsert(entityType, entityUuid, payload);
      }

      await _db.into(_db.lanSyncEvents).insert(
            LanSyncEventsCompanion.insert(
              masterSeqId: Value(masterSeqId),
              eventUuid: eventUuid,
              originNodeId: originNodeId,
              entityType: entityType,
              entityUuid: entityUuid,
              operation: operation,
              payloadJson: jsonEncode(payload),
              isSyncedToMaster: const Value(true),
            ),
            mode: InsertMode.insertOrIgnore,
          );

      if (masterSeqId != null) {
        await _db.syncDao.setSyncState(
          'lan_last_seq',
          masterSeqId.toString(),
        );
      }

      return true;
    });
  }

  Future<void> _applyUpsert(
    String entityType,
    String entityUuid,
    Map<String, dynamic> payload,
  ) async {
    switch (entityType) {
      case 'patient':
        final existing = await (_db.select(_db.patients)
              ..where((p) => p.uuid.equals(entityUuid)))
            .getSingleOrNull();
        if (existing == null) {
          await _db.into(_db.patients).insert(
                PatientsCompanion.insert(
                  uuid: entityUuid,
                  patientCode: (payload['patient_code'] ?? entityUuid).toString(),
                  nameAr: (payload['name_ar'] ?? '').toString(),
                  nameEn: Value(payload['name_en']?.toString()),
                  phone: (payload['phone'] ?? '').toString(),
                  gender: Value((payload['gender'] ?? 'male').toString()),
                  status: Value((payload['status'] ?? 'active').toString()),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        } else {
          await (_db.update(_db.patients)
                ..where((p) => p.id.equals(existing.id)))
              .write(
            PatientsCompanion(
              nameAr: Value(payload['name_ar']?.toString() ?? existing.nameAr),
              phone: Value(payload['phone']?.toString() ?? existing.phone),
              status: Value(payload['status']?.toString() ?? existing.status),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }

      case 'provider':
        final code = payload['code']?.toString() ?? entityUuid;
        final existing = await (_db.select(_db.providers)
              ..where((p) => p.uuid.equals(entityUuid) | p.code.equals(code)))
            .getSingleOrNull();
        if (existing == null) {
          await _db.into(_db.providers).insert(
                ProvidersCompanion.insert(
                  uuid: entityUuid,
                  code: code,
                  nameAr: (payload['name_ar'] ?? '').toString(),
                  nameEn: Value(payload['name_en']?.toString()),
                  specialty: Value(
                    (payload['specialty'] ?? 'general_dentistry').toString(),
                  ),
                  consultationFeeMinor: Value(
                    (payload['consultation_fee_minor'] as num?)?.toInt() ?? 0,
                  ),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }

      case 'chair':
        final code = payload['code']?.toString() ?? entityUuid;
        final existing = await (_db.select(_db.chairs)
              ..where((c) => c.uuid.equals(entityUuid) | c.code.equals(code)))
            .getSingleOrNull();
        if (existing == null) {
          await _db.into(_db.chairs).insert(
                ChairsCompanion.insert(
                  uuid: entityUuid,
                  code: code,
                  nameAr: (payload['name_ar'] ?? '').toString(),
                  kind: Value((payload['kind'] ?? 'dental_chair').toString()),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }

      case 'appointment':
        final patient = await _db.syncDao.findPatientByUuidOrRemoteId(
          uuid: payload['patient_uuid']?.toString(),
          remoteId: (payload['patient_id'] as num?)?.toInt(),
        );
        final provider = await _db.syncDao.findProviderByUuidOrRemoteId(
          uuid: payload['provider_uuid']?.toString(),
          remoteId: (payload['provider_id'] as num?)?.toInt(),
        );
        if (patient == null || provider == null) return;
        final startAt =
            DateTime.tryParse((payload['start_at'] ?? '').toString()) ??
                DateTime.now();
        final durationMin = (payload['duration_min'] as num?)?.toInt() ?? 30;
        final endAt =
            DateTime.tryParse((payload['end_at'] ?? '').toString()) ??
                startAt.add(Duration(minutes: durationMin));

        final existing = await (_db.select(_db.appointments)
              ..where((a) => a.uuid.equals(entityUuid)))
            .getSingleOrNull();
        if (existing == null) {
          await _db.into(_db.appointments).insert(
                AppointmentsCompanion.insert(
                  uuid: entityUuid,
                  patientId: patient.id,
                  providerId: provider.id,
                  startAt: startAt,
                  endAt: endAt,
                  durationMin: durationMin,
                  status: Value((payload['status'] ?? 'scheduled').toString()),
                  visitType: Value(
                    (payload['visit_type'] ?? 'first_visit').toString(),
                  ),
                  notes: Value(payload['notes']?.toString()),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        } else {
          await (_db.update(_db.appointments)
                ..where((a) => a.id.equals(existing.id)))
              .write(
            AppointmentsCompanion(
              startAt: Value(startAt),
              endAt: Value(endAt),
              durationMin: Value(durationMin),
              status: Value(payload['status']?.toString() ?? existing.status),
              notes: Value(payload['notes']?.toString() ?? existing.notes),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }

      case 'visit':
        final patient = await _db.syncDao.findPatientByUuidOrRemoteId(
          uuid: payload['patient_uuid']?.toString(),
          remoteId: (payload['patient_id'] as num?)?.toInt(),
        );
        if (patient == null) return;
        final existing = await (_db.select(_db.visits)
              ..where((v) => v.uuid.equals(entityUuid)))
            .getSingleOrNull();
        final arrivedAt =
            DateTime.tryParse((payload['arrived_at'] ?? '').toString()) ??
                DateTime.now();
        if (existing == null) {
          await _db.into(_db.visits).insert(
                VisitsCompanion.insert(
                  uuid: entityUuid,
                  patientId: patient.id,
                  arrivedAt: arrivedAt,
                  queueNumber: (payload['queue_number'] as num?)?.toInt() ?? 1,
                  status: Value((payload['status'] ?? 'waiting').toString()),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        } else {
          await (_db.update(_db.visits)..where((v) => v.id.equals(existing.id)))
              .write(
            VisitsCompanion(
              status: Value(payload['status']?.toString() ?? existing.status),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }

      case 'tooth_record':
        final patient = await _db.syncDao.findPatientByUuidOrRemoteId(
          uuid: payload['patient_uuid']?.toString(),
          remoteId: (payload['patient_id'] as num?)?.toInt(),
        );
        final toothNum = (payload['tooth_number'] as num?)?.toInt();
        if (patient == null || toothNum == null) return;
        final existing = await (_db.select(_db.toothRecords)
              ..where(
                (t) =>
                    t.patientId.equals(patient.id) &
                    t.toothNumber.equals(toothNum),
              ))
            .getSingleOrNull();
        if (existing == null) {
          await _db.into(_db.toothRecords).insert(
                ToothRecordsCompanion.insert(
                  uuid: entityUuid,
                  patientId: patient.id,
                  toothNumber: toothNum,
                  toothStatus: Value(
                    (payload['tooth_status'] ?? 'sound').toString(),
                  ),
                  surfacesJson: Value(
                    (payload['surfaces_json'] ??
                            '{"m":"sound","o":"sound","d":"sound","b":"sound","l":"sound"}')
                        .toString(),
                  ),
                  notes: Value(payload['notes']?.toString()),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        } else {
          await (_db.update(_db.toothRecords)
                ..where((t) => t.id.equals(existing.id)))
              .write(
            ToothRecordsCompanion(
              toothStatus: Value(
                payload['tooth_status']?.toString() ?? existing.toothStatus,
              ),
              surfacesJson: Value(
                payload['surfaces_json']?.toString() ?? existing.surfacesJson,
              ),
              notes: Value(payload['notes']?.toString() ?? existing.notes),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }

      case 'cloud_outbox_relay':
        final linked = await _db.syncDao.isCloudLinked();
        if (linked) {
          final relayType = payload['relay_entity_type']?.toString() ?? '';
          final relayPayload = payload['payload'] is Map
              ? Map<String, dynamic>.from(payload['payload'] as Map)
              : <String, dynamic>{};
          if (relayType.isNotEmpty) {
            await _db.syncDao.enqueueOutbox(
              entityType: relayType,
              entityUuid: entityUuid,
              payload: relayPayload,
            );
          }
        }

      default:
        break;
    }
  }
}
