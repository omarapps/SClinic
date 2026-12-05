import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

class UpsertMedicalHistoryInput {
  const UpsertMedicalHistoryInput({
    required this.patientId,
    this.chronicDiseases = const [],
    this.allergies = const [],
    this.currentMedications = const [],
    this.familyHistory = const [],
    this.surgicalHistory = const [],
    this.pregnancy = false,
    this.smoker = SmokerStatus.never,
    this.diabetesStatus = DiabetesStatus.none,
    this.lastHba1c,
    this.onAnticoagulants = false,
    this.bloodPressure,
    this.heartRate,
    this.asaStatus = AsaStatus.i,
    this.precautions,
    this.actorUserId,
  });

  final int patientId;
  final List<String> chronicDiseases;
  final List<String> allergies;
  final List<String> currentMedications;
  final List<String> familyHistory;
  final List<String> surgicalHistory;
  final bool pregnancy;
  final SmokerStatus smoker;
  final DiabetesStatus diabetesStatus;
  final double? lastHba1c;
  final bool onAnticoagulants;
  final String? bloodPressure;
  final int? heartRate;
  final AsaStatus asaStatus;
  final String? precautions;
  final int? actorUserId;
}

class MedicalHistoryAlertEvaluator {
  static List<String> extractAlerts(MedicalHistory? history) {
    if (history == null) return const [];
    final alerts = <String>[];
    if (history.onAnticoagulants) {
      alerts.add('يتناول مسيلات للدم (Anticoagulants) — خطر نزيف!');
    }
    try {
      final allergies = jsonDecode(history.allergiesJson);
      if (allergies is List && allergies.isNotEmpty) {
        alerts.add('حساسية دوائية/طبية: ${allergies.join('، ')}');
      }
    } catch (_) {}
    if (history.diabetesStatus != DiabetesStatus.none.dbValue) {
      final hba1c =
          history.lastHba1c != null ? ' (HbA1c: ${history.lastHba1c})' : '';
      alerts.add('مريض سكري (${history.diabetesStatus})$hba1c');
    } else if ((history.lastHba1c ?? 0) >= 7.0) {
      alerts.add('تراكمي السكر مرتفع (HbA1c: ${history.lastHba1c})');
    }
    if (history.pregnancy) {
      alerts.add('حمل — مراعاة الأشعة والأدوية الآمنة');
    }
    if (history.asaStatus == AsaStatus.iii.dbValue ||
        history.asaStatus == AsaStatus.iv.dbValue ||
        history.asaStatus == AsaStatus.v.dbValue ||
        history.asaStatus == AsaStatus.vi.dbValue) {
      alerts.add('تصنيف خطورة مرتفع (ASA ${history.asaStatus})');
    }
    if (history.precautions != null && history.precautions!.trim().isNotEmpty) {
      alerts.add('تنبيه: ${history.precautions!.trim()}');
    }
    return alerts;
  }
}

class UpsertMedicalHistoryUseCase {
  const UpsertMedicalHistoryUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<MedicalHistory> call(UpsertMedicalHistoryInput input) async {
    final patient = await _clinicalDao.getPatientById(input.patientId);
    if (patient == null) {
      throw StateError('Patient #${input.patientId} not found');
    }
    final existing = await _clinicalDao.getMedicalHistory(input.patientId);
    final uuid = existing?.uuid ?? _uuid.v4();

    await _db.transaction(() async {
      await _clinicalDao.upsertMedicalHistory(
        MedicalHistoriesCompanion.insert(
          id: existing != null ? Value(existing.id) : const Value.absent(),
          uuid: uuid,
          patientId: input.patientId,
          chronicDiseasesJson: Value(jsonEncode(input.chronicDiseases)),
          allergiesJson: Value(jsonEncode(input.allergies)),
          currentMedicationsJson: Value(jsonEncode(input.currentMedications)),
          familyHistoryJson: Value(jsonEncode(input.familyHistory)),
          surgicalHistoryJson: Value(jsonEncode(input.surgicalHistory)),
          pregnancy: Value(input.pregnancy),
          smoker: Value(input.smoker.dbValue),
          diabetesStatus: Value(input.diabetesStatus.dbValue),
          lastHba1c: Value(input.lastHba1c),
          onAnticoagulants: Value(input.onAnticoagulants),
          bloodPressure: Value(input.bloodPressure),
          heartRate: Value(input.heartRate),
          asaStatus: Value(input.asaStatus.dbValue),
          precautions: Value(input.precautions),
          updatedByUserId: Value(input.actorUserId),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.medical_history_upsert',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.medical_history_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'patient_uuid': patient.uuid,
            'chronic_diseases': input.chronicDiseases,
            'allergies': input.allergies,
            'current_medications': input.currentMedications,
            'family_history': input.familyHistory,
            'surgical_history': input.surgicalHistory,
            'pregnancy': input.pregnancy,
            'smoker': input.smoker.dbValue,
            'diabetes_status': input.diabetesStatus.dbValue,
            'last_hba1c': input.lastHba1c,
            'on_anticoagulants': input.onAnticoagulants,
            'blood_pressure': input.bloodPressure,
            'heart_rate': input.heartRate,
            'asa_status': input.asaStatus.dbValue,
            'precautions': input.precautions,
          },
        },
      );

      if (input.actorUserId != null) {
        await _auditLogger.log(
          userId: input.actorUserId!,
          action: 'medical_history.upserted',
          entityType: 'patient',
          entityId: patient.id,
        );
      }
    });

    return (await _clinicalDao.getMedicalHistory(input.patientId))!;
  }
}
