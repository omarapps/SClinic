import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

/// Checks in a walk-in patient without a prior appointment, assigning the next
/// sequential daily `queueNumber`.
class CheckInWalkInUseCase {
  const CheckInWalkInUseCase({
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

  Future<Visit> call({
    required int patientId,
    int? providerId,
    int? chairId,
    String? chiefComplaint,
    FundingType fundingType = FundingType.cash,
    int? actorUserId,
    DateTime? arrivedAtOverride,
  }) async {
    final patient = await _clinicalDao.getPatientById(patientId);
    if (patient == null) {
      throw StateError('Patient #$patientId not found');
    }

    final arrivedAt = arrivedAtOverride ?? DateTime.now();
    final visitUuid = _uuid.v4();

    final visitId = await _db.transaction(() async {
      final queueNum = await _bookingDao.nextDailyQueueNumber(arrivedAt);
      final id = await _bookingDao.insertVisit(
        VisitsCompanion.insert(
          uuid: visitUuid,
          patientId: patientId,
          providerId: Value(providerId),
          chairId: Value(chairId),
          fundingType: Value(fundingType.dbValue),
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
            'patient_uuid': patient.uuid,
            'arrived_at': arrivedAt.toUtc().toIso8601String(),
            'status': VisitStatus.waiting.dbValue,
            'chief_complaint': chiefComplaint,
            'queue_number': queueNum,
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'visit.walk_in_checkin',
          entityType: 'visit',
          entityId: id,
          details: {'patient_id': patientId, 'queue_number': queueNum},
        );
      }
      return id;
    });

    return (await _bookingDao.getVisitById(visitId))!;
  }
}
