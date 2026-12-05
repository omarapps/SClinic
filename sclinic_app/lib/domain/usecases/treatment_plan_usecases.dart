import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../core/utils/auto_code_generator.dart';
import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';
import '../services/fee_calculator.dart';

class PlanLineDraft {
  const PlanLineDraft({
    required this.serviceId,
    this.laterality = Laterality.na,
    this.toothUniversalKey,
    this.surfacesMap,
    this.description,
    this.quantity = 1,
    required this.unitFeeMinor,
    this.discountMinor = 0,
    this.labFeeMinor = 0,
    this.notes,
  });

  final int serviceId;
  final Laterality laterality;
  final String? toothUniversalKey;
  final Map<String, String>? surfacesMap;
  final String? description;
  final int quantity;
  final int unitFeeMinor;
  final int discountMinor;
  final int labFeeMinor;
  final String? notes;
}

class CreateTreatmentPlanInput {
  const CreateTreatmentPlanInput({
    required this.patientId,
    required this.providerId,
    this.title,
    this.diagnosis,
    this.fundingType = FundingType.cash,
    this.planDiscountMinor = 0,
    this.discountBearer = DiscountBearer.proRata,
    this.notes,
    required this.lines,
    this.actorUserId,
  });

  final int patientId;
  final int providerId;
  final String? title;
  final String? diagnosis;
  final FundingType fundingType;
  final int planDiscountMinor;
  final DiscountBearer discountBearer;
  final String? notes;
  final List<PlanLineDraft> lines;
  final int? actorUserId;
}

class CreateTreatmentPlanUseCase {
  const CreateTreatmentPlanUseCase({
    required this._db,
    required this._clinicalDao,
    required this._setupDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final ClinicSetupDao _setupDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<TreatmentPlan> call(CreateTreatmentPlanInput input) async {
    if (input.lines.isEmpty) {
      throw ArgumentError('خطة العلاج يجب أن تحتوي على إجراء واحد على الأقل');
    }

    final patient = await _clinicalDao.getPatientById(input.patientId);
    if (patient == null) {
      throw StateError('Patient #${input.patientId} not found');
    }
    final provider = await _setupDao.getProviderById(input.providerId);
    if (provider == null) {
      throw StateError('Provider #${input.providerId} not found');
    }

    final breakdown = FeeCalculator.calculatePlan(
      lines: input.lines
          .map(
            (l) => FeeLineInput(
              unitFeeMinor: l.unitFeeMinor,
              quantity: l.quantity,
              lineDiscountMinor: l.discountMinor,
              labFeeMinor: l.labFeeMinor,
            ),
          )
          .toList(),
      planDiscountMinor: input.planDiscountMinor,
    );

    final planUuid = _uuid.v4();
    final planCode = AutoCodeGenerator.planCode();

    final planId = await _db.transaction(() async {
      final id = await _clinicalDao.insertTreatmentPlan(
        TreatmentPlansCompanion.insert(
          uuid: planUuid,
          patientId: input.patientId,
          providerId: input.providerId,
          fundingType: Value(input.fundingType.dbValue),
          planCode: planCode,
          title: Value(input.title),
          diagnosis: Value(input.diagnosis),
          totalFeeMinor: Value(breakdown.grossTotalMinor - breakdown.lineDiscountsMinor),
          discountMinor: Value(input.planDiscountMinor),
          discountBearer: Value(input.discountBearer.dbValue),
          status: Value(TreatmentPlanStatus.draft.dbValue),
          notes: Value(input.notes),
        ),
      );

      final outboxLines = <Map<String, dynamic>>[];
      for (var i = 0; i < input.lines.length; i++) {
        final draft = input.lines[i];
        final lineCalc = breakdown.lines[i];
        final lineUuid = _uuid.v4();
        final service = await _setupDao.getServiceById(draft.serviceId);
        await _clinicalDao.insertTreatmentLine(
          TreatmentLinesCompanion.insert(
            uuid: lineUuid,
            planId: id,
            serviceId: draft.serviceId,
            laterality: Value(draft.laterality.dbValue),
            toothUniversalKey: Value(draft.toothUniversalKey),
            toothJson: Value(
              draft.surfacesMap != null ? jsonEncode(draft.surfacesMap) : null,
            ),
            description: Value(draft.description ?? service?.nameAr),
            quantity: Value(draft.quantity),
            unitFeeMinor: Value(draft.unitFeeMinor),
            discountMinor: Value(draft.discountMinor),
            totalFeeMinor: Value(lineCalc.grossMinor - lineCalc.lineDiscountMinor),
            labFeeMinor: Value(lineCalc.labFeeMinor),
            lineOrder: Value(i + 1),
            status: Value(TreatmentLineStatus.planned.dbValue),
            notes: Value(draft.notes),
          ),
        );
        outboxLines.add({
          'line_uuid': lineUuid,
          'service_remote_id': service?.remoteId,
          'tooth_universal_key': draft.toothUniversalKey,
          'tooth_json': draft.surfacesMap,
          'quantity': draft.quantity,
          'unit_fee_minor': draft.unitFeeMinor,
          'discount_minor': draft.discountMinor,
          'total_fee_minor': lineCalc.grossMinor - lineCalc.lineDiscountMinor,
          'line_order': i + 1,
          'status': TreatmentLineStatus.planned.dbValue,
        });
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.treatment_plan_upsert',
        entityUuid: planUuid,
        payload: {
          'client_uuid': planUuid,
          'event_type': 'clinic.treatment_plan_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'plan_uuid': planUuid,
            'patient_uuid': patient.uuid,
            'provider_remote_id': provider.remoteId,
            'plan_code': planCode,
            'title': input.title,
            'diagnosis': input.diagnosis,
            'status': TreatmentPlanStatus.draft.dbValue,
            'revision': 1,
            'total_fee_minor':
                breakdown.grossTotalMinor - breakdown.lineDiscountsMinor,
            'discount_minor': input.planDiscountMinor,
            'lines': outboxLines,
          },
        },
      );

      if (input.actorUserId != null) {
        await _auditLogger.log(
          userId: input.actorUserId!,
          action: 'treatment_plan.created',
          entityType: 'treatment_plan',
          entityId: id,
          details: {'plan_code': planCode, 'lines': input.lines.length},
        );
      }
      return id;
    });

    return (await _clinicalDao.getTreatmentPlanById(planId))!;
  }
}

class ApproveTreatmentPlanUseCase {
  const ApproveTreatmentPlanUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  Future<TreatmentPlan> call({
    required int planId,
    int? actorUserId,
  }) async {
    final plan = await _clinicalDao.getTreatmentPlanById(planId);
    if (plan == null) throw StateError('TreatmentPlan #$planId not found');
    final patient = await _clinicalDao.getPatientById(plan.patientId);
    final now = DateTime.now();

    await _db.transaction(() async {
      await _clinicalDao.updateTreatmentPlan(
        plan.id,
        TreatmentPlansCompanion(
          status: Value(TreatmentPlanStatus.active.dbValue),
          approvedAt: Value(now),
          isSynced: const Value(false),
          updatedAt: Value(now),
        ),
      );

      final netPlan =
          (plan.totalFeeMinor - plan.discountMinor).clamp(0, plan.totalFeeMinor);
      if (patient != null) {
        await _clinicalDao.updatePatient(
          patient.id,
          PatientsCompanion(
            balanceMinor: Value(patient.balanceMinor + netPlan),
            updatedAt: Value(now),
          ),
        );
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.treatment_plan_upsert',
        entityUuid: plan.uuid,
        payload: {
          'client_uuid': plan.uuid,
          'event_type': 'clinic.treatment_plan_upsert',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'plan_uuid': plan.uuid,
            'patient_uuid': patient?.uuid,
            'plan_code': plan.planCode,
            'status': TreatmentPlanStatus.active.dbValue,
            'revision': plan.revision,
            'approved_at': now.toUtc().toIso8601String(),
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'treatment_plan.approved',
          entityType: 'treatment_plan',
          entityId: plan.id,
        );
      }
    });

    return (await _clinicalDao.getTreatmentPlanById(plan.id))!;
  }
}

/// Enforces `ADR-SCL-08`: Modifying an approved/active plan creates a new
/// revision (`revision + 1`) instead of mutating the signed plan in place.
class ReviseTreatmentPlanUseCase {
  const ReviseTreatmentPlanUseCase({
    required this._db,
    required this._clinicalDao,
    required this._setupDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final ClinicSetupDao _setupDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<TreatmentPlan> call({
    required int existingPlanId,
    required List<PlanLineDraft> newLines,
    int planDiscountMinor = 0,
    String? title,
    String? diagnosis,
    String? notes,
    int? actorUserId,
  }) async {
    final oldPlan = await _clinicalDao.getTreatmentPlanById(existingPlanId);
    if (oldPlan == null) {
      throw StateError('TreatmentPlan #$existingPlanId not found');
    }
    if (newLines.isEmpty) {
      throw ArgumentError('يجب أن تحتوي النسخة الجديدة على إجراء واحد على الأقل');
    }

    final breakdown = FeeCalculator.calculatePlan(
      lines: newLines
          .map(
            (l) => FeeLineInput(
              unitFeeMinor: l.unitFeeMinor,
              quantity: l.quantity,
              lineDiscountMinor: l.discountMinor,
              labFeeMinor: l.labFeeMinor,
            ),
          )
          .toList(),
      planDiscountMinor: planDiscountMinor,
    );

    final patient = await _clinicalDao.getPatientById(oldPlan.patientId);
    final newRevision = oldPlan.revision + 1;
    final newUuid = _uuid.v4();
    final newCode = '${oldPlan.planCode.split('-R').first}-R$newRevision';

    final newPlanId = await _db.transaction(() async {
      // Cancel superseded plan if it was still draft/active
      if (oldPlan.status == TreatmentPlanStatus.draft.dbValue ||
          oldPlan.status == TreatmentPlanStatus.active.dbValue) {
        await _clinicalDao.updateTreatmentPlan(
          oldPlan.id,
          TreatmentPlansCompanion(
            status: Value(TreatmentPlanStatus.cancelled.dbValue),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      final id = await _clinicalDao.insertTreatmentPlan(
        TreatmentPlansCompanion.insert(
          uuid: newUuid,
          patientId: oldPlan.patientId,
          providerId: oldPlan.providerId,
          fundingType: Value(oldPlan.fundingType),
          planCode: newCode,
          title: Value(title ?? oldPlan.title),
          diagnosis: Value(diagnosis ?? oldPlan.diagnosis),
          totalFeeMinor:
              Value(breakdown.grossTotalMinor - breakdown.lineDiscountsMinor),
          discountMinor: Value(planDiscountMinor),
          discountBearer: Value(oldPlan.discountBearer),
          status: Value(TreatmentPlanStatus.draft.dbValue),
          revision: Value(newRevision),
          parentPlanId: Value(oldPlan.id),
          notes: Value(notes ?? oldPlan.notes),
        ),
      );

      for (var i = 0; i < newLines.length; i++) {
        final draft = newLines[i];
        final lineCalc = breakdown.lines[i];
        final service = await _setupDao.getServiceById(draft.serviceId);
        await _clinicalDao.insertTreatmentLine(
          TreatmentLinesCompanion.insert(
            uuid: _uuid.v4(),
            planId: id,
            serviceId: draft.serviceId,
            laterality: Value(draft.laterality.dbValue),
            toothUniversalKey: Value(draft.toothUniversalKey),
            toothJson: Value(
              draft.surfacesMap != null ? jsonEncode(draft.surfacesMap) : null,
            ),
            description: Value(draft.description ?? service?.nameAr),
            quantity: Value(draft.quantity),
            unitFeeMinor: Value(draft.unitFeeMinor),
            discountMinor: Value(draft.discountMinor),
            totalFeeMinor:
                Value(lineCalc.grossMinor - lineCalc.lineDiscountMinor),
            labFeeMinor: Value(lineCalc.labFeeMinor),
            lineOrder: Value(i + 1),
            status: Value(TreatmentLineStatus.planned.dbValue),
          ),
        );
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.treatment_plan_upsert',
        entityUuid: newUuid,
        payload: {
          'client_uuid': newUuid,
          'event_type': 'clinic.treatment_plan_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'plan_uuid': newUuid,
            'patient_uuid': patient?.uuid,
            'plan_code': newCode,
            'revision': newRevision,
            'status': TreatmentPlanStatus.draft.dbValue,
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'treatment_plan.revised',
          entityType: 'treatment_plan',
          entityId: id,
          details: {'from_plan_id': oldPlan.id, 'revision': newRevision},
        );
      }
      return id;
    });

    return (await _clinicalDao.getTreatmentPlanById(newPlanId))!;
  }
}

class CompleteTreatmentLineUseCase {
  const CompleteTreatmentLineUseCase({
    required this._db,
    required this._clinicalDao,
    required this._setupDao,
    required this._bookingDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final ClinicSetupDao _setupDao;
  final BookingDao _bookingDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<TreatmentLine> call({
    required int lineId,
    int? visitId,
    int? actorUserId,
  }) async {
    final line = await _clinicalDao.getTreatmentLineById(lineId);
    if (line == null) throw StateError('TreatmentLine #$lineId not found');
    final plan = await _clinicalDao.getTreatmentPlanById(line.planId);
    if (plan == null) throw StateError('TreatmentPlan #${line.planId} not found');
    final service = await _setupDao.getServiceById(line.serviceId);
    final now = DateTime.now();

    await _db.transaction(() async {
      await _clinicalDao.updateTreatmentLine(
        line.id,
        TreatmentLinesCompanion(
          status: Value(TreatmentLineStatus.completed.dbValue),
          visitId: Value(visitId),
          completedAt: Value(now),
          completedByUserId: Value(actorUserId),
          isSynced: const Value(false),
          updatedAt: Value(now),
        ),
      );

      // Check if all lines in plan are completed -> mark plan completed
      final lines = await _clinicalDao.listTreatmentLines(plan.id);
      final allDone = lines.every(
        (l) =>
            l.status == TreatmentLineStatus.completed.dbValue ||
            l.status == TreatmentLineStatus.cancelled.dbValue,
      );
      if (allDone) {
        await _clinicalDao.updateTreatmentPlan(
          plan.id,
          TreatmentPlansCompanion(
            status: Value(TreatmentPlanStatus.completed.dbValue),
            updatedAt: Value(now),
          ),
        );
      }

      // Auto-create 6-month recall if service triggers recall
      if (service != null && service.triggersRecall) {
        final months = service.recallMonths;
        await _bookingDao.insertRecall(
          RecallsCompanion.insert(
            uuid: _uuid.v4(),
            patientId: plan.patientId,
            providerId: Value(plan.providerId),
            serviceId: Value(service.id),
            dueDate: DateTime(now.year, now.month + months, now.day),
            reason: 'متابعة دورية — ${service.nameAr}',
          ),
        );
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.treatment_plan_upsert',
        entityUuid: plan.uuid,
        payload: {
          'client_uuid': plan.uuid,
          'event_type': 'clinic.treatment_plan_upsert',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'plan_uuid': plan.uuid,
            'completed_line_uuid': line.uuid,
            'completed_at': now.toUtc().toIso8601String(),
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'treatment_line.completed',
          entityType: 'treatment_line',
          entityId: line.id,
        );
      }
    });

    return (await _clinicalDao.getTreatmentLineById(line.id))!;
  }
}
