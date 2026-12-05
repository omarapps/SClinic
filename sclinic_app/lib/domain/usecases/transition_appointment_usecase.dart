import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';
import '../services/appointment_conflict_engine.dart';

class InvalidAppointmentTransitionException implements Exception {
  const InvalidAppointmentTransitionException(this.message);
  final String message;

  @override
  String toString() => 'InvalidAppointmentTransitionException: $message';
}

class TransitionAppointmentResult {
  const TransitionAppointmentResult({
    required this.appointment,
    this.visit,
  });

  final Appointment appointment;
  final Visit? visit;
}

/// Enforces `ADR-SCL-07` appointment status transitions and creates a `Visits`
/// queue ticket when transitioning to `checked_in`.
class TransitionAppointmentUseCase {
  const TransitionAppointmentUseCase({
    required this._db,
    required this._bookingDao,
    required this._clinicalDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final BookingDao _bookingDao;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const Uuid _uuid = Uuid();

  Future<TransitionAppointmentResult> call({
    required int appointmentId,
    required AppointmentStatus toStatus,
    int? actorUserId,
    String? chiefComplaint,
    DateTime? arrivedAtOverride,
  }) async {
    final appt = await _bookingDao.getAppointmentById(appointmentId);
    if (appt == null) {
      throw StateError('Appointment #$appointmentId not found');
    }

    final fromStatus = AppointmentStatus.fromDbValue(appt.status);
    if (!AppointmentConflictEngine.isValidStatusTransition(
      fromStatus,
      toStatus,
    )) {
      throw InvalidAppointmentTransitionException(
        'لا يمكن تغيير حالة الموعد من "${fromStatus.dbValue}" إلى "${toStatus.dbValue}".',
      );
    }

    final patient = await _clinicalDao.getPatientById(appt.patientId);
    final arrivedAt = arrivedAtOverride ?? DateTime.now();
    int? createdVisitId;

    await _db.transaction(() async {
      await _bookingDao.updateAppointment(
        appt.id,
        AppointmentsCompanion(
          status: Value(toStatus.dbValue),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

      if (toStatus == AppointmentStatus.checkedIn) {
        final existingVisit =
            await _bookingDao.findOpenVisitForAppointment(appt.id);
        if (existingVisit == null) {
          final queueNum = await _bookingDao.nextDailyQueueNumber(arrivedAt);
          final visitUuid = _uuid.v4();
          createdVisitId = await _bookingDao.insertVisit(
            VisitsCompanion.insert(
              uuid: visitUuid,
              patientId: appt.patientId,
              appointmentId: Value(appt.id),
              providerId: Value(appt.providerId),
              chairId: Value(appt.chairId),
              arrivedAt: arrivedAt,
              status: Value(VisitStatus.waiting.dbValue),
              chiefComplaint: Value(chiefComplaint),
              queueNumber: queueNum,
              createdByUserId: Value(actorUserId),
            ),
          );

          await _outboxEnqueuer.enqueueIfLinked(
            entityType: 'clinic.visit_upsert',
            entityUuid: visitUuid,
            payload: {
              'client_uuid': visitUuid,
              'event_type': 'clinic.visit_upsert',
              'occurred_at': arrivedAt.toUtc().toIso8601String(),
              'data': {
                'visit_uuid': visitUuid,
                'appointment_uuid': appt.uuid,
                'patient_uuid': patient?.uuid,
                'arrived_at': arrivedAt.toUtc().toIso8601String(),
                'status': VisitStatus.waiting.dbValue,
                'chief_complaint': chiefComplaint,
                'queue_number': queueNum,
              },
            },
          );
        } else {
          createdVisitId = existingVisit.id;
        }
      } else if (toStatus == AppointmentStatus.inProgress) {
        final openVisit =
            await _bookingDao.findOpenVisitForAppointment(appt.id);
        if (openVisit != null &&
            openVisit.status != VisitStatus.inTreatment.dbValue) {
          await _bookingDao.updateVisit(
            openVisit.id,
            VisitsCompanion(
              status: Value(VisitStatus.inTreatment.dbValue),
              startedAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      } else if (toStatus == AppointmentStatus.completed) {
        final openVisit =
            await _bookingDao.findOpenVisitForAppointment(appt.id);
        if (openVisit != null) {
          await _bookingDao.updateVisit(
            openVisit.id,
            VisitsCompanion(
              status: Value(VisitStatus.finished.dbValue),
              endedAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.appointment_upsert',
        entityUuid: appt.uuid,
        payload: {
          'client_uuid': appt.uuid,
          'event_type': 'clinic.appointment_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'appointment_uuid': appt.uuid,
            'patient_uuid': patient?.uuid,
            'status': toStatus.dbValue,
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'appointment.transition',
          entityType: 'appointment',
          entityId: appt.id,
          details: {
            'from': fromStatus.dbValue,
            'to': toStatus.dbValue,
          },
        );
      }
    });

    final updatedAppt = await _bookingDao.getAppointmentById(appt.id);
    final visit = createdVisitId != null
        ? await _bookingDao.getVisitById(createdVisitId!)
        : null;
    return TransitionAppointmentResult(
      appointment: updatedAppt!,
      visit: visit,
    );
  }
}
