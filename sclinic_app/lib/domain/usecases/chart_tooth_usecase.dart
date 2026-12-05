import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/services/outbox_enqueuer.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

/// Upserts a tooth's FDI odontogram record (`ADR-SCL-04`) and enqueues
/// `clinic.tooth_chart_upsert` atomically.
class ChartToothUseCase {
  const ChartToothUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;

  static const _uuid = Uuid();

  static bool isValidFdiTooth(int toothNumber) {
    final perm = (toothNumber >= 11 && toothNumber <= 18) ||
        (toothNumber >= 21 && toothNumber <= 28) ||
        (toothNumber >= 31 && toothNumber <= 38) ||
        (toothNumber >= 41 && toothNumber <= 48);
    final prim = (toothNumber >= 51 && toothNumber <= 55) ||
        (toothNumber >= 61 && toothNumber <= 65) ||
        (toothNumber >= 71 && toothNumber <= 75) ||
        (toothNumber >= 81 && toothNumber <= 85);
    return perm || prim;
  }

  static bool isPrimaryTooth(int toothNumber) => toothNumber >= 51;

  Future<ToothRecord> call({
    required int patientId,
    required int toothNumber,
    required ToothStatus toothStatus,
    required Map<String, String> surfaces,
    bool? isPresent,
    String? notes,
  }) async {
    if (!isValidFdiTooth(toothNumber)) {
      throw ArgumentError('رقم السن FDI غير صالح: $toothNumber');
    }
    final patient = await _clinicalDao.getPatientById(patientId);
    if (patient == null) {
      throw StateError('Patient #$patientId not found');
    }

    final normalizedSurfaces = <String, String>{
      'm': surfaces['m'] ?? 'sound',
      'o': surfaces['o'] ?? 'sound',
      'd': surfaces['d'] ?? 'sound',
      'b': surfaces['b'] ?? 'sound',
      'l': surfaces['l'] ?? 'sound',
    };

    final present = isPresent ??
        (toothStatus != ToothStatus.missing &&
            toothStatus != ToothStatus.extracted);
    final now = DateTime.now();
    final eventUuid = _uuid.v4();

    await _db.transaction(() async {
      await _clinicalDao.upsertToothRecord(
        ToothRecordsCompanion.insert(
          uuid: _uuid.v4(),
          patientId: patientId,
          toothNumber: toothNumber,
          isPresent: Value(present),
          isPrimary: Value(isPrimaryTooth(toothNumber)),
          surfacesJson: Value(jsonEncode(normalizedSurfaces)),
          toothStatus: Value(toothStatus.dbValue),
          notes: Value(notes),
          chartedAt: Value(now),
          isSynced: const Value(false),
        ),
      );

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.tooth_chart_upsert',
        entityUuid: eventUuid,
        payload: {
          'client_uuid': eventUuid,
          'event_type': 'clinic.tooth_chart_upsert',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'patient_uuid': patient.uuid,
            'teeth': [
              {
                'tooth_number': toothNumber,
                'is_present': present,
                'is_primary': isPrimaryTooth(toothNumber),
                'surfaces': normalizedSurfaces,
                'tooth_status': toothStatus.dbValue,
                'notes': notes,
                'charted_at': now.toUtc().toIso8601String(),
              },
            ],
          },
        },
      );
    });

    return (await _clinicalDao.getToothRecord(patientId, toothNumber))!;
  }
}
